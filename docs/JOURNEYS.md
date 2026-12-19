# User journeys (end to end)

`App/UITests/UserJourneyTests.swift` taps through the app like a person, start to finish, on an iPhone 17 Pro simulator in CI.
Every step saves a screenshot to `screenshots/journey/` (file names below).

What can't be simulated is stated plainly: Face ID / passcode sheets are system UI that UI tests can't answer, so debug builds
launched with `GERBANG_UITEST=1` treat each identity check as a match, and the test reads the number "shown on the other screen".
Neither hook exists in release builds. The QR camera, screen recording and the Secure Enclave key need a real iPhone.

| # | Journey | Steps (screenshot) |
| --- | --- | --- |
| A | First setup | A01 setup screen → A02 too-short code → A03 sign-in-code QR pasted by mistake → A04 website link by mistake → A05 valid code, submitted by itself, waiting for IT → A06 home → A07 home, scrolled |
| B | Work sites | B01 allowed site, copying allowed → B02 find on page → B03 view-only site (lock icon) → B04 site that needs a fresh identity check, opened after the check → B05 site not on the list, with the reason and "Open in Safari" → B06 back home |
| C | Sign-in requests | C01 request with three numbers → C02 right number: approved → C03 wrong number: declined → C04 "No, it wasn't me" → C05 a burst of requests: blocked → C06 activity log (unaltered) |
| D | IT team actions | D01 account locked (sites closed, work data removed) → D02 unlocked → D03 device access removed → D04 setup reset, back to the setup screen |
| E | Coming back | E01 lock screen → E02 unlocked, renewal reminder → E03 renewed |
| F | Japanese | F01 setup → F02 wrong QR → F03 home → F04 blocked site → F05 sign-in request → F06 approved |
