import SwiftUI
import WebKit

/// Hosts the model's WKWebView in SwiftUI. The web view is owned by
/// `WebViewModel`, so it survives SwiftUI view updates.
struct WebDocView: NSViewRepresentable {
    let model: WebViewModel

    func makeNSView(context: Context) -> WKWebView {
        model.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
