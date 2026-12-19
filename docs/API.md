# Gerbang server API, version 1

JSON over HTTPS. Times are Unix seconds. Binary values are base64. The Swift types for every body are in
[`Sources/GerbangTrustCore/WireProtocol.swift`](../Sources/GerbangTrustCore/WireProtocol.swift) (`GerbangAPI`).

Every error has the same shape and a stable `error` code:

```json
{ "error": "setup_code_used", "message": "This setup code was already used. Ask your IT team for a new one." }
```

## Tokens

| Caller | Header | Where it comes from |
| --- | --- | --- |
| Admin | `Authorization: Bearer <GERBANG_ADMIN_TOKEN>` | Server environment |
| Integration (sign-in page, VPN, SSH) | `Authorization: Bearer <GERBANG_INTEGRATION_TOKEN>` | Server environment. The admin token also works. |
| Device | `Authorization: Bearer <deviceToken>` | `POST /v1/enroll`. The server keeps only its SHA-256. |

## Setup

### `POST /v1/admin/setup-codes` (admin)

```json
{ "user": "alice@example.com", "validForSeconds": 604800 }
```

`201`:

```json
{ "code": "K7QD-2M9X", "expiresAt": 1800604800,
  "link": "gerbang://enroll?v=1&org=gerbang.example.com&code=K7QD2M9X&exp=1800604800",
  "universalLink": "https://gerbang.example.com/.well-known/gerbang/enroll?v=1&code=K7QD2M9X&exp=1800604800" }
```

Codes are single use, 8 characters from an alphabet without I, L, O and U, and valid for 60 seconds to 30 days (7 days by default).

### `POST /v1/enroll` (no token: the setup code is the credential)

```json
{ "code": "K7QD-2M9X", "publicKey": "<P-256 X9.63, base64>", "deviceName": "Alice's iPhone", "platform": "iOS 18.2" }
```

`201` returns `deviceID`, `deviceToken`, `organisation`, `user`, `expiresAt` and the `policy` (see the managed configuration format in [SELF_HOSTING.md](SELF_HOSTING.md)).
Errors: `setup_code_unknown` 404, `setup_code_used` 409, `setup_code_expired` 410, `bad_public_key` 400, `account_locked` 403.

## Device calls

| Call | What it does |
| --- | --- |
| `GET /v1/device/policy` | The current policy. |
| `GET /v1/device/events?after=<sequence>&wait=<seconds>` | Events after `sequence`. With `wait` (up to 30), the server holds the request until an event arrives. |
| `POST /v1/device/approvals/{id}` | Answer a sign-in request (below). |
| `POST /v1/device/renew` | Extend access by the device lifetime. Body `{ "at": <now>, "signature": <sig of "v1\|renew\|<deviceID>\|<at>"> }`. |

A revoked device can still read its events, so it learns that it must wipe itself. Every other call answers `device_revoked`.
A locked account gets `account_locked`. A device whose access ended gets `device_expired` (401).

### Events

```json
{ "events": [
  { "sequence": 7, "type": "approval_requested", "issuedAt": 1800000000, "approvalID": "…",
    "approval": { "id": "…", "application": "Mail", "location": "Tokyo", "createdAt": 1800000000,
                  "lifetimeSeconds": 60, "options": [12, 47, 83] } },
  { "sequence": 8, "type": "identity_locked", "issuedAt": 1800000030 }
] }
```

| `type` | The phone… | Shared Signals equivalent |
| --- | --- | --- |
| `approval_requested` | shows the request | |
| `approval_resolved` | closes it (another device answered) | |
| `policy_changed` | fetches the policy | |
| `identity_locked` | ends the session, wipes work data | RISC `account-disabled` |
| `identity_unlocked` | allows signing in again | RISC `account-enabled` |
| `session_revoked` | ends the session, keeps data | CAEP `session-revoked` |
| `device_revoked` | ends the session, wipes data and its key | CAEP `device-compliance-change` |

Sequence numbers are per device and only go up. The phone ignores anything at or below the last one it handled.

## Sign-in approvals

### `POST /v1/approvals` (integration)

```json
{ "user": "alice@example.com", "application": "Mail", "location": "Tokyo" }
```

`201`:

```json
{ "id": "…", "status": "pending", "numberToShow": 47, "expiresAt": 1800000060 }
```

Show `numberToShow` on the sign-in screen. The phone gets the request with three numbers and never learns which is right.
If the account is locked the status is `blocked_account_locked`. A fourth request within five minutes is `blocked_too_many_requests`
and reaches no phone. With no active device the answer is `no_device` (409).

### `GET /v1/approvals/{id}` (integration)

Poll until `status` is not `pending`: `approved`, `denied`, `wrong_number`, `expired`, `blocked_too_many_requests` or `blocked_account_locked`.
Treat anything but `approved` as a no. Requests last 60 seconds.

### `POST /v1/device/approvals/{id}` (device)

```json
{ "chosenNumber": 47, "approved": true, "decidedAt": 1800000012, "signature": "<base64 DER>" }
```

The signature is ECDSA P-256 with SHA-256 over the UTF-8 bytes `v1|<id>|<chosenNumber>|<decidedAt>|A` (or `D` when the person tapped
"No, it wasn't me", with `chosenNumber` 0). The server checks the signature with the key from enrolment, that the time is within
five minutes of its own, that the request belongs to this person and is still open, and then whether the number is right.

## Admin

| Call | What it does |
| --- | --- |
| `GET /v1/admin/devices` | All devices, with user, name, platform, dates and whether revoked. |
| `POST /v1/admin/devices/{id}/revoke` | Remove a device's access. The phone wipes its work data. |
| `POST /v1/admin/users/{user}/lock` | Lock an account: sessions end on every device, open requests are closed, new ones are refused. |
| `POST /v1/admin/users/{user}/unlock` | Unlock. The person signs in again. |
| `POST /v1/admin/users/{user}/sign-out` | End sessions on every device without wiping. |
| `GET /v1/admin/policy`, `PUT /v1/admin/policy` | Read or replace the policy. A policy with a problem is refused with `invalid_policy` and the reason. |
| `GET /v1/admin/audit` | Every audit entry with its hash, and `intact: true` when no entry was edited or removed. |

User names are compared in lower case. `GET /healthz` answers `{ "status": "ok" }`.
