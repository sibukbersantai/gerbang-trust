import GerbangTrustCore
import SwiftUI
import UIKit
import WebKit

/// WKWebView that refuses copy, cut, share and look-up while the policy forbids copying.
/// WKContentView forwards canPerformAction to its WKWebView, so overriding here
/// covers the native edit menu. The injected script below is a second layer.
final class GuardedWebView: WKWebView {
    var policy: ContentPolicy = .strict

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if !policy.allowCopy {
            let blocked: Set<String> = ["copy:", "cut:", "_share:", "_lookup:", "_translate:", "_define:"]
            if blocked.contains(NSStringFromSelector(action)) { return false }
        }
        if !policy.allowPrint, NSStringFromSelector(action) == "print:" { return false }
        return super.canPerformAction(action, withSender: sender)
    }

    override func buildMenu(with builder: UIMenuBuilder) {
        if !policy.allowCopy {
            builder.remove(menu: .share)
            builder.remove(menu: .lookup)
        }
        super.buildMenu(with: builder)
    }
}

enum GuardScript {
    static let handlerName = "gerbang"

    /// Runs in every frame before page scripts. Reads a flag the app flips when the policy changes.
    static let source = """
    (function () {
      if (window.__gerbangInstalled) { return; }
      window.__gerbangInstalled = true;
      window.__gerbangCopyBlocked = true;
      // Text stays selectable (reading, zoom, find) — only taking it out is blocked.
      var css = document.createElement('style');
      css.textContent = 'html.gerbang-nocopy img, html.gerbang-nocopy a { -webkit-touch-callout: none !important; }';
      document.documentElement.appendChild(css);
      document.documentElement.classList.add('gerbang-nocopy');
      ['copy', 'cut', 'dragstart'].forEach(function (type) {
        document.addEventListener(type, function (e) {
          if (!window.__gerbangCopyBlocked) { return; }
          e.preventDefault();
          e.stopImmediatePropagation();
          window.webkit.messageHandlers.\(handlerName).postMessage({ blocked: type });
        }, true);
      });
    })();
    """

    static func setCopyBlocked(_ blocked: Bool) -> String {
        """
        window.__gerbangCopyBlocked = \(blocked);
        document.documentElement.classList.toggle('gerbang-nocopy', \(blocked));
        """
    }
}

/// Secure browser surface. Every navigation, in every frame, goes through `decide`.
/// Cookies and cache live in a non-persistent store, so ending the session leaves nothing on disk.
struct SecureWebView: UIViewRepresentable {
    let url: URL
    let policy: ContentPolicy
    let controller: BrowserController
    let decide: @MainActor (String) -> AccessDecision
    let onEvent: @MainActor (BrowserEvent) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> GuardedWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(
            WKUserScript(source: GuardScript.source, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController.add(context.coordinator, name: GuardScript.handlerName)
        config.allowsInlineMediaPlayback = true

        let webView = GuardedWebView(frame: .zero, configuration: config)
        webView.policy = policy
        webView.navigationDelegate = context.coordinator
        webView.allowsLinkPreview = false // link previews can leak content into share sheets
        webView.isFindInteractionEnabled = true
        webView.allowsBackForwardNavigationGestures = true
        controller.attach(webView)
        context.coordinator.observePasteboard()
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: GuardedWebView, context: Context) {
        context.coordinator.parent = self
        guard webView.policy != policy else { return }
        webView.policy = policy
        webView.evaluateJavaScript(GuardScript.setCopyBlocked(!policy.allowCopy))
    }

    static func dismantleUIView(_ webView: GuardedWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: GuardScript.handlerName)
        coordinator.stopObservingPasteboard()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler, WKDownloadDelegate {
        var parent: SecureWebView
        private var pasteboardObserver: NSObjectProtocol?
        private var lastPasteboardChange = UIPasteboard.general.changeCount

        init(parent: SecureWebView) { self.parent = parent }

        // MARK: Navigation

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url else { return .cancel }
            switch url.scheme?.lowercased() {
            case "about", "blob", "data": return .allow
            case "https": break
            default:
                parent.onEvent(.contentBlocked(host: url.host ?? url.absoluteString,
                                               message: String(localized: "This link isn't secure (not https), so it can't open here.")))
                return .cancel
            }
            guard let host = url.host else { return .cancel }
            switch parent.decide(host) {
            case .allow:
                return .allow
            case .stepUp:
                parent.onEvent(.needsStepUp(host: host))
                return .cancel
            case .deny(let reason):
                parent.onEvent(.blocked(host: host, reason: reason))
                return .cancel
            }
        }

        /// Attachments: anything WebKit can render (PDF, images, Office files) opens inline
        /// in view-only mode, so users can read attachments even when downloads are off.
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            let policy = parent.policy
            let mime = navigationResponse.response.mimeType?.lowercased() ?? ""
            let isWebPage = mime == "text/html" || mime == "application/xhtml+xml"
            if navigationResponse.canShowMIMEType {
                if isWebPage || policy.allowInlinePreview { return .allow }
                parent.onEvent(.contentBlocked(host: navigationResponse.response.url?.host ?? "",
                                               message: String(localized: "Attachments can't be opened on this site.")))
                return .cancel
            }
            if policy.allowDownload { return .download }
            parent.onEvent(.contentBlocked(host: navigationResponse.response.url?.host ?? "",
                                           message: String(localized: "This file can't be downloaded or previewed on this site.")))
            return .cancel
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.evaluateJavaScript(GuardScript.setCopyBlocked(!parent.policy.allowCopy))
            parent.onEvent(.loaded(url: webView.url))
        }

