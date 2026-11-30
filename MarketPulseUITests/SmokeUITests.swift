import XCTest

/// Drives the native screens against a real server. Pass the account through the environment:
/// TEST_RUNNER_MOS_TEST_URL, TEST_RUNNER_MOS_TEST_USERNAME and TEST_RUNNER_MOS_TEST_PASSWORD.
/// Each test keeps named screenshots as attachments, which are what a person reviews afterwards.
@MainActor
final class SmokeUITests: XCTestCase {
    private var environment: [String: String] { ProcessInfo.processInfo.environment }

    private func makeApp(server: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        if let server { app.launchArguments = ["-server", server] }
        app.launch()
        return app
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ label: String, in scope: XCUIElement) -> XCUIElement {
        scope.descendants(matching: .any)[label].firstMatch
    }

    /// Brings a launched app to its home screen, entering the server and signing in where either is asked for.
    private func reachHome(_ app: XCUIApplication, username: String, password: String) {
        let home = app.staticTexts["大盘指数"]
        let enter = app.buttons["continue"]
        let login = app.navigationBars["登录 MarketPulse"]
        let screen = indexOfFirstToAppear([home, enter, login], timeout: 60)
        XCTAssertNotNil(screen, "neither the server form, the login form nor the home screen appeared")
        guard let screen else { return }
        if screen == 1 {
            enter.tap()
            if indexOfFirstToAppear([home, login], timeout: 60) == 1 {
                signIn(app, username: username, password: password)
            }
        } else if screen == 2 {
            signIn(app, username: username, password: password)
        }
        XCTAssertTrue(home.waitForExistence(timeout: 30), "the home screen never appeared")
    }

    private func signIn(_ app: XCUIApplication, username: String, password: String) {
        let user = app.textFields["username"]
        user.tap()
        user.typeText(username)
        let secret = app.secureTextFields["password"]
        secret.tap()
        secret.typeText(password)
        app.buttons["submit"].tap()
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

    /// A tap that lands during a tab transition can be dropped, so the switch is confirmed before moving on.
    private func select(_ tab: String, in app: XCUIApplication) {
        let button = app.tabBars.buttons[tab]
        for _ in 0..<3 {
            button.tap()
            let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: button)
            if XCTWaiter().wait(for: [chosen], timeout: 5) == .completed { return }
        }
        XCTFail("the \(tab) tab never became selected")
    }

    private func account() throws -> (server: String, username: String, password: String) {
        let server = try XCTUnwrap(environment["MOS_TEST_URL"], "Set the TEST_RUNNER_MOS_TEST_* variables to run against a server")
        return (server, try XCTUnwrap(environment["MOS_TEST_USERNAME"]), try XCTUnwrap(environment["MOS_TEST_PASSWORD"]))
    }

    func testConnectsLogsInAndKeepsTheSession() throws {
        let (_, username, password) = try account()
        let app = makeApp()
        reachHome(app, username: username, password: password)
        snap("01-home")

        select("自选", in: app)
        snap("02-watchlist")
        select("信号", in: app)
        snap("03-signals")
        select("设置", in: app)
        XCTAssertTrue(element("打开网页版", in: app).waitForExistence(timeout: 10))
        snap("04-settings")

        app.terminate()
        let again = makeApp()
        XCTAssertTrue(again.staticTexts["大盘指数"].waitForExistence(timeout: 30), "the session did not survive a relaunch")
        XCTAssertFalse(again.navigationBars["登录 MarketPulse"].exists)
    }

    func testQuoteChartRendersAndSwitchesPeriod() throws {
        let (server, username, password) = try account()
        let app = makeApp(server: server)
        reachHome(app, username: username, password: password)

        app.staticTexts["上证指数"].firstMatch.tap()
        XCTAssertTrue(app.buttons["favorite"].waitForExistence(timeout: 30), "the quote page never appeared")
        let chart = app.webViews.firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 20), "the chart never mounted")
        // The readout names the bar it shows once the bars have arrived; its state depends on the day's data.
        let readout = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "最新 K 线")).firstMatch
        XCTAssertTrue(readout.waitForExistence(timeout: 30), "the bars never arrived")
        snap("05-quote-daily")

        app.buttons["period-1w"].tap()
        XCTAssertTrue(element("周线", in: app).waitForExistence(timeout: 5))
        sleep(3)
        snap("06-quote-weekly")

        // Touching a bar selects it and offers the way back to the latest one.
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        XCTAssertTrue(app.buttons["回到最新"].waitForExistence(timeout: 10), "touching the chart did not select a bar")
        snap("07-quote-selected")
        app.buttons["回到最新"].tap()
        XCTAssertTrue(app.buttons["回到最新"].waitForNonExistence(timeout: 10))

        // Star only what is not starred yet, so a rerun toggles nothing off.
        if app.buttons["favorite"].label == "加自选" {
            app.buttons["favorite"].tap()
        }
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["大盘指数"].waitForExistence(timeout: 10))
        select("自选", in: app)
        app.segmentedControls.buttons["自选"].tap()
        XCTAssertTrue(app.staticTexts["上证指数"].waitForExistence(timeout: 10), "the starred index is missing from the local picks")
        snap("08-picks")
    }

    func testWebFallbackOpensSignedIn() throws {
        let (server, username, password) = try account()
        let app = makeApp(server: server)
        reachHome(app, username: username, password: password)

        select("设置", in: app)
        app.buttons["open-web"].tap()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 20))
        // The native login is copied across, so the web app lands on its home rather than a login form.
        XCTAssertTrue(element("市场总览", in: web).waitForExistence(timeout: 30), "the web app did not open signed in")
        XCTAssertFalse(element("登录 MarketPulse", in: web).exists)
        snap("09-web-fallback")
        app.buttons["完成"].tap()
        XCTAssertFalse(web.exists)
    }
}

private extension XCUIElement {
    func waitForNonExistence(timeout: TimeInterval) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: self)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }
}
