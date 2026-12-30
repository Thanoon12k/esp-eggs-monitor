"""Fail-closed HTTPS only. Provision a trusted DER CA over USB.
The controller must never fall back to unverified TLS or plaintext.
"""
import json
import socket
import ssl

MAX_RESPONSE = 32768
def _line(stream, max_bytes=1024):
    line = stream.readline()
    if not line or len(line) > max_bytes:
        raise ValueError("invalid HTTPS header")
    return line

def _read(stream, count):
    if count < 0 or count > MAX_RESPONSE:
        raise ValueError("invalid HTTPS body length")
    result = bytearray()
    while len(result) < count:
        b = stream.read(count - len(result))
        if not b:
            raise ValueError("truncated HTTPS body")
        result.extend(b)
    return bytes(result)

def post_json(base, api_key, path, payload):
    if not base.startswith("https://") or "/" in base[8:] or not path.startswith("/rest/v1/rpc/"):
        raise ValueError("HTTPS endpoint required")
    host = base[8:]
    with open("cloud-ca.der", "rb") as f:
        ca = f.read()
    if not ca or len(ca) > 8192:
        raise ValueError("trusted cloud CA required")
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.verify_mode = ssl.CERT_REQUIRED
    ctx.load_verify_locations(cadata=ca)
    raw = socket.socket()
    stream = None
    try:
        raw.settimeout(5)
        raw.connect(socket.getaddrinfo(host, 443)[0][-1])
        stream = ctx.wrap_socket(raw, server_hostname=host)
        body = json.dumps(payload).encode()
        head = ("POST %s HTTP/1.1\r\nHost: %s\r\nContent-Type: application/json\r\n"
                "apikey: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n"
                % (path, host, api_key, len(body))).encode()
        stream.write(head + body)
        status = _line(stream).split()
        if len(status) < 2 or status[1] != b"200":
            raise ValueError("cloud rejected request")
        headers = {}
        for _ in range(40):
            line = _line(stream)
            if line == b"\r\n":
                break
            name, val = line.split(b":", 1)
            headers[name.lower()] = val.strip().lower()
        else:
            raise ValueError("too many headers")
        if headers.get(b"transfer-encoding") == b"chunked":
            result = bytearray()
            while True:
                n = int(_line(stream).strip().split(b";", 1)[0], 16)
                if n == 0:
                    break
                if n < 0 or len(result) + n > MAX_RESPONSE:
                    raise ValueError("response too large")
                result.extend(_read(stream, n))
                if _read(stream, 2) != b"\r\n":
                    raise ValueError("invalid chunk")
            return json.loads(bytes(result))
        return json.loads(_read(stream, int(headers[b"content-length"])))
    finally:
        if stream:
            stream.close()
        else:
            raw.close()
