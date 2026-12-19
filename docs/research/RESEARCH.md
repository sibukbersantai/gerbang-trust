# Research notes (checked 19 December 2026)

Goal: find what the target company's mobile security apps do today, where users say they fall short,
and where the product line is heading, then build something that overlaps and goes one step further.
Everything below is from public pages. Claims from the company are marked as the company's.

## What the mobile apps do today

| App | What it does | Signals of quality |
| --- | --- | --- |
| Secure browser (iOS) | Opens company cloud apps, blocks text copying and file downloads, needs admin approval after install | Japanese App Store: **1.5 / 5 from 184 ratings**. Visible reviews: attachments won't open, the app fails to update, inbox errors, text selection and zoom are buggy. 2025–2026 releases are listed as "minor updates and fixes". |
| OTP authenticator (iOS) | TOTP codes plus an enhanced second factor for the company's own services; iPhone, iPad, Watch | 3.0 / 5 from 4 ratings. One review: importing from the older app gives an empty list. A "major update" to how OTP keys are stored is planned for Dec 2026 – Jan 2027; users are told to export an encrypted backup first. |
| Device certificates | Admin-issued certificate on Windows/Mac/iOS/Android; access can be limited to devices holding one; revocable by admin | Since March 2026 they can be pushed in bulk through an MDM partner. Static: checked when the certificate is installed, not continuously. |

Sources: App Store listings for the secure browser (`apps.apple.com/jp/app/id604811371`) and the OTP app
(`apps.apple.com/app/id1457679156`); support article on device certificates (`support.hdeone.com/hc/ja/articles/15093156429465`);
Impress Cloud Watch, 11 March 2026 (MDM integration); support notice of 28 October 2026 on the planned OTP app update.

## What the iOS team is hired to build (job listing, posted 18 Dec 2026)

Secure mobile browser with OIDC sign-in and admin-defined dynamic restrictions; a secure push OTP app;
Swift 6 + SwiftUI, WKWebView and JavaScript bridging; mobile CI/CD (Fastlane/CircleCI); migrating CocoaPods to SPM.
Source: TokyoDev listing "Mobile (iOS) Engineer – HENNGE Access Control".

## Where the product is heading

- **From cloud apps to identity, devices and networks.** The FY2026 results briefing (5 Nov 2026) says the company is widening
  coverage "from cloud apps to ID, devices and networks", targets 25%+ ARR growth in FY2027, and pulled its ¥20bn group ARR goal
  forward to FY2028. Source: logmi Finance transcript of the FY26 briefing.
- **New top plan (October 2026)** bundling a WireGuard-based **mesh network** (VPN replacement), a **password manager**
  (resold from Passpack; described with a browser extension only) and DMARC domain protection. Source: company press release, 4 Aug 2026;
  ScanNetSecurity, 11 Nov 2026.
- **Planned for the mesh network:** locking a user's ID in access control would cut network access immediately, and an EDR signal
  about a compromised device would cut that device. iOS client "to follow". Source: IT Leaders (Impress), April 2026.
- **AI:** a new subsidiary and an "AI Gateway" for secure use of AI agents (October 2026). Source: FY26 briefing.
- **Not found anywhere:** passkeys / FIDO2, number matching, continuous device posture on mobile.

## What this means for a portfolio project

1. The direction is *continuous, device-aware access*: ID lock → instant cut-off, device threat → instant cut-off.
   On iOS today the device signal is a static certificate. A posture engine that re-checks on every navigation and
   every device change is the natural next step.
2. The OTP app is moving to safer key storage. Going further means not having a shared OTP secret at all:
   a non-exportable Secure Enclave key that signs approvals, with number matching against push-bombing.
3. The browser's weakest point in reviews is everyday usability (attachments, selection, zoom). A view-only inline preview
   that still lets people *read* attachments under a no-download policy answers the top complaint directly.
