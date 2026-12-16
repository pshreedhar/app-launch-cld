import SwiftUI
import WebKit

enum Site: String, CaseIterable, Identifiable {
    case stockRoI = "StockRoI"
    case deepPocket = "DeepPocket"
    case favourites = "Favourites"
    case memoryGame = "MemoryGame"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stockRoI:   return "StockRoI"
        case .deepPocket: return "DeepPocket"
        case .favourites: return "Favourites"
        case .memoryGame: return "MemoryGame"
        }
    }

    var icon: String {   // SF Symbol shown in the tab bar
        switch self {
        case .stockRoI:   return "chart.line.uptrend.xyaxis"
        case .deepPocket: return "creditcard.fill"
        case .favourites: return "star.fill"
        case .memoryGame: return "gamecontroller.fill"
        }
    }

    var storeID: UUID {   // separate, persistent storage per site (iOS 17+)
        switch self {
        case .stockRoI:   return UUID(uuidString: "6A1B2C3D-0000-4000-8000-000000000001")!
        case .deepPocket: return UUID(uuidString: "6A1B2C3D-0000-4000-8000-000000000002")!
        case .favourites: return UUID(uuidString: "6A1B2C3D-0000-4000-8000-000000000003")!
        case .memoryGame: return UUID(uuidString: "6A1B2C3D-0000-4000-8000-000000000004")!
        }
    }

    var url: URL {
        switch self {
        case .stockRoI:   return URL(string: "https://www.txsolve.com/stockroi99")!
        case .deepPocket: return URL(string: "https://www.txsolve.com/testdp")!
        case .favourites: return URL(string: "https://www.txsolve.com/ungalchoice99")!
        case .memoryGame: return URL(string: "https://www.txsolve.com/memorygame")!
        }
    }
}

struct ContentView: View {
    @StateObject private var store = WebStore()
    @AppStorage("lastSite") private var lastSite = Site.stockRoI.rawValue
    @State private var visited: Set<String> = []
    @State private var diagMessage = ""
    @State private var showDiag = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                ForEach(Site.allCases) { site in
                    if visited.contains(site.rawValue) {
                        let active = site.rawValue == lastSite
                        WebViewHost(webView: store.webView(for: site))
                            .opacity(active ? 1 : 0)
                            .allowsHitTesting(active)
                            .zIndex(active ? 1 : 0)
                    }
                }
            }
            tabBar
        }
        .onAppear {
            let start = Site(rawValue: lastSite) ?? .stockRoI
            lastSite = start.rawValue
            visited.insert(start.rawValue)
            store.show(start)
        }
        .alert("Storage check", isPresented: $showDiag) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(diagMessage)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(Site.allCases) { site in
                VStack(spacing: 3) {
                    Image(systemName: site.icon).font(.system(size: 20))
                    Text(site.title).font(.system(size: 10))
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8).padding(.bottom, 4)
                .foregroundColor(site.rawValue == lastSite ? .accentColor : .gray)
                .contentShape(Rectangle())
                .onTapGesture { select(site) }
                .onLongPressGesture(minimumDuration: 0.7) { runDiagnostics(site) }   // hold a tab = storage check
                .accessibilityAddTraits(.isButton)
            }
        }
        .background(Color(UIColor.systemBackground).ignoresSafeArea(edges: .bottom))
        .overlay(Divider(), alignment: .top)
    }

    private func runDiagnostics(_ site: Site) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        guard visited.contains(site.rawValue) else {
            diagMessage = "Open the \(site.title) tab first, then hold it."
            showDiag = true
            return
        }
        store.diagnostics(for: site) { text in
            diagMessage = text
            showDiag = true
        }
    }

    private func select(_ site: Site) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if site.rawValue == lastSite {
            store.goHomeOrReload(site)      // tapped the active tab again
        } else {
            lastSite = site.rawValue
            visited.insert(site.rawValue)
            store.show(site)                // first visit loads, later visits keep state
        }
    }
}

extension WebStore {
    /// Re-tap on the active tab: if the user has navigated away from the tab's
    /// start page, go back to it; if already on it, reload it.
    func goHomeOrReload(_ site: Site) {
        let wv = webView(for: site)
        guard let current = wv.url else {
            wv.load(URLRequest(url: site.url))
            return
        }
        func key(_ u: URL) -> String {
            (u.host ?? "").lowercased() + "/" + u.path.split(separator: "/").joined(separator: "/").lowercased()
        }
        if key(current) == key(site.url) {
            wv.reload()
        } else {
            wv.load(URLRequest(url: site.url))
        }
    }
}

extension WebStore {
    /// Reports what the web view can actually see right now (for debugging persistence).
    func diagnostics(for site: Site, completion: @escaping (String) -> Void) {
        let wv = webView(for: site)
        let store = wv.configuration.websiteDataStore
        var lines = ["Tab: \(site.title)",
                     "Data store persistent: \(store.isPersistent ? "YES" : "NO")"]
        let backup = UserDefaults.standard.dictionary(forKey: "ls_backup_v2_\(site.rawValue)") as? [String: String] ?? [:]
        if backup.isEmpty {
            lines.append("Native backup: empty")
        } else {
            lines.append("Native backup (per frame origin):")
            for (origin, json) in backup.sorted(by: { $0.key < $1.key }) {
                lines.append("  \(origin): \(json.count) chars")
            }
        }
        store.httpCookieStore.getAllCookies { cookies in
            let sessionOnly = cookies.filter { $0.isSessionOnly }.count
            lines.append("Cookies: \(cookies.count) (\(sessionOnly) session-only)")
            let js = #"""
            let idb = 'n/a';
            try { idb = (await indexedDB.databases()).map(d => d.name).join(', ') || 'none'; } catch (e) { idb = 'unsupported'; }
            const ls = Object.keys(localStorage), ss = Object.keys(sessionStorage);
            let out = location.href + '\n'
              + 'localStorage (' + ls.length + '): ' + ls.slice(0, 8).join(', ') + '\n'
              + 'sessionStorage (' + ss.length + '): ' + ss.slice(0, 8).join(', ') + '\n'
              + 'IndexedDB: ' + idb + '\n';
            const frames = Array.from(document.querySelectorAll('iframe'));
            out += 'Iframes: ' + frames.length;
            frames.slice(0, 4).forEach((f, i) => {
              let info;
              try { info = 'localStorage ' + f.contentWindow.localStorage.length + ', sessionStorage ' + f.contentWindow.sessionStorage.length; }
              catch (e) { info = 'cross-origin (hidden from this check)'; }
              out += '\n #' + (i + 1) + ' ' + (f.src || 'no src').slice(0, 70) + ' [' + (f.getAttribute('sandbox') || 'no sandbox') + '] ' + info;
            });
            return out;
            """#
            DispatchQueue.main.async {
                wv.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { result in
                    switch result {
                    case .success(let value): lines.append("Page: \(value)")
                    case .failure(let error): lines.append("JS error: \(error.localizedDescription)")
                    }
                    DispatchQueue.main.async { completion(lines.joined(separator: "\n")) }
                }
            }
        }
    }
}

struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
