# Secure hardware candidate (v3) — not approved for deployment yet

This branch preserves the actual heater/fan controller, temperature/humidity sensor,
batch management, cloud monitoring and alarms. It is **not** a simulation-only
build. It deliberately removes the legacy unauthenticated LAN API and captive
portal. Wi-Fi provisioning is via USB, monitoring/commands via verified HTTPS;
the ESP32 controls temperature independently if the phone or cloud is offline.
No changes have been made to the live database or any physical controller.

## Provisioning on an isolated test bench

1. Disconnect mains loads; use LEDs or similarly isolated low-voltage indicators.
   Independent hardware thermal cut-off is required before using a real heater.
2. Back up old firmware settings and cloud records separately. Do not erase,
   rotate, or transfer real devices/data without a planned migration. In a
   separate test database with PostgreSQL + pgcrypto, install
   `supabase/secure_v3.sql`. Use a new test project URL and its publishable key
   in both app and firmware for E2E testing (do not embed any service role key).
3. Provision a device with owner-admin SQL `egg_secure.provision(writer,reader,pin)`,
   using two distinct independent 32-byte randomly generated hex credentials and
   a unique four-digit admin PIN, without logging secrets. Writer is USB-only;
   reader is only for approved phone users. Keep the legacy device key separate.
4. With the controller connected only to USB, load new firmware files
   `main.py`, `config.py`, `secure_transport.py`, and install a trusted DER
   root CA for the actual endpoint as `cloud-ca.der` (verify root from the
   official issuing CA; verify peer chain and hostname, not from an unverified
   connection). Provision `secure_writer.json` as JSON string, and `wifi.json`
   as JSON object with ssid/pass over USB, never via a local HTTP endpoint.
   Do not print tokens or Wi-Fi password. Test TLS clock synchronization, CA
   rotation, wrong certificate and timeout behavior. A valid CA is mandatory.
5. Pair the phone using reader credential and use the separate admin PIN to
   change settings. Test sensor unplug, overtemperature shutoff even in manual
   mode, stale readings, Internet outage, command expiry, restart/ack,
   unauthorized reader access, wrong PIN lockout, notification permission,
   background service and disconnection. Verify heater safety with no mains load.
6. Only after bench and isolated server tests pass, review production migration,
   Play listing, privacy/retention/delete process, full foreground-service
   disclosure and Android signed bundle. Google reviewers need actual test
   credentials or a safe explicit review path; do not claim no data transmission.

This candidate must not be considered ready for Google Play until the above
physical tests and deployment-specific validation pass. Old devices and old
cloud RPCs are unchanged; this branch is not the default developer release.
