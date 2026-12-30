# Egg incubator controller (MicroPython on ESP32).
# Keeps the eggs at the target temperature on its own (DHT22, heat lamp and fan relays),
# serves a small JSON API on the home Wi-Fi for the phone app, opens a setup Wi-Fi with a
# captive page when it has no home Wi-Fi, and reports to the cloud so the app works anywhere.

import asyncio
import gc
import json
import os
import socket
import time
import _thread

import dht
import machine
import network
from machine import Pin

import config

FW = 3

# ---- Outputs: everything off until the first reading ----
Pin(config.PIN_LED, Pin.OUT).value(1)
lamp_pin = Pin(config.PIN_LAMP, Pin.OUT)
fan_pin = Pin(config.PIN_FAN, Pin.OUT)


def relay(pin, on):
    pin.value((not on) if config.RELAY_ACTIVE_LOW else on)


relay(lamp_pin, False)
relay(fan_pin, False)
sensor = dht.DHT22(Pin(config.PIN_DHT))


# ---- Files ----
def load(name, default):
    try:
        with open(name) as f:
            return json.load(f)
    except Exception:
        return default


def save(name, obj):
    with open(name, "w") as f:
        json.dump(obj, f)


cfg = {"species": "chicken", "start": 0, "turned": 0, "t_target": 37.5,
       "h_min": 50, "h_max": 55, "lamp": "auto", "fan": "on"}
cfg.update(load("settings.json", {}))
# Legacy key exposed by the old LAN API is never reused.
key = load("secure_writer.json", "")
wifi = load("wifi.json", {})

def valid_writer(value):
    return isinstance(value, str) and len(value) == 64 and all(c in "0123456789abcdef" for c in value)

# ---- Live state ----
state = {"t": None, "h": None, "ok": False, "lamp": False, "fan": False}
fails = 0
last_switch = None
cmd_ack = load("secure_ack.json", 0)
cloud_ok = False
cloud_lock = _thread.allocate_lock()
cloud_request = None
cloud_result = None
hist_t, hist_h = [], []
HIST_N = 288          # 24 h at one reading per 5 min
reset_at = None


def is_num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def apply_patch(p):
    """Partial settings from the app (local or cloud). Unknown keys are ignored."""
    global last_switch
    if not isinstance(p, dict):
        return
    if isinstance(p.get("species"), str):
        cfg["species"] = p["species"][:12]
    for k in ("start", "turned"):
        if is_num(p.get(k)) and p[k] >= 0:
            cfg[k] = int(p[k])
    for k, lo, hi in (("t_target", 30, 39), ("h_min", 20, 90), ("h_max", 20, 95)):
        if is_num(p.get(k)):
            cfg[k] = max(lo, min(hi, float(p[k])))
    for k in ("lamp", "fan"):
        if p.get(k) in ("auto", "on", "off"):
            cfg[k] = p[k]
    save("settings.json", cfg)
    last_switch = None  # react right away


def build_state():
    ok = state["ok"]
    s = {
        "t": state["t"] if ok else None,
        "h": state["h"] if ok else None,
        "ok": ok,
        "lamp": state["lamp"],
        "fan": state["fan"],
        "rssi": sta.status("rssi") if sta.isconnected() else 0,
        "up": time.ticks_ms() // 1000,
        "cloud": cloud_ok,
        "fw": FW,
        "s": dict(cfg),
    }
    return s


# ---- Control ----
def read_sensor():
    global fails
    try:
        sensor.measure()
        t = round(sensor.temperature(), 1)
        h = round(sensor.humidity(), 1)
        if not (-40 <= t <= 80 and 0 <= h <= 100):
            raise ValueError("invalid sensor sample")
        state["t"] = t
        state["h"] = h
        state["ok"] = True
        fails = 0
    except Exception:
        fails += 1
        state['ok'] = False


