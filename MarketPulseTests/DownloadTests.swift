import XCTest
import WebKit
@testable import MarketPulse

final class DownloadTests: XCTestCase {
    /// The page exports CSV by clicking an anchor whose href is a blob URL. WKWebView turns that into a WKDownload
    /// only when the shell asks for one, so the whole hand-off is exercised here.
    @MainActor
    func testExportedFileReachesTheShell() async throws {
        let controller = ServerViewController(server: URL(string: "https://stock.example.com")!, loadsAutomatically: false)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.loadViewIfNeeded()

        let saved = expectation(description: "exported file saved")
        var exported: URL?
        controller.onDownload = { url in
            exported = url
            saved.fulfill()
        }

        let page = """
        <!doctype html><meta charset="utf-8"><a id="link" download="MOS筛选结果.csv">导出</a>
        <script>
          const link = document.getElementById('link')
          link.href = URL.createObjectURL(new Blob(['a,b\\n1,2\\n'], {type: 'text/csv'}))
        </script>
        """
        let webView = controller.webView
        webView.loadHTMLString(page, baseURL: nil)
        // The blank document that precedes ours is already "complete", so wait for the link itself.
        let ready = "!!document.getElementById('link')"
        var loaded = false
        for _ in 0..<150 where !loaded {
            loaded = (try? await webView.evaluateJavaScript(ready)) as? Bool == true
            if !loaded { try await Task.sleep(for: .milliseconds(100)) }
        }
        XCTAssertTrue(loaded, "The test page never loaded")
        guard loaded else { return }
        _ = try await webView.evaluateJavaScript("document.getElementById('link').click()")

        await fulfillment(of: [saved], timeout: 20)
        let file = try XCTUnwrap(exported)
        XCTAssertEqual(file.lastPathComponent, "MOS筛选结果.csv")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "a,b\n1,2\n")
        try? FileManager.default.removeItem(at: file)
        // Turning the navigation into a download fails the frame it replaced; that must not read as an outage.
        XCTAssertFalse(controller.showsFailureNotice)
    }
}
