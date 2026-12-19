# Gerbang Trust

**Continuous device trust, phishing-resistant approvals and an instant kill switch for a secure mobile workspace. SwiftUI, Swift Concurrency, Secure Enclave.**

Gerbang Trust is an independent portfolio project. It is not affiliated with any company and uses no other company's names, logos or assets in the app.
It was designed after studying the iOS apps of a Japanese identity-and-access vendor (a secure browser and an OTP authenticator) and
that vendor's public roadmap. The research is in [RESEARCH.md](RESEARCH.md).

## Why this project

The vendor's direction, from its own results briefing and press releases (late 2026), is to widen protection *from cloud apps to identity, devices and networks*,
with plans such as "lock a user's ID and their network access is cut immediately" and "cut a device off when it looks compromised".
On iOS today, device trust is a static certificate, approvals are OTP codes, and the secure browser has a 1.5★ rating in Japan
with reviews about attachments that won't open and buggy text selection.

Gerbang Trust builds the mobile half of where that roadmap points:

| | Typical secure browser + OTP app today | Gerbang Trust |
| --- | --- | --- |
| Device trust | Certificate checked at install, revoked by hand | **Posture re-evaluated on every navigation and device change** (passcode, OS version, Secure Enclave, App Attest, jailbreak signs, screen recording) → trusted / limited / untrusted, with a fix-it sentence instead of "access denied" |
| Per-site policy | Copy/download restrictions | **Default-deny allowlist, most-specific rule wins**, minimum trust level per site, step-up Face ID for sensitive sites, and policy that **tightens live** (e.g. screen recording starts → page becomes view-only at once) |
| Sign-in approval | 6-digit TOTP or Approve/Deny push | **Number matching** + approval **signed by a non-exportable Secure Enclave key** behind Face ID + **automatic block of push-bombing** (MFA fatigue) |
| ID lock / offboarding | Admin revokes; app finds out later | **Ordered revocation feed** (replay-proof sequence numbers) → session ends and local data is wiped immediately: web data, downloads, clipboard, device key |
| Attachments | Download blocked → often can't be read | **View-only inline preview** (PDF, images, Office) still works when downloads are off |
| Copy protection | JavaScript only | Native edit-menu blocking + injected script + clipboard clearing (three layers) |
| Evidence | Server logs | **On-device hash-chained audit log**; editing or deleting an entry is detectable |

## Architecture

```
GerbangTrustCore (Swift package, Foundation only, unit-tested)
├─ Posture.swift        signals → PostureAssessment (level, score, findings)
├─ Policy.swift         DomainPattern, ContentPolicy, AccessRule, PolicyEngine (default deny)
├─ SessionGuard.swift   continuous access evaluation + revocation events (kill switch)
├─ Approval.swift       number matching, fatigue guard, signed approvals (ApprovalSigner protocol)
└─ AuditLog.swift       hash-chained log with injected hash function

App (SwiftUI, iOS 17+, @Observable)
├─ Platform/            PostureCollector (LocalAuthentication, DeviceCheck), SecureEnclaveSigner (CryptoKit),
│                       Keychain, PasskeySignIn (AuthenticationServices)
├─ Browser/             SecureWebView: WKWebView with policy-checked navigation in every frame,
│                       non-persistent data store, view-only attachments, copy guard, gated downloads
├─ Views/               Home (posture ring + fixes), Browser, Approval sheet, Audit log
└─ Demo/DemoBackend     stands in for the identity provider and admin console so the demo runs offline
```

Design choices worth reading in the code:
- **All security decisions are pure functions** in the core package. The app only collects signals and renders decisions, so the rules are testable without a device.
- **Default deny.** A host with no rule is blocked; `*.example.com` never matches `example.com.evil.net`.
- **Unlock never undoes a device revocation**, and an old event can never be replayed to undo a newer lock.
- **Approval signing runs off the main actor** because the Secure Enclave waits for Face ID.

## Run it (needs a Mac)

```bash
swift test                                   # core logic
brew install xcodegen && cd App && xcodegen  # makes GerbangTrust.xcodeproj
open GerbangTrust.xcodeproj                  # run on an iPhone for Secure Enclave + Face ID
```

Demo flow: open the four workspace links (one allowed, one view-only, one needs Face ID, one blocked) → start screen recording and watch
the page hide → "Simulate a sign-in" and pick the number shown → tap it four times fast to see the push-bombing block →
"Lock my ID" to see the session end and wipe → open the audit log.

## What is and isn't tested

- **Built and run in CI (19 Dec 2026):** `swift test` passes all 26 core tests on Linux (Swift 6.0) and macOS (Xcode 16.4);
  the app builds and runs on an iPhone 17 Pro simulator. Screenshots are in `screenshots/` (home, number-matching approval,
  allowed site, blocked site, Face ID step-up). CI is in `.github/workflows/ci.yml`.
- Core tests (26 cases) cover posture levels and scores, domain matching, rule specificity, step-up timing, live tightening,
  replay-proof revocation, number-matching generation, signed approval messages, fatigue blocking and audit-chain tamper detection.
- Needs a real device: Secure Enclave signing, Face ID, `sceneCaptureState`, jailbreak heuristics.
- Needs a server that doesn't exist here: passkey sign-in (`PasskeySignIn.swift` is written but not wired in), verifying approval
  signatures, App Attest assertions, push delivery of revocation events.
- Copy blocking relies on WKWebView forwarding `canPerformAction` from its content view; verify on device.

## Folding into Gerbang

The package and module names use the `Gerbang` prefix on purpose. `GerbangTrustCore` has no dependencies, so it can be added to the
existing Gerbang package as another target next to `GerbangCore` (PKCE, TOTP, domain rules, encrypted backup). The natural joins are:
Gerbang's domain rules → `PolicyEngine`, Gerbang's TOTP stays as a fallback factor behind number-matching approvals,
and Gerbang's encrypted backup should exclude the Secure Enclave key by design.

## Built with AI

Built in one session with Claude as a pair: research of public sources → feature selection against the roadmap →
core package and tests → SwiftUI app → docs. See [docs/AI_WORKFLOW.md](docs/AI_WORKFLOW.md) for the steps, what the AI did,
and what a human still has to verify.

## Next steps

1. Test on a real iPhone (Secure Enclave, Face ID, screen-recording detection).
2. App Attest assertions on each posture report, verified server-side.
3. Wire passkey sign-in to a test relying party.
4. Mesh-network-style per-app tunnel (Network Extension) gated by the same posture engine.
5. Fastlane lane + TestFlight.

---

### Ringkasan (Bahasa Indonesia)

Gerbang Trust adalah project portofolio iOS (SwiftUI) yang melanjutkan arah roadmap vendor keamanan identitas di Jepang:
cek kondisi perangkat secara terus-menerus, approval login dengan pencocokan angka yang ditandatangani kunci Secure Enclave,
blokir otomatis serangan push-bombing, kill switch saat ID dikunci, dan preview lampiran tanpa download.
Logika inti ada di paket Swift yang bisa dites tanpa iPhone. 26 tes lolos dan app sudah berjalan di simulator iPhone lewat CI; lihat folder `screenshots/`.
