import UIKit
import WebKit

/// WebKit reports the frame a download replaces with this error code, which the public headers leave unnamed.
private let frameReplacedByDownload = 204

/// The server's full web app, for everything the native screens do not do yet. The address is fixed by the native
/// settings, the login is copied over, and the page fills the controller's view.
final class ServerViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private static let background = UIColor(red: 11 / 255, green: 19 / 255, blue: 28 / 255, alpha: 1)
    private static let accent = UIColor(red: 46 / 255, green: 226 / 255, blue: 180 / 255, alpha: 1)
    private static let muted = UIColor(red: 154 / 255, green: 171 / 255, blue: 187 / 255, alpha: 1)

    let webView: WKWebView
    private let downloads = DownloadCoordinator()
    private let server: URL
    private let loadsAutomatically: Bool

    private let progress = UIProgressView(progressViewStyle: .bar)
    private let notice = UIStackView()
    private let noticeTitle = UILabel()
    private let noticeDetail = UILabel()
    private let retryButton = UIButton(type: .system)

    /// Receives each file the page downloads, such as the exported CSV.
    var onDownload: (@MainActor (URL) -> Void)? {
        get { downloads.completion }
        set { downloads.completion = newValue }
    }

    /// Whether the「无法连接到服务器」notice covers the page.
    var showsFailureNotice: Bool { !notice.isHidden }

    /// `loadsAutomatically` is off only in tests, which drive the web view themselves.
    init(server: URL, loadsAutomatically: Bool = true) {
        self.server = server
        self.loadsAutomatically = loadsAutomatically
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.dataDetectorTypes = []
        for script in PageScript.all { configuration.userContentController.addUserScript(script) }
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Self.background

        configure(retryButton, as: "重试", #selector(retry))
        let actions = UIStackView(arrangedSubviews: [retryButton])
        noticeTitle.font = .preferredFont(forTextStyle: .title3)
        noticeTitle.textColor = Self.accent
        noticeDetail.font = .preferredFont(forTextStyle: .footnote)
        noticeDetail.textColor = Self.muted
        noticeDetail.numberOfLines = 0
        noticeDetail.textAlignment = .center
        notice.axis = .vertical
        notice.spacing = 10
        notice.alignment = .center
        for item in [noticeTitle, noticeDetail, actions] { notice.addArrangedSubview(item) }
        notice.isHidden = true
        progress.progressTintColor = Self.accent
        progress.trackTintColor = .clear
        progress.isHidden = true

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.backgroundColor = Self.background
        webView.isOpaque = false
        webView.scrollView.backgroundColor = Self.background
        webView.allowsLinkPreview = false
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        webView.scrollView.keyboardDismissMode = .interactive
        onDownload = { [weak self] file in self?.share(file) }

        for subview in [progress, webView, notice] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            progress.topAnchor.constraint(equalTo: view.topAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            notice.centerXAnchor.constraint(equalTo: webView.centerXAnchor),
            notice.centerYAnchor.constraint(equalTo: webView.centerYAnchor),
            notice.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 32),
            notice.trailingAnchor.constraint(lessThanOrEqualTo: safe.trailingAnchor, constant: -32),
        ])

        if loadsAutomatically {
            Task { @MainActor in
                await copySessionCookies()
                load()
            }
        }
    }

    /// Copies the login the native screens established, so the web app starts signed in.
    func adoptSession() {
        Task { @MainActor in await copySessionCookies() }
    }

    private func copySessionCookies() async {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        for cookie in URLSession.shared.configuration.httpCookieStorage?.cookies(for: server) ?? [] {
            await store.setCookie(cookie)
        }
    }

    @objc private func retry() {
        load()
    }

    private func load() {
        notice.isHidden = true
        webView.load(URLRequest(url: server))
    }

    private func showNotice(title: String, detail: String) {
        noticeTitle.text = title
        noticeDetail.text = detail
        notice.isHidden = false
        progress.isHidden = true
    }

    private func configure(_ button: UIButton, as title: String, _ selector: Selector) {
        button.setTitle(title, for: .normal)
        button.tintColor = Self.accent
        button.addTarget(self, action: selector, for: .touchUpInside)
    }

    private func share(_ file: URL) {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        sheet.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: file) }
        present(sheet, animated: true)
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload, navigationAction.targetFrame?.isMainFrame ?? true {
            decisionHandler(.download)
            return
        }
        guard let url = navigationAction.request.url, url.absoluteString != "about:blank" else {
            decisionHandler(.allow)
            return
        }
        if ServerAddress.isSameOrigin(url, as: server) {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        let isLink = (navigationAction.targetFrame?.isMainFrame ?? true) && navigationAction.navigationType == .linkActivated
        if isLink, ["http", "https", "mailto", "tel"].contains(url.scheme?.lowercased() ?? "") {
            UIApplication.shared.open(url)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(navigationResponse.isForMainFrame && !navigationResponse.canShowMIMEType ? .download : .allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = downloads
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = downloads
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        progress.setProgress(0.2, animated: false)
        progress.isHidden = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        notice.isHidden = true
        progress.setProgress(1, animated: true)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            self?.progress.isHidden = true
            self?.progress.setProgress(0, animated: false)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    /// Every failed load surfaces except the two the shell causes itself: a navigation it cancelled, and the
    /// frame a download replaces.
    private func report(_ error: Error) {
        let failure = error as NSError
        let cancelled = failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled
        let replacedByDownload = failure.domain == WKError.errorDomain && failure.code == frameReplacedByDownload
        guard !cancelled, !replacedByDownload else { return }
        let reason = failure.domain == NSURLErrorDomain ? failure.localizedDescription : "请检查地址和端口。"
        showNotice(title: "无法连接到服务器", detail: [ServerAddress.label(server), reason].joined(separator: "\n"))
    }

    // MARK: WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        UIApplication.shared.open(url)
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler(alert.textFields?.first?.text) })
        present(alert, animated: true)
    }
}
