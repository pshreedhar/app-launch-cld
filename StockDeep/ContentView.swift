import SwiftUI
import WebKit

enum Site: String, CaseIterable, Identifiable {
    case stockRoI = "StockRoI"
    case deepPocket = "DeepPocket"
    case favourites = "Favourites"
    case memorygame = "MemoryGame"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stockRoI:   return "StockRoI"
        case .deepPocket: return "DeepPocket"
        case .favourites: return "Favourites"
        case .memorygame: return "MemoryGame"        
        }
    }

    var icon: String {   // SF Symbol shown in the tab bar
        switch self {
        case .stockRoI:   return "chart.line.uptrend.xyaxis"
        case .deepPocket: return "creditcard.fill"
        case .favourites: return "star.fill"
        case .memorygame: return "memorychip"        
        }
    }

    var storeID: UUID {   // separate, persistent storage per site (iOS 17+)
        switch self {
        case .stockRoI:   return UUID(uuidString: "6A1B2C3D-0000-4000-8000-000000000001")!
        case .deepPocket: return UUID(uuidString: "6A1B2C3D-0000-4000-8000-000000000002")!
        case .favourites: return UUID(uuidString: "6A1B2C3D-0000-4000-8000-000000000003")!
        case .memorygame: return UUID(uuidString: "6A1B2C3D-0000-4000-8000-000000000004")!

        }
    }

    var url: URL {
        switch self {
        case .stockRoI:   return URL(string: "https://www.txsolve.com/stockroi99")!
        case .deepPocket: return URL(string: "https://www.txsolve.com/testdp")!
        case .favourites: return URL(string: "https://www.txsolve.com/ungalchoice99")!
        case .memorygame: return URL(string: "https://www.txsolve.com/memorygame")!

        }
    }
}

struct ContentView: View {
    @StateObject private var store = WebStore()
    @AppStorage("lastSite") private var lastSite = Site.stockRoI.rawValue

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some View {
        TabView(selection: $lastSite) {
            ForEach(Site.allCases) { site in
                WebViewHost(webView: store.webView(for: site))
                    .onAppear { store.show(site) }   // loads on first visit, keeps state afterwards
                    .tabItem { Label(site.title, systemImage: site.icon) }
                    .tag(site.rawValue)
            }
        }
    }
}

struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
