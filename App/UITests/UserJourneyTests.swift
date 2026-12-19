import XCTest

/// Drives the app the way a person would, start to finish, and attaches a screenshot at every step.
/// CI exports the screenshots in order (see .github/workflows/ci.yml).
///
/// Face ID / passcode sheets are system UI that UI tests can't answer, so the app is launched with
/// GERBANG_UITEST=1, which treats each identity check as a match (debug builds only). The approval
/// sheet then also exposes the number "shown on the other screen" to the test.
final class UserJourneyTests: XCTestCase {
    var app: XCUIApplication!
    var step = 0
    var prefix = "J"

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Helpers

    func launch(_ mode: String, japanese: Bool = false) {
        app = XCUIApplication()
        app.launchEnvironment["GERBANG_UITEST"] = "1"
        app.launchEnvironment["GERBANG_DEMO"] = mode
        if japanese { app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"] }
        app.launch()
    }

    func snap(_ name: String) {
        step += 1
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = String(format: "%@%02d-%@", prefix, step, name)
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @discardableResult
    func wait(_ element: XCUIElement, _ timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Missing: \(element)", file: file, line: line)
        return element
    }

    /// Any element showing this text, as its label or its value (LabeledContent shows values).
    func text(_ s: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", s, s)).firstMatch
    }

    func button(containing s: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", s)).firstMatch
    }

    /// Scrolls the home list until the element is on screen.
    /// Scrolls until the element sits well inside the screen (not under the home indicator).
    func scrollTo(_ element: XCUIElement) {
        let bottom = app.windows.firstMatch.frame.maxY - 140
        var tries = 0
        while !(element.isHittable && element.frame.maxY < bottom) && tries < 6 {
            app.swipeUp()
            tries += 1
        }
        sleep(1) // let the list stop moving so the next tap lands
    }

    /// Taps "send" and returns the number on the other screen; retries once if the tap didn't land.
    func sendRequest(_ send: XCUIElement) -> String {
        scrollTo(send)
        send.tap()
        let number = app.staticTexts["approval-number"]
        if !number.waitForExistence(timeout: 4) {
            snap("diagnostic-after-first-tap")
            scrollTo(send)
            send.tap()
        }
        if !number.waitForExistence(timeout: 6) {
            snap("diagnostic-after-retry")
            print("DEBUG-TREE-START\n\(app.debugDescription)\nDEBUG-TREE-END")
        }
        return wait(number, 1).label
    }

    /// Uses the field's clear button, as a person would.
    func clearField(_ field: XCUIElement) {
        field.tap()
        let clear = field.buttons.firstMatch
        if clear.waitForExistence(timeout: 2) { clear.tap() }
    }

    func approvalNumber() -> String {
        wait(app.staticTexts["approval-number"]).label
    }

    // MARK: Journeys (run in name order)

    /// First-time setup: wrong inputs get clear errors, then a valid code enrols the device.
    func test01_Setup() {
        prefix = "A"
        launch("onboarding")
        wait(app.navigationBars["Set up this device"])
        snap("setup-screen")

        let field = wait(app.textFields["setup-code"])
        field.tap()
        field.typeText("K7QD-2M\n")
        wait(text("Check the setup code"))
        snap("error-short-code")

        clearField(field)
        field.typeText("otpauth://totp/Acme:yuda?secret=JBSWY3DPEHPK3PXP\n")
        wait(text("That's a sign-in code QR, not a setup QR"))
        snap("error-wrong-qr")

        clearField(field)
        field.typeText("https://mail.example.com/inbox\n")
        wait(text("That's a website link, not a setup QR"))
        snap("error-website-link")

        clearField(field)
        field.typeText("K7QD-2M9X") // submits itself at 8 characters
        wait(text("Waiting for your IT team to approve this device"), 4)
        snap("waiting-for-approval")

        wait(app.navigationBars["Gerbang Trust"], 15)
        snap("home-after-setup")
        app.swipeUp()
        snap("home-scrolled")
    }

    /// Browsing: allowed site, view-only site, a site that needs an identity check, and a blocked site.
    func test02_WorkSites() {
        prefix = "B"
        launch("home")
        wait(app.navigationBars["Gerbang Trust"])

        button(containing: "Knowledge base").tap()
        wait(app.webViews.firstMatch, 20)
        sleep(4)
        snap("knowledge-base-copy-allowed")
        app.buttons["Find on page"].tap()
        sleep(1)
        snap("find-on-page")
        app.navigationBars.buttons["Close"].tap()

        wait(button(containing: "Engineering docs")).tap()
        wait(app.webViews.firstMatch, 20)
        sleep(4)
        snap("engineering-docs-view-only")
        app.navigationBars.buttons["Close"].tap()

        wait(button(containing: "Finance")).tap()
        wait(app.webViews.firstMatch, 20) // identity check passes (simulated), then the site opens
        sleep(4)
        snap("finance-after-identity-check")
        app.navigationBars.buttons["Close"].tap()

        wait(button(containing: "Not on the allowlist")).tap()
        wait(app.navigationBars["Why this site is blocked"])
        snap("blocked-site-explained")
        app.buttons["Done"].tap()
        snap("back-home")
    }

    /// Sign-in requests: approve with the right number, a wrong number, "it wasn't me", and a burst.
    func test03_SignInRequests() {
        prefix = "C"
        launch("home")
        wait(app.navigationBars["Gerbang Trust"])
        let send = button(containing: "Send a test sign-in request")
        scrollTo(send)

        let right = sendRequest(send)
        snap("request-shown")
        app.buttons["Number \(right)"].tap()
        scrollTo(wait(text("Approved")))
        snap("approved")

        let correct = sendRequest(send)
        let wrong = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Number ' AND label != %@", "Number \(correct)")).firstMatch
        wrong.tap()
        scrollTo(wait(text("Declined: the number didn't match")))
        snap("wrong-number-declined")

        _ = sendRequest(send)
        app.buttons["No, it wasn't me"].tap()
        scrollTo(wait(text("Declined by you")))
        snap("declined-by-user")

        // More requests in a few minutes: the app blocks them. Tap until the block shows (at most 3 more).
        let blocked = text("Blocked: too many requests")
        for _ in 0..<3 where !blocked.exists {
            scrollTo(send)
            send.tap()
            _ = blocked.waitForExistence(timeout: 3)
        }
        wait(blocked)
        app.swipeDown(); app.swipeDown()
        snap("burst-blocked")

        let log = button(containing: "Activity log")
        scrollTo(log)
        log.tap()
        wait(app.navigationBars["Activity log"])
        snap("activity-log")
    }

    /// IT team actions: lock and unlock the account, remove the device's access, reset setup.
    func test04_ITTeamActions() {
        prefix = "D"
        launch("home")
        wait(app.navigationBars["Gerbang Trust"])

        let lock = button(containing: "Lock my account")
        scrollTo(lock)
        lock.tap()
        app.swipeDown(); app.swipeDown()
        snap("account-locked")

        let unlock = button(containing: "Unlock my account")
        scrollTo(unlock)
        unlock.tap()
        app.swipeDown(); app.swipeDown()
        snap("account-unlocked")

        let remove = button(containing: "Remove this device's access")
        scrollTo(remove)
        remove.tap()
        app.swipeDown(); app.swipeDown()
        snap("device-access-removed")

        let reset = button(containing: "Reset setup on this device")
        scrollTo(reset)
        reset.tap()
        wait(app.navigationBars["Set up this device"])
        snap("back-to-setup")
    }

    /// Returning to the app: lock screen, unlock, and renewing access before it ends.
    func test05_LockAndRenew() {
        prefix = "E"
        launch("locked")
        wait(text("Gerbang Trust is locked"))
        snap("locked")
        button(containing: "Unlock with").tap()
        wait(app.navigationBars["Gerbang Trust"])
        snap("unlocked-home-with-renewal")

        button(containing: "Tap to renew").tap()
        let renewal = button(containing: "Tap to renew")
        XCTAssertTrue(renewal.waitForNonExistence(timeout: 5))
        snap("renewed")
    }

    /// The main flow again in Japanese.
    func test06_Japanese() {
        prefix = "F"
        launch("onboarding", japanese: true)
        wait(app.navigationBars["このデバイスを設定"])
        snap("ja-setup")
        let field = wait(app.textFields["setup-code"])
        field.tap()
        field.typeText("otpauth://totp/Acme:yuda?secret=JBSWY3DPEHPK3PXP\n")
        wait(text("これはサインインコード用のQRで、セットアップ用ではありません"))
        snap("ja-error-wrong-qr")
        clearField(field)
        field.typeText("K7QD-2M9X")
        wait(app.navigationBars["Gerbang Trust"], 15)
        snap("ja-home")

        button(containing: "Not on the allowlist").tap()
        wait(app.navigationBars["このサイトがブロックされた理由"])
        snap("ja-blocked-site")
        app.buttons["完了"].tap()

        let send = button(containing: "テストのサインイン要求を送る")
        scrollTo(send)
        send.tap()
        let n = approvalNumber()
        snap("ja-request")
        app.buttons["番号 \(n)"].tap()
        wait(text("承認済み"))
        snap("ja-approved")
    }
}
