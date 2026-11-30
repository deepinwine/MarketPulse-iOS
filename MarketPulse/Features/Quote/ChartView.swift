import SwiftUI
import WebKit

/// A request for the chart script, numbered so each one is carried out exactly once.
struct ChartCommand: Equatable {
    enum Action: Equatable { case earlier, later, resetPointer }
    let number: Int
    let action: Action
}

/// Everything the chart script needs besides the bars.
struct ChartOptions: Encodable {
    let light: Bool
    let priceHeight: Int
    let panelHeight: Int
    let slots: [ChartSlot]
    let mode: OverlayMode
    let showTd9: Bool
    let showTd13: Bool
    let movingAverages: [MALine]
    let bullishStyle: BullishStyle
    let trigger: String?

    init(_ chart: ChartPreferences, light: Bool, trigger: String?) {
        self.light = light
        priceHeight = chart.priceHeight
        panelHeight = chart.panelHeight
        slots = chart.slots
        mode = chart.mode
        showTd9 = chart.showTd9
        showTd13 = chart.showTd13
        movingAverages = chart.movingAverages
        bullishStyle = chart.bullishStyle
        self.trigger = trigger
    }

    var json: String {
        (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}

/// The web chart script in a web view. Vertical drags pass through to the native page; the script takes
/// horizontal ones and pinches.
struct ChartView: UIViewRepresentable {
    var detail: String?
    var options: String
    var command: ChartCommand?
    var onSelect: @MainActor (String?) -> Void
    var onZoom: @MainActor (Double, Double) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelect: onSelect, onZoom: onZoom)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.userContentController.add(context.coordinator, name: "chart")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.allowsLinkPreview = false
        context.coordinator.webView = webView
        if let page = Self.page {
            webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(detail: detail, options: options, command: command)
    }

    private static var page: URL? {
        Bundle.main.url(forResource: "ChartBridge", withExtension: nil)?.appendingPathComponent("index.html")
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler {
        let onSelect: @MainActor (String?) -> Void
        let onZoom: @MainActor (Double, Double) -> Void
        weak var webView: WKWebView?
        private var ready = false
        private var detail: String?
        private var options = ""
        private var shownDetail: String?
        private var shownOptions = ""
        private var carriedOut: Int?

        init(onSelect: @escaping @MainActor (String?) -> Void, onZoom: @escaping @MainActor (Double, Double) -> Void) {
            self.onSelect = onSelect
            self.onZoom = onZoom
        }

        func update(detail: String?, options: String, command: ChartCommand?) {
            self.detail = detail
            self.options = options
            guard ready else { return }
            if let detail, detail != shownDetail || options != shownOptions {
                shownDetail = detail
                shownOptions = options
                run("MPChart.render(\(Self.literal(detail)), \(Self.literal(options)))")
            }
            if let command, command.number != carriedOut {
                carriedOut = command.number
                switch command.action {
                case .earlier: run("MPChart.pan(-1)")
                case .later: run("MPChart.pan(1)")
                case .resetPointer: run("MPChart.resetPointer()")
                }
            }
        }

        private func run(_ script: String) {
            webView?.evaluateJavaScript(script, completionHandler: nil)
        }

        private static func literal(_ text: String) -> String {
            (try? JSONEncoder().encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            switch body["type"] as? String {
            case "ready":
                ready = true
                update(detail: detail, options: options, command: nil)
            case "select":
                onSelect(body["time"] as? String)
            case "zoom":
                if let start = body["start"] as? Double, let end = body["end"] as? Double {
                    onZoom(start, end)
                }
            default:
                break
            }
        }
    }
}
