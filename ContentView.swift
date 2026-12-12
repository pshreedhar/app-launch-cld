import SwiftUI
import WebKit

struct WebView: UIViewRepresentable {
    let url: URL
    
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // Persistent storage
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        
        if #available(iOS 14.0, *) {
            config.defaultWebpagePreferences.allowsContentJavaScript = true
        }
        
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        return webView
    }
    
    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.load(URLRequest(url: url))
    }
}

struct ContentView: View {
    @State private var selectedURL: URL?
    
    var body: some View {
        VStack(spacing: 20) {
            Button("StockRoI") {
                selectedURL = URL(string: "https://www.txsolve.com/stockroi99")
            }
            .buttonStyle(.borderedProminent)
            
            Button("DeepPocket") {
                selectedURL = URL(string: "https://www.txsolve.com/testdp")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .sheet(item: $selectedURL) { url in
            WebView(url: url)
                .ignoresSafeArea()
        }
    }
}

extension URL: Identifiable {
    public var id: String { absoluteString }
}