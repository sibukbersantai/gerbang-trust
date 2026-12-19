# UI copy guide

Rules used for every string in the app (English source, Japanese in `App/Sources/Localizable.xcstrings`).

## Principles

1. **Say what happened, then what to do.** Every error and block screen has both. Never "check your access condition".
2. **Plain words first.** No internal terms on screen: no "posture", "Secure Enclave", "App Attest", "hash chain", "revoke", "enrol", "policy".
   Technical names may appear only after the plain phrase, in brackets, when an IT person needs them (e.g. "not https").
3. **One name per thing.** Use the glossary below on every screen, in both languages.
4. **Buttons start with a verb and name the result.** "Remove this device's access", not "Revoke"; "Confirm with Face ID", not "OK".
5. **Name the real unlock method.** Buttons read Face ID, Touch ID, Optic ID or passcode, depending on the device.
6. **Don't promise what the app doesn't do.** No "your IT team was told" unless a server call exists; no "nothing leaves the device".
7. **Short.** Titles ≤ 6 words where possible; one sentence for detail, one for the fix. Japanese runs about 1.5× longer: keep room.

## Glossary

| Use | Don't use | Japanese |
| --- | --- | --- |
| device | phone, iPhone (in general copy), endpoint | デバイス |
| account | ID, user | アカウント |
| IT team | admin, administrator, organisation, company | IT部門 |
| work site | service, app, SaaS, resource | 業務サイト |
| setup QR code / setup code | enrolment code, device authentication QR, seed | セットアップQRコード / セットアップコード |
| sign-in code QR | OTP QR, TOTP | サインインコード用のQR |
| sign-in request | push, approval prompt | サインイン要求 |
| trusted / limited / not trusted | posture levels, untrusted | 信頼済み / 制限付き / 信頼されていない |
| security score | posture score | セキュリティスコア |
| security chip | Secure Enclave | セキュリティチップ |
| view-only | read-only, DLP | 閲覧のみ |
| activity log | audit log, hash chain | アクティビティログ |
| screen shared | captured, mirrored (alone) | 画面の共有 |

## Before → after (selection)

| Where | Before | After |
| --- | --- | --- |
| Home card | "Approvals are signed with a Secure Enclave key." | "Sign-in approvals use this device's security chip." |
| Home card | (score ring with no label) | "Security score 90/100 · Last checked 8:09" and a line on what the level means |
| Findings | One "What to fix" list mixing blockers and tips | "Needs your attention" vs "Recommended" |
| Findings | "App Attest unavailable" | "App integrity check isn't available" |
| Approval result | `blockedAsFatigueAttack` (raw value) | "Blocked: too many requests" |
| Approval | "Pick the number shown on that screen." | "Tap the number shown on the screen where you're signing in." |
| Burst block | "…your IT team was told." (not true in the demo) | "…If you didn't start them, tell your IT team." |
| Session end | English-only text from the core | Typed reason, localized: "Your IT team locked your account. Work data on this device was removed." |
| Blocked sheet | "www.apple.com needs a trusted device" | "This device doesn't meet the security rules for www.apple.com" + "This site only opens on trusted devices." |
| Wrong QR | "That's a one-time password QR" | "That's a sign-in code QR, not a setup QR" |
| Onboarding | "Nothing personal leaves the device." | "We don't read your photos, messages or files." |
| Buttons | "Use Face ID" on every device | "Confirm with Face ID / Touch ID / passcode" |
| Demo controls | "Revoke this device", "Lock my ID" | "Remove this device's access", "Lock my account" |
| Activity log | "Hash chain intact" | "This log hasn't been changed" |
| Renewal | "This iPhone's access ends soon." | "Access on this device ends Dec 24, 2026. Tap to renew." |
