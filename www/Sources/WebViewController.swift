import UIKit
import WebKit

/// Avoids a retain cycle between WKUserContentController and the view controller.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// Shows the BRICKS IPTV screens (Resources/index.html).
/// Videos are handed to PlayerViewController, the app's own built-in player.
final class WebViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {

    private var web: WKWebView!

    override func loadView() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        // The page is loaded from the app's own files; let it reach IPTV servers
        // that do not send CORS headers.
        cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        cfg.setValue(true, forKey: "allowUniversalAccessFromFileURLs")

        let uc = WKUserContentController()
        uc.add(WeakScriptHandler(self), name: "bricks")
        let bridge = """
        window.BricksNative = {
          play: function (j) { window.webkit.messageHandlers.bricks.postMessage(String(j)); },
          version: function () { return 1; }
        };
        """
        uc.addUserScript(WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        cfg.userContentController = uc

        web = WKWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsBackForwardNavigationGestures = false
        web.navigationDelegate = self
        web.uiDelegate = self
        if #available(iOS 16.4, *) { web.isInspectable = true }
        view = web
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let url = Bundle.main.url(forResource: "index", withExtension: "html") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }

    // MARK: Messages from the page

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "bricks",
              let text = message.body as? String,
              let data = text.data(using: .utf8),
              let request = try? JSONDecoder().decode(PlayRequest.self, from: data),
              !request.items.isEmpty else { return }
        let player = PlayerViewController(request: request) { [weak self] result in
            self?.send(result)
        }
        present(player, animated: true)
    }

    private func send(_ result: PlayResult) {
        guard let data = try? JSONEncoder().encode(result),
              let json = String(data: data, encoding: .utf8),
              let wrapped = try? JSONSerialization.data(withJSONObject: [json], options: []),
              let arg = String(data: wrapped, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.bricksNativeDone && window.bricksNativeDone(\(arg)[0])", completionHandler: nil)
    }

    // MARK: Links (trailers, external players) open outside the app

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let u = navigationAction.request.url, let scheme = u.scheme?.lowercased(),
           !["file", "about", "data", "blob"].contains(scheme) {
            UIApplication.shared.open(u)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = navigationAction.request.url { UIApplication.shared.open(u) }
        return nil
    }
}
