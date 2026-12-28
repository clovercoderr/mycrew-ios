import CrewKit
import SwiftUI
import WebKit

/// The domain's own sign-in page, unchanged. The app never reads or fills in what is typed there; it only takes the
/// finished sign-in of the one host it connects to.
///
/// The way in can be swapped (for example for the system sign-in sheet): it takes an address and answers with a `Result`.
struct DomainPage: View {
    enum Result { case passed(FrontDoorPass), refused, cancelled }

    let base: URL
    let done: (Result) -> Void
    @StateObject private var page: DomainPageModel
    @Environment(\.theme) private var theme

    init(base: URL, done: @escaping (Result) -> Void) {
        (self.base, self.done) = (base, done)
        _page = StateObject(wrappedValue: DomainPageModel(base: base))
    }

    var body: some View {
        WebView(view: page.view)
            .ignoresSafeArea(edges: .bottom)
            .overlay {
                if page.hasFailed {
                    Hint(title: "The page couldn't be loaded", action: "Try again") { page.load() }
                        .zoomFrame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.bg)
                } else if page.isLoading { ProgressView() }
            }
            // The host of the page being shown, so nobody types a password into the wrong one.
            .safeAreaInset(edge: .top, spacing: 0) {
                ZStack {
                    VStack(spacing: 0) {
                        Text("Sign in").style(.title).foregroundStyle(theme.textStrong).accessibilityAddTraits(.isHeader)
                        HStack(spacing: 4) { Icon("lock", 11); Text(verbatim: page.host).style(.row).lineLimit(1).truncationMode(.middle) }.foregroundStyle(theme.muted)
                    }
                    .zoomPadding(.horizontal, 56)
                    HStack { FloatingButton("Close", "x") { done(.cancelled) }; Spacer(minLength: 0) }
                }
                .zoomPadding(12)
                .background(theme.bg)
            }
        .interactiveDismissDisabled()
        .onAppear {
            page.finish = done
            page.load()
        }
    }
}

private struct WebView: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

@MainActor
private final class DomainPageModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published var host: String
    @Published var isLoading = true
    @Published var hasFailed = false
    var finish: (DomainPage.Result) -> Void = { _ in }

    let view: WKWebView
    private let base: URL
    private var isDone = false

    init(base: URL) {
        self.base = base
        host = base.host() ?? ""
        // Nothing of this sign-in stays on disk outside the Keychain.
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        view = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
    }

    /// A small address without the code in it: once Kiro Crew itself answers there, the door is open.
    func load() {
        (hasFailed, isLoading) = (false, true)
        view.load(URLRequest(url: base.appending(path: "api/version"), cachePolicy: .reloadIgnoringLocalCacheData))
    }

    private func isHome(_ url: URL?) -> Bool {
        url?.scheme == base.scheme && url?.host() == base.host() && url?.port == base.port && url?.path().hasPrefix("/cdn-cgi/") == false
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard response.isForMainFrame, let answer = response.response as? HTTPURLResponse else { return .allow }
        if isHome(answer.url) {
            let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
            if let pass = FrontDoorPass(cookies: cookies, for: base) {
                end(.passed(pass))
                return .cancel
            }
        } else if answer.statusCode == 403, answer.url?.path().hasPrefix("/cdn-cgi/access/") == true {
            end(.refused)
            return .cancel
        }
        return .allow
    }

    private func end(_ result: DomainPage.Result) {
        if isDone { return }
        isDone = true
        finish(result)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        host = webView.url?.host() ?? host
        isLoading = false
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { isLoading = true }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { isLoading = false }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { failed(error) }

    private func failed(_ error: any Error) {
        isLoading = false
        // A page that sends itself somewhere else reports its first load as cancelled.
        if !isDone, (error as NSError).domain == NSURLErrorDomain, (error as NSError).code != NSURLErrorCancelled { hasFailed = true }
    }

    /// Links that want a new window open in the same page.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(action.request)
        return nil
    }
}
