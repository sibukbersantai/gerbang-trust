# Security

## Reporting a problem

Please don't open a public issue. Use GitHub's private reporting instead: **Security → Report a vulnerability** on this repository.
Include what an attacker can do, the steps, and the version or commit. If that option isn't shown, open an issue that asks
for a private contact, with no details of the problem.

## What Gerbang protects against

- A phished or reused password: sign-in also needs the person's phone, their face or passcode, and the number on the screen.
- Push bombing: more than three requests in five minutes are blocked and reach no phone.
- A copied phone backup or a leaked one-time-password seed: approvals are signed by a key that can't leave the Secure Enclave.
- A replayed or reordered admin event: per-device sequence numbers only go up.
- Edits to the server's audit log: the server refuses to start.
- Copying or downloading from work sites on a phone that's below the required trust level.

## What it doesn't (yet)

- It has **not been audited** by a third party.
- The server is one process with one state file. Anyone who can write that file can change state, though not unnoticed in the audit log.
- Device posture comes from the phone. A fully compromised phone can lie. App Attest verification on the server is on the roadmap.
- Phones learn of a lock when they next poll (seconds while the app runs). A phone that's off learns when it's next opened.
- Copy blocking in the browser is best effort: a person can still photograph the screen.

## Running it safely

Use HTTPS (the Compose file does). Make tokens with `openssl rand -hex 24` and keep them out of source control. Use a separate
`GERBANG_INTEGRATION_TOKEN` for sign-in pages so they can't reach admin calls. Back up `/data/state.json` and keep it private.
