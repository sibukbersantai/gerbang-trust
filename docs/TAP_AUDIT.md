# Tap audit

A "tap" is one deliberate touch or click. Typing a code counts as one tap to focus the field plus the characters;
Face ID / Touch ID counts as 0 taps when it starts by itself (the user only looks at or touches the sensor).
Incumbent counts come from its public help articles (see docs/research/TEARDOWN.md), so they are the documented minimum.

## Results

| Journey | Incumbent (docs) | Gerbang v2 | Gerbang now | What changed |
| --- | --- | --- | --- | --- |
| Set up a device from the IT email link | 11+ actions on 2 devices (portal sign-in, 2 menu clicks, open app, scan, confirm, wait for admin, type ID, type password, sign in, unlock) | 1 | **1** | Already one tap: the link opens the app and setup runs |
| Set up by scanning the QR | same as above | 1 + camera | **1 + camera** | — |
| Set up by typing the code | not offered on iOS (separate camera-less procedure) | 2 + 8 characters | **1 + 8 characters**, or **1** with Paste | A complete code submits itself; Paste button (no iOS paste prompt) |
| Scan the wrong QR, then the right one | rescan from the start after an error code | 2 | **1** | The scanner stays open, shows the error over the camera and keeps scanning |
| Come back to the app | open app + 4–6 PIN digits | 1 + Face ID | **0** (Face ID starts by itself) | Lock screen starts Face ID on appear; button stays for retry |
| Open a site that needs a fresh identity check | n/a (no per-site step-up) | 2 + Face ID | **1** + Face ID | No extra "Confirm it's you" dialog; the system Face ID sheet already explains and has Cancel |
| Open a site that isn't on the work list (personal browsing) | error page, then switch app and retype the URL | 2 + retype URL in Safari | **2** | "Open in Safari" on the blocked sheet |
| Approve a sign-in | 2 (notification, Allow) — no number check | 2 (notification, number) + Face ID | **2** + Face ID | Kept: the number tap is the security check. See below |
| Renew access before it expires | redo device authentication from the PC after expiry | 1 + Face ID | **1** + Face ID | — |
| Re-check this device after fixing a setting | n/a | 0 (re-checked on return) | **0** | — |
| Return to the page you were on after a lock | sign in again (session ends when the app is killed) | 0 (page stays under the lock) | **0** | — |

## Rules we kept on purpose

- **Number matching stays one tap.** Removing it would bring back reflex approvals (MFA fatigue). It replaces the incumbent's Allow tap, so it costs nothing extra.
- **No approval from notification buttons.** iOS hides notification actions behind a long-press, and signing with the device key needs Face ID inside the app, so
  "approve from the lock screen" would be the same number of gestures with a weaker check.
- **Face ID is never skipped** for sensitive sites, unlocking or approvals; it just starts without an extra button.
- **Destructive demo actions keep their own button** ("Lock my account", "Reset setup") so they can't happen by accident.

## Strategy used

1. Remove confirmation steps the system already provides (Face ID sheet has its own reason text and Cancel).
2. Start the obvious next step automatically (Face ID on the lock screen, submit when the code is complete).
3. Keep the user in place after an error (scanner keeps scanning; error shown in context).
4. Give a way out in the same place as a dead end ("Open in Safari" on the blocked sheet).
5. Never trade a security check for a tap: every removed tap was a duplicate of a check that still happens.