def control():
    global last_switch
    ok, t, target = state["ok"], state["t"], cfg["t_target"]
    too_hot = ok and t >= config.MAX_TEMP

    # Lamp: thermostat with a small band so the relay does not chatter.
    lamp = state["lamp"]
    mode = cfg["lamp"]
    if not ok or too_hot:
        lamp = False  # even manual mode may never bypass the sensor/cutoff
    elif mode == 'on':
        lamp = True
    elif mode == 'off':
        lamp = False
    elif t <= target - 0.2:
        lamp = True
    elif t >= target + 0.2:
        lamp = False
    if too_hot:
        lamp = False
    now = time.ticks_ms()
    if not ok or too_hot:
        # Safety shutoff must not wait for anti-chatter delay.
        state['lamp'] = False
        last_switch = now
    elif lamp != state['lamp'] and (last_switch is None or time.ticks_diff(now, last_switch) > 5000):
        state["lamp"] = lamp
        last_switch = now

    # Fan: always on / off, or auto = only when too hot.
    fan = state["fan"]
    mode = cfg["fan"]
    if mode == "on":
        fan = True
    elif mode == "off":
        fan = False
    elif ok and t >= target + 0.6:
        fan = True
    elif not ok or t <= target + 0.2:
        fan = False
    if too_hot:
        fan = True
    state["fan"] = fan

    relay(lamp_pin, state["lamp"])
    relay(fan_pin, fan)


def record_history():
    if not state["ok"]:
        return
    hist_t.append(state["t"])
    hist_h.append(state["h"])
    if len(hist_t) > HIST_N:
        hist_t.pop(0)
        hist_h.pop(0)


# ---- Wi-Fi: provision using USB only; never expose a LAN HTTP/captive endpoint ----
sta = network.WLAN(network.STA_IF)
sta.active(True)
network.WLAN(network.AP_IF).active(False)
retry = 0

def connect_wifi():
    if wifi.get("ssid"):
        try:
            sta.connect(wifi["ssid"], wifi.get("pass", ""))
        except Exception:
            pass

def check_wifi():
    global retry
    if wifi.get("ssid") and not sta.isconnected():
        retry += 1
        if retry % 3 == 0:
            try:
                sta.disconnect()
                connect_wifi()
            except Exception:
                pass

# ---- Cloud ----
def cloud_worker():
    global cloud_request, cloud_result
    while True:
        with cloud_lock:
            request = cloud_request
            cloud_request = None
        if request is not None:
            try:
                from secure_transport import post_json
                if time.gmtime()[0] < 2025:
                    import ntptime
                    ntptime.timeout = 2
                    ntptime.settime()
                result = post_json(config.CLOUD_URL, config.CLOUD_KEY,
                                   "/rest/v1/rpc/egg_secure_push", request)
            except Exception:
                result = False
            with cloud_lock:
                cloud_result = result
        time.sleep_ms(100)

def queue_cloud():
    global cloud_request
    if valid_writer(key) and config.CLOUD_URL and sta.isconnected():
        with cloud_lock:
            cloud_request = {"p_writer": key, "p_ack": cmd_ack, "p_state": build_state()}

def consume_cloud():
    global cloud_result, cloud_ok, cmd_ack
    with cloud_lock:
        result = cloud_result
        cloud_result = None
    if result is None:
        return
    cloud_ok = isinstance(result, dict)
    if not cloud_ok:
        return
    cid = result.get("cmd_id", 0)
    if isinstance(cid, int) and not isinstance(cid, bool) and cid > cmd_ack:
        if isinstance(result.get("cmd"), dict):
            apply_patch(result["cmd"])
        cmd_ack = cid
        save("secure_ack.json", cmd_ack)

# ---- Main ----
async def main():
    print("Incubator secure firmware %d; USB setup required" % FW)
    connect_wifi()
    _thread.start_new_thread(cloud_worker, ())
    watchdog = machine.WDT(timeout=8000)
    n = 0
    while True:
        try:
            read_sensor()
            consume_cloud()
            control()
            watchdog.feed()
            if n % 120 == 0:      # every 5 min (loop runs every 2.5 s)
                record_history()
            if n % 4 == 0:        # 10 s
                check_wifi()
            if n % 8 == 0:        # 20 s
                queue_cloud()
            if n % 24 == 0:
                print("t=%s h=%s lamp=%s fan=%s wifi=%s cloud=%s" % (
                    state["t"], state["h"], state["lamp"], state["fan"],
                    sta.ifconfig()[0] if sta.isconnected() else "-", cloud_ok))
        except Exception as e:
            relay(lamp_pin, False)
            state['lamp'] = False
            print("loop:", e)
        n += 1
        await asyncio.sleep_ms(2500)


try:
    asyncio.run(main())
except KeyboardInterrupt:
    relay(lamp_pin, False)  # stopped from the computer: leave everything safe
    relay(fan_pin, False)
    raise
except Exception as e:
    print("crash:", e)
    relay(lamp_pin, False)
    time.sleep(5)
    machine.reset()
