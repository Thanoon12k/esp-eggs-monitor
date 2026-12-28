# Hardware-connected build: publication prerequisites (not implemented)

The Play preview intentionally never connects to an ESP32, sends a hardware
command, invokes the shared cloud backend or grants background permissions.
The existing developer build is retained. This document is a plan only; no
live device, firmware, database, cloud secrets, or actual readings have been
accessed or changed.

## Findings

- The existing LAN protocol exposes the device pairing key in an HTTP state
  response. Local settings requests lack an authenticated authorization check.
  Because the controller operates equipment, trusting the LAN alone is not a
  sufficient control boundary.
- Wi-Fi setup sends credentials through a cleartext endpoint and the legacy
  setup access point uses a shared default password. A user on the same
  network may be able to discover or modify settings.
- The cloud schema checked into this repo does not implement all admin and
  batch RPCs called by the Flutter code; the live backend's current
  authorization cannot be inferred from source. The shared publishable client
  key is not itself secret or an adequate authorization mechanism.
- The hardware build uses a special-use foreground service and full-screen
  intents. Release must justify the exact service/permissions and avoid
  full-screen intents for the monitoring app unless an eligible use is
  confirmed by Google.

## Proposed staged replacement

1. Inventory the actual firmware protocol and deployed SQL using a synthetic
   isolated environment. Use an isolated test network and non-production
   firmware/controller or simulator, without live incubator loads.
2. Pairing: physical confirmation, individual high-entropy one-time pairing
   code, and a device identity authenticated by pinned certificate/public key.
   Remove the pairing secret from telemetry responses. A device-generated
   per-installation credential replaces the default AP password. Establish
   authenticated encrypted transport before exchanging Wi-Fi credentials.
3. Separate telemetry reads, settings control, hardware reporting, and
   administration. Enforce authorization on every request server-side and on
   the device; cryptographically bind commands to the intended device and
   reject replay. Use versioned endpoints so old unauthenticated paths cannot
   be silently used in release builds. Do not rely on client UI, shared
   local-network membership, or a four-digit PIN as sole authorization.
4. Cloud: use individual authenticated sessions and hard-to-guess revocable
   per-device tokens. Revoke public command grants after migration; implement
   tenant/device ownership, narrowly scoped permissions, enrollment and
   revocation. Secure credentials with platform-backed storage and redact
   secrets from diagnostics. Keep public policies specific to telemetry,
   batch records, device identifiers and retention/deletion, with in-app
   delete/export controls when applicable.
5. Background service: user opt-in, visible notification, stop action,
   least-privilege permissions. No unnecessary battery-optimization or
   full-screen intent requests. Explain limitations and do not promise
   uninterrupted operation. Device behavior must not depend on app
   connectivity or notifications.
6. Verify synthetic read/write isolation, replay rejection, authorization,
   revoked credentials, offline and error cases, update migration, and Play
   permissions. Existing hardware builds should not be remotely migrated or
   altered until the owner verifies the actual devices, backup/rollback and
   rollout plan. No safety or reliability guarantee is established here.

Public distribution of the hardware-connected variant remains blocked until
the staged implementation is complete and validated against an independent
test fixture, without touching production devices or customer data.
