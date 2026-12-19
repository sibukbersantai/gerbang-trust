import Foundation

extension PolicyDocument {
    /// The example policy used by the demo and documented in README ("Managed configuration").
    /// Public sites are used so the demo works anywhere.
    public static let sample = PolicyDocument(
        version: 1,
        organisation: "demo.gerbang.dev",
        rules: [
            Rule(pattern: "*.wikipedia.org", minimumTrust: "limited", maxAuthAgeSeconds: nil,
                 content: Content(copy: true, download: true, preview: true, print: true, screenCapture: true)),
            Rule(pattern: "developer.apple.com", minimumTrust: "trusted", maxAuthAgeSeconds: nil,
                 content: Content(copy: false, download: false, preview: true, print: false, screenCapture: false)),
            Rule(pattern: "www.apple.com", minimumTrust: "trusted", maxAuthAgeSeconds: 300,
                 content: Content(copy: false, download: false, preview: true, print: false, screenCapture: false))
        ],
        baseline: Baseline(minimumOS: "17.6", requirePasscode: true, requireSecureEnclave: true, maxSignalAgeSeconds: 900),
        workspace: [
            Bookmark(title: "Knowledge base", url: "https://en.wikipedia.org/wiki/Zero_trust_architecture"),
            Bookmark(title: "Engineering docs", url: "https://developer.apple.com/documentation/cryptokit"),
            Bookmark(title: "Finance (needs Face ID)", url: "https://www.apple.com/"),
            Bookmark(title: "Not on the allowlist", url: "https://example.com/")
        ],
        appLock: AppLock(required: true, graceSeconds: 60),
        clearClipboardOnBackground: true,
        allowCamera: false,
        allowLocation: false)
}
