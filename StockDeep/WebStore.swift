import SwiftUI
import WebKit
import CoreLocation

final class WebStore: NSObject, ObservableObject {
    private var views: [Site: WKWebView] = [:]
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]
    private let locationManager = CLLocationManager()

    override init() {
        super.init()
        locationManager.requestWhenInUseAuthorization() // enables web geolocation
    }

    func webView(for site: Site) -> WKWebView {
        if let existing = views[site] { return existing }

        let config = WKWebViewConfiguration()
        if #available(iOS 17.0, *) {
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: site.storeID) // isolated + persistent
        } else {
            config.websiteDataStore = .default()
        }
        installLocalStorageBackup(on: config.userContentController, site: site)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []       // autoplay allowed
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.preferences.isFraudulentWebsiteWarningEnabled = false
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.defaultWebpagePreferences.preferredContentMode = .recommended
        config.limitsNavigationsToAppBoundDomains = false
        config.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1"

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true
        wv.allowsLinkPreview = true
        wv.scrollView.contentInsetAdjustmentBehavior = .automatic
        if #available(iOS 16.4, *) { wv.isInspectable = true }

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(handleRefresh(_:)), for: .valueChanged)
        wv.scrollView.refreshControl = refresh

        views[site] = wv
        return wv
    }

    func show(_ site: Site) {
        let wv = webView(for: site)
        if wv.url == nil { wv.load(URLRequest(url: site.url)) }
    }

    @objc private func handleRefresh(_ sender: UIRefreshControl) {
        if let wv = views.values.first(where: { $0.scrollView.refreshControl === sender }) {
            wv.reload()
        }
        sender.endRefreshing()
    }

    private var topVC: UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var vc = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        return vc
    }
}

// MARK: - Navigation
extension WebStore: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload { decisionHandler(.download); return }
        if let url = navigationAction.request.url, let scheme = url.scheme?.lowercased(),
           !["http", "https", "about", "blob", "data", "file"].contains(scheme) {
            UIApplication.shared.open(url) // tel:, mailto:, whatsapp:, upi:, itms-apps:, etc.
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(.performDefaultHandling, nil)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
}

// MARK: - UI (popups, alerts, permissions)
extension WebStore: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) } // target=_blank / window.open
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        topVC?.present(a, animated: true) ?? completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        topVC?.present(a, animated: true) ?? completionHandler(false)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(a.textFields?.first?.text) })
        topVC?.present(a, animated: true) ?? completionHandler(nil)
    }

    @available(iOS 15.0, *)
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant) // camera / microphone
    }

    @available(iOS 15.0, *)
    func webView(_ webView: WKWebView, requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }
}

// MARK: - Downloads
extension WebStore: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(suggestedFilename)
        downloadDestinations[ObjectIdentifier(download)] = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let dest = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        DispatchQueue.main.async {
            let vc = UIActivityViewController(activityItems: [dest], applicationActivities: nil)
            if let pop = vc.popoverPresentationController, let top = self.topVC?.view {
                pop.sourceView = top
                pop.sourceRect = CGRect(x: top.bounds.midX, y: top.bounds.midY, width: 0, height: 0)
            }
            self.topVC?.present(vc, animated: true)
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
    }
}

// MARK: - localStorage backup (native copy, restored if WebKit loses it)
extension WebStore: WKScriptMessageHandler {
    private func key(_ site: Site) -> String { "ls_backup_\(site.rawValue)" }

    func installLocalStorageBackup(on ucc: WKUserContentController, site: Site) {
        let handler = "lsSync_\(site.rawValue)"
        let snapshot = UserDefaults.standard.string(forKey: key(site)) ?? "null"
        let js = """
        (function(){
          if (window.top !== window) return;
          try {
            var snap = \(snapshot);
            if (snap && localStorage.length === 0) {
              for (var k in snap) { localStorage.setItem(k, snap[k]); }
            }
          } catch(e) {}
          var timer = null;
          function dump(){
            try {
              var o = {};
              for (var i = 0; i < localStorage.length; i++) { var k = localStorage.key(i); o[k] = localStorage.getItem(k); }
              window.webkit.messageHandlers.\(handler).postMessage(JSON.stringify(o));
            } catch(e) {}
          }
          function later(){ clearTimeout(timer); timer = setTimeout(dump, 300); }
          try {
            var P = Storage.prototype, s = P.setItem, r = P.removeItem, c = P.clear;
            P.setItem    = function(){ var x = s.apply(this, arguments); if (this === window.localStorage) later(); return x; };
            P.removeItem = function(){ var x = r.apply(this, arguments); if (this === window.localStorage) later(); return x; };
            P.clear      = function(){ var x = c.apply(this, arguments); if (this === window.localStorage) later(); return x; };
          } catch(e) {}
          document.addEventListener('visibilitychange', dump);
          window.addEventListener('pagehide', dump);
        })();
        """
        ucc.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        ucc.add(self, name: handler)
    }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let json = message.body as? String,
              let site = Site.allCases.first(where: { message.name == "lsSync_\($0.rawValue)" }) else { return }
        UserDefaults.standard.set(json, forKey: key(site))
    }
}
