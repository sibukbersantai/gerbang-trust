# Teardown of the incumbent's mobile flows (public documentation only)

Checked 19 December 2026. Every item is a summary in our own words of the vendor's public help centre
(`support.hdeone.com`, English edition, which the vendor says is machine-translated from Japanese) or its App Store pages.
No app binaries were inspected and no account or trial was used. The right-hand column is what Gerbang Trust does instead.

## 1. Getting a phone ready (onboarding)

| Their flow (per help articles) | Friction | Gerbang Trust |
| --- | --- | --- |
| Install app → sign in to the web portal **on a PC** → open browser settings → "new device authentication" → QR appears → scan with the app → wait for an admin to approve → sign in → unlock screen | Needs a second device and waits on a human admin; about 13 steps across two devices | Enrol from the phone alone: open an enrolment link or scan a QR from IT's email, or type an 8-character code. Policy decides auto-approve vs admin approval; the waiting screen updates by itself |
| Devices without a camera need a separate procedure (separate FAQ) | Dead end for camera-less iPads | Typed code is a first-class path, not a fallback |
| Scanning the *wrong* QR (the OTP one) gives "Reading Error", "authseed not found", "HSBID not found", "version x is expected" | Raw internal messages | QR payloads are typed and versioned; a wrong QR says *which* QR it is and where to find the right one |
| After some app updates: "An integrity error has occurred. Please reinstall this application" or "This device is not authenticated"; fix = reinstall + authenticate again | Lost setup on update | Enrolment state lives in the Keychain (this-device-only) and survives updates; the device key is re-checked, not re-created |
| "Security code has expired" when the admin-set validity ends | User has to restart from the PC | Expiry is shown in advance on the home screen; renewal is a Face ID tap while the device is still trusted |

## 2. Signing in and approvals

| Their flow | Friction | Gerbang Trust |
| --- | --- | --- |
| Push approval: browser says "Please approve the login" → open the OTP app → tap **Allow** | Plain Allow invites reflex taps (MFA fatigue) | Number matching + Secure Enclave signature + automatic block of bursts |
| OTP app is limited to **one device per user** | Phone change is painful | Each device has its own key; a trusted device can approve a new one (same number-matching sheet) |
| Backup/import exists, but **after an import push approval stops working**; only typed OTPs | Migration degrades security *and* convenience | No shared secret to export: a new phone simply enrols. Encrypted backup (from Gerbang core) only for optional TOTP fallback codes |
| Emergency OTP that an admin issues in advance | Needs admin | Same idea kept as the last fallback, but the approval path avoids needing it |
| Registration error "Failed to confirm with server. Click resume to try to scan again or quit" | Unclear | Typed errors with a single next step |
| New login screen (Mar 2026): ID → "keep me signed in?" → certificate prompt (browser-dependent) → password → OTP | Up to 5 screens | Passkey sign-in (written, needs a relying party) + device key approval = one Face ID |

## 3. Policy model (admin "browser policy group")

Documented switches: save username, save password, save cookies, save form data, **allow long press** (which is also what allows copy),
allow camera, allow GPS, **clear clipboard on app switch**, **force PIN lock** with minimum length, enforce HTTPS, initial page URL,
auto-bookmarks from SSO apps, **up to 10 bookmarks**. Policy is assigned **per device**, by hand, in the admin console.

| Gap | Gerbang Trust |
| --- | --- |
| Copy control is tied to long-press, so users also lose text selection (App Store review: "copy selection barely works") | Selection and zoom stay; only *taking text out* is blocked (native menu + script + clipboard) |
| No per-site rules: one policy for the whole browser | Per-site rules with most-specific match, minimum device trust and step-up |
| No device-health input: a jailbroken or outdated phone with a certificate gets the same access | Continuous posture (passcode, OS, jailbreak signs, Secure Enclave, recording) feeds every decision |
| Policy assigned per device by hand | Policy can arrive by MDM **Managed App Configuration** (`com.apple.configuration.managed`), validated before use, with a built-in default |
| 10 bookmarks max | Workspace list from policy, no fixed cap |
| PIN lock is a separate app PIN (separate FAQ on forgotten PINs) | App lock uses Face ID / device passcode; nothing new to forget |

## 4. Browsing and content

| Their behaviour | Gerbang Trust |
| --- | --- |
| No downloads, which also blocks attachment previews that need a download (Office files in Outlook web on Android; workaround: change user agent) | View-only inline preview for anything WebKit renders, when downloads are off |
| iOS: screenshots can't be blocked (stated); screen recording, AirPlay and printing blocked | Same platform limit stated honestly; recording hides the page *and* lowers trust live; screenshots are logged; app-switcher snapshot is blurred |
| Login session "not configured"; app killed in background → sign in again | App lock on return; session state stays in memory; re-entry is a Face ID, not a full login |
| "Denied by HTTPS enforcement policy — open the site in a different web browser" | Block screen says what rule applied and the one thing that would fix it |
| Access denied by policy: "please check your access condition" | "Why is this blocked?" names the rule, the device finding and the fix |
| Unread-mail notifications need portal setup and only cover the inbox | Out of scope (notifications need a server) |

## 5. App Store signals

- Secure browser, Japan: 1.5★ from 184 ratings. Visible reviews: attachments won't open, update failures, inbox errors, text selection and zoom.
- OTP app: 3.0★ from 4 ratings. Review: import from the old app comes up empty.
- Release notes 2025–2026: "minor updates and fixes", one icon/colour refresh (Dec 2024), one new Settings screen (Aug 2024).

## Sources (help centre articles read)

Setup: Installing Secure Browser and device authentication (iOS); List of setup procedures; Browser policy group settings;
Assigning browser policy groups. Sign-in: Login flow using a one-time password (legacy); New login screen; Device certificate login;
Login denied by access policy; OTP via connected application; Lock import/export (iOS). FAQ: Error messages for Secure Browser for iOS;
Limitations and prohibited actions; Troubleshooting guide; Update requires device authentication; Login session length;
Cannot preview email attachments; Unread email notification; What is Secure Browser. Plus App Store listings (JP, global).