        // MARK: Downloads (only reached when the policy allows them)

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                      suggestedFilename: String) async -> URL? {
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Downloads", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                     attributes: [.protectionKey: FileProtectionType.complete])
            let safeName = suggestedFilename.replacingOccurrences(of: "/", with: "_")
            let target = dir.appendingPathComponent(UUID().uuidString + "-" + safeName)
            parent.onEvent(.downloaded(name: safeName))
            return target
        }

        // MARK: Script messages and pasteboard

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["blocked"] as? String else { return }
            parent.onEvent(.copyBlocked(kind: type))
        }

        /// Last layer: if something still lands on the clipboard while copying is off, clear it.
        func observePasteboard() {
            pasteboardObserver = NotificationCenter.default.addObserver(
                forName: UIPasteboard.changedNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.parent.policy.allowCopy else { return }
                    let count = UIPasteboard.general.changeCount
                    guard count != self.lastPasteboardChange else { return }
                    UIPasteboard.general.items = []
                    self.lastPasteboardChange = UIPasteboard.general.changeCount
                    self.parent.onEvent(.copyBlocked(kind: "pasteboard"))
                }
            }
        }

        func stopObservingPasteboard() {
            if let pasteboardObserver { NotificationCenter.default.removeObserver(pasteboardObserver) }
        }
    }
}

enum BrowserEvent: Equatable {
    case loaded(url: URL?)
    /// The whole navigation was refused by policy.
    case blocked(host: String, reason: DenyReason)
    /// The page stays, but one action (download, preview, insecure link) was refused.
    case contentBlocked(host: String, message: String)
    case needsStepUp(host: String)
    case copyBlocked(kind: String)
    case downloaded(name: String)
}

/// Back/forward/reload/find state for the toolbar, observed from the web view.
@MainActor
@Observable
final class BrowserController {
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var isLoading = false
    private(set) var progress = 0.0
    private(set) var host: String?
    @ObservationIgnored private weak var webView: WKWebView?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    func attach(_ webView: WKWebView) {
        self.webView = webView
        observations = [
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.canGoBack = wv.canGoBack }
            },
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.canGoForward = wv.canGoForward }
            },
            webView.observe(\.isLoading, options: [.initial, .new]) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.isLoading = wv.isLoading }
            },
            webView.observe(\.estimatedProgress, options: [.initial, .new]) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.progress = wv.estimatedProgress }
            },
            webView.observe(\.url, options: [.initial, .new]) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.host = wv.url?.host }
            }
        ]
    }

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }
    func find() { webView?.findInteraction?.presentFindNavigator(showingReplace: false) }
}
