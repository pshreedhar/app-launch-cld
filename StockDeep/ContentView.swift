import SwiftUI
import WebKit

enum Site: String, CaseIterable, Identifiable {
    case stockRoI = "StockRoI"
    case deepPocket = "DeepPocket"

    var id: String { rawValue }
    var storeID: UUID {   // separate, persistent storage per site (iOS 17+)
        switch self {
        case .stockRoI:   return UUID(uuidString: "6A1B2C3D-0000-4000-8000-000000000001")!
        case .deepPocket: return UUID(uuidString: "6A1B2C3D-0000-4000-8000-000000000002")!
        }
    }
    var url: URL {
        switch self {
        case .stockRoI:   return URL(string: "https://www.txsolve.com/stockroi99")!
        case .deepPocket: return URL(string: "https://www.txsolve.com/testdp")!
        }
    }
}

struct ContentView: View {
    @StateObject private var store = WebStore()
    @State private var selected: Site?
    @AppStorage("lastSite") private var lastSite = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ForEach(Site.allCases) { site in
                    Button {
                        selected = site
                        lastSite = site.rawValue
                        store.show(site)
                    } label: {
                        Text(site.rawValue)
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(selected == site ? Color.blue : Color.gray.opacity(0.2))
                            .foregroundColor(selected == site ? .white : .primary)
                            .cornerRadius(10)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            ZStack {
                if let site = selected {
                    WebViewHost(webView: store.webView(for: site))
                        .id(site)
                } else {
                    Text("Tap a button to load a site")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear {
            if selected == nil, let site = Site(rawValue: lastSite) {
                selected = site
                store.show(site)   // reopen last used site automatically
            }
        }
    }
}

struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
