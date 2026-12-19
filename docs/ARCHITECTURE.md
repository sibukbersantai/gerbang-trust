# Architecture

## Three parts, one set of rules

| Part | What it holds | Depends on |
| --- | --- | --- |
| `GerbangTrustCore` | Every security decision as a pure function: posture scoring, the policy engine, the session guard (kill switch), setup-code parsing, number matching and the signed message format, the audit chain, and the JSON wire protocol. | Foundation only |
| `GerbangServer` | `GerbangService`, an actor that owns server state and applies the rules, and `GerbangRoutes`, a thin HTTP layer. | Core, Hummingbird 2, swift-crypto |
| `App/` | Collects device signals, renders decisions, signs with the Secure Enclave, shows work sites in a guarded `WKWebView`, and talks to the server. | Core, Apple frameworks |

The app and the server never disagree about a rule because they run the same code. The core has no I/O, so its tests need no device and run on Linux.

## Sign-in approval, step by step

1. A sign-in page checks the password, then calls `POST /v1/approvals`. The server makes a two-digit number and two decoys.
2. The page shows the number. Each of the person's active phones gets an `approval_requested` event with the three options and no hint.
3. The person picks a number. Face ID unlocks the Secure Enclave key, which signs `v1|id|number|time|A`.
4. The server checks the signature against the key it registered at setup, the time, the owner and that the request is open, then compares the number. Other phones get `approval_resolved`.
5. The page polls `GET /v1/approvals/{id}` and lets the person in only on `approved`.

What this stops: a phished password alone gets nothing. Reflex taps don't help an attacker who can't see the number. A copied backup or a stolen OTP seed can't sign. Push bombing is cut off after three requests in five minutes.

## The kill switch

The server gives each device its own event sequence. `SessionGuard` in the core applies an event only if its sequence is higher than the last one, so a replayed or reordered `identity_unlocked` can't undo a newer `identity_locked`. Unlocking never revives a revoked device. When a session ends with a wipe, the app clears web data, downloads, the clipboard and the device key.

## Device trust

`PostureEvaluator` turns signals into a level (trusted, limited, untrusted), a score and findings, each with a plain fix. A finding can cap the level, so a missing passcode can never be outweighed by good signals. `PolicyEngine` is default deny: a host needs a rule, the most specific pattern wins, and each rule names a minimum level, an optional maximum age for Face ID, and what content may leave the page. When screen recording starts, the open page is re-evaluated at once.

## Server state

`GerbangService` is an actor, so changes happen one at a time, and each change is written to disk before it is answered (temporary file, then rename). Device tokens are stored as SHA-256 hashes. The audit log is a hash chain, and the server refuses to start from a file whose chain is broken. Storage is one Codable value behind `StateFile`, which keeps a later Postgres or SQLite store a contained change.

## Choices and their limits

- **Long polling instead of push.** Simple, works behind any firewall, and needs no Apple certificate. A phone that's asleep learns of a lock when the app next runs. APNs as a wake-up is on the [roadmap](../ROADMAP.md).
- **Single server process.** The actor and the file assume one instance. That is enough for hundreds of people. More needs a shared store.
- **Simulator signing.** The simulator has no Secure Enclave, so the app uses a software key there and says so on screen.
