# Draft privacy disclosure: AlSaleem / Egg Incubator v3

Status: draft, for the **real** secure controller release only. Do not publish this
policy as final before verifying the deployed backend, actual app bundle and
data-deletion procedure.

- The app uses a device-specific random reader credential, an optional separate
  admin PIN and HTTPS to retrieve actual temperature, humidity, timestamp,
  output status, incubation batches (including user-entered batch labels), and
  settings. A separate writer credential is provisioned exclusively on the
  physical ESP32. The phone stores the reader credential in Android Keystore
  backed storage, and the PIN only in memory. Local caches and pending edits are
  stored on the phone.
- The database stores hashed credentials and PIN, device reports, batch and
  settings records; historical readings expire after 30 days as reports arrive.
  Device status and active batch data remain until the owner deletes them. No
  advertising, sale of information or advertising analytics; no request for
  camera, microphone, location or contacts. Server provider/hosting region
  must be confirmed before publication.
- Background monitoring and notifications are optional, user-controlled; the
  app is not an independent thermal protection device or guaranteed alarm.
- Forgetting a device removes the phone's reader credential and cached data.
  For complete cloud deletion, the controller owner can contact
  engthanoon1@gmail.com; verify ownership before deleting the associated device
  and its readings/batches, and discontinue firmware reporting. Test this
  process with synthetic data before making this policy public.
