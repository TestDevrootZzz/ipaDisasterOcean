import UIKit
import WebKit

final class ViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    private static let saveKey = "disaster_ocean_save"
    private static let bgColor = UIColor(red: 6/255, green: 18/255, blue: 28/255, alpha: 1)
    private var webView: WKWebView!

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .landscapeRight }

    override func loadView() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.websiteDataStore = .default()
        cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        cfg.setValue(true, forKey: "allowUniversalAccessFromFileURLs")
        if #available(iOS 14.0, *) {
            cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        }

        let ucc = WKUserContentController()
        ucc.add(WeakHandler(self), name: "iosSave")
        ucc.add(WeakHandler(self), name: "haptic")
        ucc.addUserScript(WKUserScript(source: Self.bridgeScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        cfg.userContentController = ucc

        webView = WKWebView(frame: .zero, configuration: cfg)
        webView.isOpaque = false
        webView.backgroundColor = Self.bgColor
        webView.scrollView.backgroundColor = Self.bgColor
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.alwaysBounceVertical = false
        webView.scrollView.alwaysBounceHorizontal = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        view = webView
        view.backgroundColor = Self.bgColor
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let indexURL = Bundle.main.url(forResource: "index", withExtension: "html") {
            webView.loadFileURL(indexURL, allowingReadAccessTo: indexURL.deletingLastPathComponent())
        }
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(appToBackground), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(appToBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(appToForeground), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
    }

    // MARK: - Save bridge (same API as Android's window.AndroidSave)
    private static func bridgeScript() -> String {
        let saved = UserDefaults.standard.string(forKey: saveKey) ?? ""
        var literal = "\"\""
        if let data = try? JSONSerialization.data(withJSONObject: [saved], options: []),
           let s = String(data: data, encoding: .utf8) {
            literal = String(s.dropFirst().dropLast())   // strip [ ]
        }
        return """
        (function(){
          var __iosSaved = \(literal);
          window.AndroidSave = {
            load: function(){ return __iosSaved; },
            save: function(s){ __iosSaved = String(s); try{ window.webkit.messageHandlers.iosSave.postMessage(__iosSaved); }catch(e){} }
          };
          var hv = function(p){
            var ms = 20;
            if (Array.isArray(p)) { ms = 0; for (var i=0;i<p.length;i+=2) ms += (+p[i]||0); }
            else ms = +p || 0;
            if (ms <= 0) return true;
            try{ window.webkit.messageHandlers.haptic.postMessage(ms); }catch(e){}
            return true;
          };
          try{ Object.defineProperty(navigator, 'vibrate', { value: hv, configurable: true, writable: true }); }
          catch(e){ try{ navigator.vibrate = hv; }catch(_){} }
          window.__iosApp = true;
        })();
        """
    }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        switch message.name {
        case "iosSave":
            if let s = message.body as? String {
                UserDefaults.standard.set(s, forKey: Self.saveKey)
            }
        case "haptic":
            let ms = (message.body as? NSNumber)?.doubleValue ?? 20
            let style: UIImpactFeedbackGenerator.FeedbackStyle = ms >= 60 ? .heavy : (ms >= 30 ? .medium : .light)
            let g = UIImpactFeedbackGenerator(style: style)
            g.prepare()
            g.impactOccurred()
        default: break
        }
    }

    // MARK: - Lifecycle → game (mirrors Android onPause/onResume)
    @objc private func appToBackground() {
        webView.evaluateJavaScript("try{window.__appBg&&__appBg(true);window.__game&&__game.api&&__game.api.persist&&__game.api.persist();if(window.api&&window.api.persist)window.api.persist()}catch(e){}", completionHandler: nil)
        UserDefaults.standard.synchronize()
    }

    @objc private func appToForeground() {
        webView.evaluateJavaScript("try{window.__appBg&&__appBg(false)}catch(e){}", completionHandler: nil)
    }

    // Reload if the WebContent process is killed by iOS (memory pressure) instead of showing a blank screen.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let ucc = webView.configuration.userContentController
        ucc.removeAllUserScripts()   // re-inject with the latest saved progress
        ucc.addUserScript(WKUserScript(source: Self.bridgeScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView.reload()
    }

    // Keep any accidental external links out of the game view.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url, url.isFileURL || url.scheme == "about" || url.scheme == "blob" || url.scheme == "data" {
            decisionHandler(.allow)
        } else {
            if let url = navigationAction.request.url { UIApplication.shared.open(url) }
            decisionHandler(.cancel)
        }
    }

    // JS dialogs
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(a, animated: true)
    }
}

/// Avoids the WKUserContentController → handler retain cycle.
final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(ucc, didReceive: message)
    }
}
