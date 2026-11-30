import UIKit
import WebKit

/// WebKit reports the frame a download replaces with this error code, which the public headers leave unnamed.
private let frameReplacedByDownload = 204

/// Browser shell for one MarketPulse server, the iOS counterpart of MainActivity.java.
final class ServerViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private static let background = UIColor(red: 11 / 255, green: 19 / 255, blue: 28 / 255, alpha: 1)
    private static let accent = UIColor(red: 46 / 255, green: 226 / 255, blue: 180 / 255, alpha: 1)
    private static let muted = UIColor(red: 154 / 255, green: 171 / 255, blue: 187 / 255, alpha: 1)

    let webView: WKWebView
    private let downloads = DownloadCoordinator()
    private var origin: URL?
    private var asksForServerOnAppear = false

    private let hostLabel = UILabel()
    private let connectButton = UIButton(type: .system)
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
    var showsFailureNotice: Bool { !notice.isHidden && !retryButton.isHidden }

    init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.dataDetectorTypes = []
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Self.background

        let bar = UIView()
        bar.backgroundColor = Self.background
        hostLabel.font = .preferredFont(forTextStyle: .footnote)
        hostLabel.textColor = Self.muted
        hostLabel.lineBreakMode = .byTruncatingMiddle
        hostLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        hostLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        connectButton.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        configure(connectButton, as: "连接服务器", #selector(askForServer))
        configure(retryButton, as: "重试", #selector(retry))
        progress.progressTintColor = Self.accent
        progress.trackTintColor = .clear
        progress.isHidden = true

        noticeTitle.font = .preferredFont(forTextStyle: .title3)
        noticeTitle.textColor = Self.accent
        noticeDetail.font = .preferredFont(forTextStyle: .footnote)
        noticeDetail.textColor = Self.muted
        noticeDetail.numberOfLines = 0
        noticeDetail.textAlignment = .center
        retryButton.isHidden = true
        let actions = UIStackView(arrangedSubviews: [retryButton, action("连接服务器", #selector(askForServer))])
        actions.spacing = 24
        notice.axis = .vertical
        notice.spacing = 10
        notice.alignment = .center
        for item in [noticeTitle, noticeDetail, actions] { notice.addArrangedSubview(item) }
        notice.isHidden = true

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.backgroundColor = Self.background
        webView.isOpaque = false
        webView.scrollView.backgroundColor = Self.background
        webView.allowsLinkPreview = false
        webView.scrollView.keyboardDismissMode = .interactive
        onDownload = { [weak self] file in self?.share(file) }

        for subview in [bar, hostLabel, connectButton, progress, webView, notice] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: safe.topAnchor),
            bar.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 44),
            hostLabel.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 16),
            hostLabel.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            hostLabel.trailingAnchor.constraint(lessThanOrEqualTo: connectButton.leadingAnchor, constant: -8),
            connectButton.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -8),
            connectButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            connectButton.heightAnchor.constraint(equalTo: bar.heightAnchor),
            progress.topAnchor.constraint(equalTo: bar.bottomAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.topAnchor.constraint(equalTo: bar.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            notice.centerXAnchor.constraint(equalTo: webView.centerXAnchor),
            notice.centerYAnchor.constraint(equalTo: webView.centerYAnchor),
            notice.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 32),
            notice.trailingAnchor.constraint(lessThanOrEqualTo: safe.trailingAnchor, constant: -32),
        ])

        if let origin = ServerAddress.stored() {
            open(origin, remember: false)
        } else {
            asksForServerOnAppear = true
            showNotice(title: "尚未连接服务器", detail: ServerPrompt.message, offersRetry: false)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard asksForServerOnAppear else { return }
        asksForServerOnAppear = false
        askForServer()
    }

    @objc private func askForServer() {
        let text = (ServerAddress.stored() ?? ServerAddress.usual).absoluteString
        let prompt = ServerPrompt.make(text: text) { [weak self] origin in self?.open(origin, remember: true) }
        prompt.popoverPresentationController?.sourceView = connectButton
        prompt.popoverPresentationController?.sourceRect = connectButton.bounds
        present(prompt, animated: true)
    }

    @objc private func retry() {
        guard let origin else { return }
        open(origin, remember: false)
    }

    private func open(_ origin: URL, remember: Bool) {
        if remember { UserDefaults.standard.set(origin.absoluteString, forKey: ServerAddress.storedKey) }
        self.origin = origin
        hostLabel.text = ServerAddress.label(origin)
        notice.isHidden = true
        webView.load(URLRequest(url: origin))
    }

    private func showNotice(title: String, detail: String, offersRetry: Bool) {
        noticeTitle.text = title
        noticeDetail.text = detail
        retryButton.isHidden = !offersRetry
        notice.isHidden = false
        progress.isHidden = true
    }

    private func action(_ title: String, _ selector: Selector) -> UIButton {
        let button = UIButton(type: .system)
        configure(button, as: title, selector)
        return button
    }

    private func configure(_ button: UIButton, as title: String, _ selector: Selector) {
        button.setTitle(title, for: .normal)
        button.tintColor = Self.accent
        button.addTarget(self, action: selector, for: .touchUpInside)
    }

    private func share(_ file: URL) {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = connectButton
        sheet.popoverPresentationController?.sourceRect = connectButton.bounds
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
        if let origin, ServerAddress.isSameOrigin(url, as: origin) {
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
        let target = origin.map(ServerAddress.label) ?? ""
        let reason = failure.domain == NSURLErrorDomain ? failure.localizedDescription : "请检查地址和端口。"
        showNotice(title: "无法连接到服务器", detail: [target, reason].filter { !$0.isEmpty }.joined(separator: "\n"), offersRetry: true)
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
