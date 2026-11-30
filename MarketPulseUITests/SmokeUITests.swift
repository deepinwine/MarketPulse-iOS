import XCTest

/// Drives the real shell against a real server. Pass the server through the environment:
/// TEST_RUNNER_MOS_TEST_URL, TEST_RUNNER_MOS_TEST_USERNAME and TEST_RUNNER_MOS_TEST_PASSWORD.
@MainActor
final class SmokeUITests: XCTestCase {
    private var environment: [String: String] { ProcessInfo.processInfo.environment }

    /// Finds a labelled element of any kind, the way a user reads the page.
    private func element(_ label: String, in scope: XCUIElement) -> XCUIElement {
        scope.descendants(matching: .any)[label].firstMatch
    }

    private func launch(server: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        if let server { app.launchArguments = ["-server", server] }
        app.launch()
        return app
    }

    /// Returns the index of the first element to appear, or nil when none does.
    private func indexOfFirstToAppear(_ elements: [XCUIElement], timeout: TimeInterval) -> Int? {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            if let index = elements.firstIndex(where: { $0.exists }) { return index }
            if Date() > deadline { return nil }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    private func logIn(to page: XCUIElement, username: String, password: String) {
        page.textFields.firstMatch.tap()
        page.textFields.firstMatch.typeText(username)
        page.secureTextFields.firstMatch.tap()
        page.secureTextFields.firstMatch.typeText(password)
        page.buttons["登录"].firstMatch.tap()
    }

    private func signOut(_ app: XCUIApplication, page: XCUIElement) {
        app.buttons["设置"].firstMatch.tap()
        let signOut = page.buttons["退出登录"].firstMatch
        for _ in 0..<8 where !signOut.isHittable { app.swipeUp() }
        if signOut.isHittable { signOut.tap() }
    }

    func testConnectsLogsInAndKeepsTheSession() throws {
        let server = try XCTUnwrap(environment["MOS_TEST_URL"], "Set the TEST_RUNNER_MOS_TEST_* variables to run against a server")
        let username = try XCTUnwrap(environment["MOS_TEST_USERNAME"])
        let password = try XCTUnwrap(environment["MOS_TEST_PASSWORD"])

        var app = launch(server: server)
        let page = app.webViews.firstMatch
        let login = element("登录 MarketPulse", in: page)
        let signedIn = app.buttons["筛选"].firstMatch
        let first = indexOfFirstToAppear([login, signedIn], timeout: 30)
        XCTAssertNotNil(first, "Neither the login form nor the signed-in app appeared")
        guard let first else { return }
        // A rerun inherits the session the previous run left behind.
        if first == 1 { signOut(app, page: page) }
        XCTAssertTrue(login.waitForExistence(timeout: 15))

        logIn(to: page, username: username, password: password)
        XCTAssertTrue(signedIn.waitForExistence(timeout: 30))
        XCTAssertFalse(login.exists)

        app.terminate()
        app = launch(server: server)
        XCTAssertTrue(app.buttons["筛选"].firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(element("登录 MarketPulse", in: app.webViews.firstMatch).exists)
    }

    func testFirstLaunchOffersOnlyValidOrigins() {
        let app = launch()
        let alert = app.alerts["连接 MarketPulse"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.buttons["连接"].isEnabled)

        let field = alert.textFields.firstMatch
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        let typed = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: typed.count) + "http://stock.example.com")
        XCTAssertFalse(alert.buttons["连接"].isEnabled)
        XCTAssertTrue(alert.staticTexts["请输入有效的 HTTPS 地址，例如 https://stock.example.com"].exists)

        alert.buttons["取消"].tap()
        XCTAssertTrue(app.staticTexts["尚未连接服务器"].waitForExistence(timeout: 5))
        app.buttons["连接服务器"].firstMatch.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
    }
}
