# How this was built with AI

Session date: 19 December 2026. Tooling: Claude (agentic coding session with web research and a Linux shell, no Xcode).

| Step | What Claude did | What the human owns |
| --- | --- | --- |
| 1. Research | Read the target vendor's App Store listings and reviews, support notices, press releases, results-briefing transcript and the iOS job listing; summarised in RESEARCH.md with sources | Check that the reading of the roadmap is fair |
| 2. Scope | Picked features where the roadmap points but the iOS apps don't go yet (continuous posture, signed number-matching approvals, instant kill switch, view-only attachments) and cut anything needing a backend | Agree the scope |
| 3. Core | Wrote `GerbangTrustCore` as pure functions with an injected signer and hash, so it can be tested on Linux/macOS | Review the security logic |
| 4. Tests | 26 XCTest cases written alongside the code, including attack cases (replayed unlock, push-bombing, edited log entry, look-alike domains) | Run `swift test`, fix anything that fails |
| 5. App | SwiftUI app with @Observable model, WKWebView guard, Secure Enclave signer, passkey helper, demo backend | Build in Xcode, test on a device |
| 6. Docs + CI | README, research, CI workflow for Linux tests and an iOS simulator build | Push to a repo when ready |

Result: the first build compiled with no errors; all 26 tests passed on Linux and macOS, and the app ran on an iPhone simulator in
GitHub Actions. Running it surfaced one UX bug (a blocked site showed a generic message), fixed in the second commit. Still needs a device check (Secure Enclave, Face ID, scene capture state, WKWebView edit-menu forwarding).

Prompting pattern that worked: give the agent the job listing and the vendor's public roadmap, ask for "the next step on that roadmap,
buildable in a day", and insist that every security decision lives in a pure, testable core.
