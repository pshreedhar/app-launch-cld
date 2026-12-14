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
        case .memoryGame: return "MemoryGym"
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
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(Site.allCases) { site in
                Button { select(site) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: site.icon).font(.system(size: 20))
                        Text(site.title).font(.system(size: 10))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8).padding(.bottom, 4)
                    .foregroundColor(site.rawValue == lastSite ? .accentColor : .gray)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color(UIColor.systemBackground).ignoresSafeArea(edges: .bottom))
        .overlay(Divider(), alignment: .top)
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

struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
