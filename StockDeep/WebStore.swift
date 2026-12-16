import SwiftUI
import WebKit
import CoreLocation

final class WebStore: NSObject, ObservableObject {
    private var views: [Site: WKWebView] = [:]
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]
    var frameReports: [String: [String: String]] = [:]   // site -> frame href -> report json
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

// MARK: - localStorage backup (native copy per frame origin, restored if WebKit loses it)
// Works in the main page AND inside iframes (e.g. Wix HTML components on filesusr.com).
extension WebStore: WKScriptMessageHandler {
    private func backupKey(_ site: Site) -> String { "ls_backup_v2_\(site.rawValue)" }

    private func loadBackup(_ site: Site) -> [String: String] {
        UserDefaults.standard.dictionary(forKey: backupKey(site)) as? [String: String] ?? [:]
    }

    private func backupScript(site: Site) -> WKUserScript {
        let handler = "lsSync_\(site.rawValue)"
        var all: [String: Any] = [:]
        for (origin, json) in loadBackup(site) {
            if let d = json.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) { all[origin] = o }
        }
        let data = (try? JSONSerialization.data(withJSONObject: all)) ?? Data("{}".utf8)
        let snapJSON = String(data: data, encoding: .utf8) ?? "{}"
        let js = """
        (function(){
          var SNAPS = \(snapJSON);
          // Optional: hide IndexedDB inside Wix iframes so the page uses its own localStorage fallback
          // (which this backup then persists). Controlled per tab via Site.hidesIndexedDB.
          if (\(site.hidesIndexedDB ? "true" : "false") && window !== window.top && location.hostname.slice(-12) === "filesusr.com") {
            try { Object.defineProperty(window, "indexedDB", { value: undefined, configurable: true }); } catch (e) {}
          }
          var H = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers["\(handler)"];
          var origin = location.origin;
          var ls;
          try { ls = window.localStorage; void ls.length; } catch (e) { return; }
          if (!H || !origin || origin === "null") return;
          try {
            var snap = SNAPS[origin];
            if (snap && ls.length === 0) { for (var k in snap) { ls.setItem(k, snap[k]); } }
          } catch (e) {}
          function state() {
            var o = {};
            for (var i = 0; i < ls.length; i++) { var key = ls.key(i); o[key] = ls.getItem(key); }
            return JSON.stringify(o);
          }
          var last = null;
          try { last = state(); } catch (e) {}
          function dump() {
            try { var s = state(); if (s !== last) { last = s; H.postMessage(s); } } catch (e) {}
          }
          try {
            var P = Storage.prototype, s0 = P.setItem, r0 = P.removeItem, c0 = P.clear, t = null;
            var later = function () { clearTimeout(t); t = setTimeout(dump, 250); };
            P.setItem    = function () { var x = s0.apply(this, arguments); if (this === ls) later(); return x; };
            P.removeItem = function () { var x = r0.apply(this, arguments); if (this === ls) later(); return x; };
            P.clear      = function () { var x = c0.apply(this, arguments); if (this === ls) later(); return x; };
          } catch (e) {}
          setInterval(dump, 1500);
          document.addEventListener("visibilitychange", dump);
          window.addEventListener("pagehide", dump);
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false)
    }

    private func diagScript(site: Site) -> WKUserScript {
        let js = """
        (function(){
          var D = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers["frameDiag_\(site.rawValue)"];
          if (!D) return;
          var errs = [], probed = false;
          window.addEventListener("error", function (e) {
            errs.push((e.message || "error") + " @line " + (e.lineno || "?"));
            if (errs.length > 3) errs.shift();
          });
          window.addEventListener("unhandledrejection", function (e) {
            errs.push("promise: " + String((e.reason && e.reason.message) || e.reason));
            if (errs.length > 3) errs.shift();
          });
          var report = async function () {
            var r = { href: location.href.slice(0, 120), top: window === window.top };
            try { var a = Object.keys(localStorage); r.ls = a.length + " [" + a.slice(0, 6).join(", ") + "]"; } catch (e) { r.ls = "blocked"; }
            try { var b = Object.keys(sessionStorage); r.ss = b.length + " [" + b.slice(0, 6).join(", ") + "]"; } catch (e) { r.ss = "blocked"; }
            try { r.idb = (await indexedDB.databases()).map(function (d) { return d.name; }).join(", ") || "none"; } catch (e) { r.idb = "n/a"; }
            try { r.cookie = document.cookie.length; } catch (e) { r.cookie = "n/a"; }
            try {
              var em = document.getElementById("empty"), mn = document.getElementById("main");
              r.app = "KV " + (typeof window.KV) + (window.KV === window.localStorage ? " (=localStorage)" : "")
                + ", #empty.hidden=" + (em ? em.hidden : "n/a") + ", #main.hidden=" + (mn ? mn.hidden : "n/a");
            } catch (e) { r.app = "n/a"; }
            r.errs = errs.join(" | ") || "none";
            if (!probed) {
              probed = true;
              try {
                r.idbProbe = await new Promise(function (res) {
                  var t = setTimeout(function () { res("HANGS (no response in 2.5s)"); }, 2500);
                  var q = indexedDB.open("__probe__");
                  q.onsuccess = function () { clearTimeout(t); try { q.result.close(); indexedDB.deleteDatabase("__probe__"); } catch (e) {} res("ok"); };
                  q.onerror = function () { clearTimeout(t); res("error"); };
                });
              } catch (e) { r.idbProbe = "n/a (hidden)"; }
              window.__idbProbe = r.idbProbe;
            }
            r.idbProbe = window.__idbProbe;
            try { D.postMessage(JSON.stringify(r)); } catch (e) {}
          };
          setTimeout(report, 3000);
          setInterval(report, 8000);
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false)
    }

    func installLocalStorageBackup(on ucc: WKUserContentController, site: Site) {
        ucc.addUserScript(backupScript(site: site))
        ucc.addUserScript(diagScript(site: site))
        ucc.add(self, name: "lsSync_\(site.rawValue)")
        ucc.add(self, name: "frameDiag_\(site.rawValue)")
    }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name.hasPrefix("frameDiag_") {
            let siteName = String(message.name.dropFirst("frameDiag_".count))
            guard let json = message.body as? String else { return }
            var href = json
            if let d = json.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let h = o["href"] as? String { href = h }
            frameReports[siteName, default: [:]][href] = json
            return
        }
        guard let json = message.body as? String,
              let site = Site.allCases.first(where: { message.name == "lsSync_\($0.rawValue)" }) else { return }
        let o = message.frameInfo.securityOrigin
        let origin = o.port == 0 ? "\(o.`protocol`)://\(o.host)" : "\(o.`protocol`)://\(o.host):\(o.port)"
        var all = loadBackup(site)
        if all[origin] == json { return }
        all[origin] = json
        UserDefaults.standard.set(all, forKey: backupKey(site))
        // keep the embedded snapshot current so a reload never restores stale data
        if let wv = views[site] {
            let c = wv.configuration.userContentController
            c.removeAllUserScripts()
            c.addUserScript(backupScript(site: site))
            c.addUserScript(diagScript(site: site))
        }
    }
}
