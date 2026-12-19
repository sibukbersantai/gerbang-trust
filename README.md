# Gerbang Trust

**Open-source, self-hosted device trust for iPhone: phishing-resistant sign-in approvals, per-site rules that follow the device's health, and a kill switch that reaches the phone in seconds. Swift from the phone to the server.**

[![CI](https://github.com/sibukbersantai/gerbang-trust/actions/workflows/ci.yml/badge.svg)](https://github.com/sibukbersantai/gerbang-trust/actions/workflows/ci.yml)
License: Apache 2.0

Gerbang (Indonesian for "gate") gives a small team what usually needs an enterprise identity suite:

- **Sign-in approvals that resist phishing and push bombing.** The sign-in screen shows a number and the phone asks the person to pick it. The phone never knows the right number. It signs the pick with a key that lives in the Secure Enclave behind Face ID, and the server checks both. A burst of requests is blocked automatically.
- **Access that follows the device's health.** Passcode, OS version, Secure Enclave, jailbreak signs and screen recording are checked on every page load. Each work site has a minimum trust level. A page turns view-only the moment screen recording starts.
- **A kill switch.** Lock an account, sign someone out or remove a device, and the phone ends the session and wipes work data on its next poll. Event sequence numbers only go up, so an old "unlock" can't be replayed to undo a newer lock.
- **A secure browser for work sites.** Default-deny allowlist, no copy, no download, but view-only previews of PDFs and Office files still work. Find on page and text selection keep working.
- **Phone-only setup.** Scan a QR, tap a link or type an 8-character code like `K7QD-2M9X`. Wrong QR codes get a specific message, not "authseed not found".
- **Evidence you can trust.** Server and phone both keep hash-chained audit logs. The server refuses to start if its log was edited.
- **English and Japanese.** Every screen, every error.

It is for small companies, schools, clinics and NGOs that want this without a per-seat licence, and for developers who want a readable reference for device trust on iOS.

> Status: working and tested end to end in CI, but **not yet security-audited**. Read [SECURITY.md](SECURITY.md) before you rely on it.

## How it fits together

```
 Sign-in page, VPN, SSH ──POST /v1/approvals──▶ ┌──────────────────────┐ ◀──── admin (gerbangctl, curl)
   (shows the number)                             │   gerbang-server     │
                                                   │ Hummingbird 2, Swift │
                                                   │ one JSON state file  │
                                                   └─────────▲────────────┘
                                         long poll /v1/device/events │ signed answers
                                                   ┌─────────┴────────────┐
                                                   │  Gerbang Trust (iOS) │
                                                   │ SwiftUI, Secure      │
                                                   │ Enclave, WKWebView   │
                                                   └──────────────────────┘
        Both sides compile the same GerbangTrustCore package: policy engine, setup codes, wire protocol.
```

## Try it

**The app on its own (demo mode).** Open `App/` in Xcode (steps below) and run it. Type any 8-character code. The demo organisation fakes the server, so every feature works offline, with buttons that play the IT team's part.

**With your own server.** On a machine with Docker and a DNS name:

```bash
cp .env.example .env        # set GERBANG_ORGANISATION and the tokens (openssl rand -hex 24)
docker compose up -d        # gerbang-server behind Caddy, which gets the HTTPS certificate
export GERBANG_URL=https://gerbang.example.com GERBANG_ADMIN_TOKEN=...
scripts/gerbangctl setup-code alice@example.com   # gives a code and a gerbang:// link to send
scripts/gerbangctl ask alice@example.com "Test"   # the phone shows a sign-in request
scripts/gerbangctl lock alice@example.com         # the phone ends the session and wipes
```

The full guide, including running without Docker and connecting a sign-in page, is in [docs/SELF_HOSTING.md](docs/SELF_HOSTING.md). The HTTP API is in [docs/API.md](docs/API.md).

**Build the app.** Needs a Mac with Xcode 16:

```bash
swift test                                   # core and server tests
brew install xcodegen && cd App && xcodegen  # makes GerbangTrust.xcodeproj
open GerbangTrust.xcodeproj                  # Secure Enclave and Face ID need a real iPhone
```

To point the app at a server on your Mac while developing, set the scheme's environment variable `GERBANG_SERVER_URL=http://localhost:8080`.

## Why this stack

| Choice | Why |
| --- | --- |
| **One Swift package for the phone and the server** (`GerbangTrustCore`) | The policy engine, setup-code rules and every JSON type are compiled into both. A field can't be renamed on one side and forgotten on the other, and the rules are tested once, on Linux and macOS. |
| **Hummingbird 2** on SwiftNIO | Async/await from the socket up, small, no reflection. The server builds into one static binary and a slim Docker image. |
| **swift-crypto** on the server, **CryptoKit + Secure Enclave** on the phone | The same API on both sides. P-256 ECDSA keys that can't leave the phone's hardware. |
| **A JSON state file**, written atomically | Nothing else to run or back up for a team of a few hundred people. Storage sits behind one type, so Postgres can be added without touching the rules. |
| **Long polling** for events | Works on any network and needs no Apple push certificate to get started. APNs is on the roadmap as a wake-up signal. |
| **Standards where they exist** | Managed App Configuration for MDM, OpenID CAEP/RISC names for revocation events, P-256/SHA-256 everywhere. |
| **SwiftUI with Observation**, String Catalogs, XCUITest | Modern iOS 17 code, localisation checked by the compiler, and UI journeys that run in CI and produce the screenshots below. |

## Screenshots

CI runs six user journeys on an iPhone simulator and saves each step: setup, work sites, sign-in requests, IT team actions, app lock and renewal, and Japanese. See [docs/JOURNEYS.md](docs/JOURNEYS.md) and the [`screenshots` branch](https://github.com/sibukbersantai/gerbang-trust/tree/screenshots).

## Project layout

```
Sources/GerbangTrustCore   shared rules: posture, policy engine, session guard, setup codes,
                           approvals, audit log, wire protocol (Foundation only)
Sources/GerbangServer      server rules (GerbangService actor) and HTTP routes
Sources/gerbang-server     the executable
App/                       iOS app: SwiftUI views, secure WKWebView, Secure Enclave signer,
                           server client, demo backend, UI journeys
Tests/                     unit tests for core and server, HTTP tests
docs/                      API, self-hosting, architecture, UX copy guide, tap audit, research
scripts/gerbangctl         admin helper
```

More on the design is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). What's next is in [ROADMAP.md](ROADMAP.md).

## Contributing

Issues and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to run the tests and what a good change looks like. Report security problems privately, as [SECURITY.md](SECURITY.md) explains.

## Background

Gerbang Trust started as an iOS portfolio project, built after studying how commercial secure browsers and authenticator apps handle setup, sign-in and device trust. That research, a teardown of documented flows, a UX copy guide and a tap-count audit are in [docs/research](docs/research/) and [docs](docs/). It is independent and uses no other company's names, logos or assets in the product.

## License

Copyright 2026 the Gerbang Trust contributors. Licensed under the [Apache License 2.0](LICENSE).
