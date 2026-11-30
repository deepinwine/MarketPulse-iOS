import XCTest
@testable import MarketPulse

@MainActor
final class AppModelTests: XCTestCase {
    private let server = URL(string: "https://pulse.example.com/")!
    private var model: AppModel!

    override func setUp() async throws {
        StubProtocol.reset()
        UserDefaults.standard.removeObject(forKey: ServerAddress.storedKey)
        model = AppModel(session: StubProtocol.session()) { _ in InMemoryCredentials() }
    }

    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: ServerAddress.storedKey)
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MarketPulse")
        try? FileManager.default.removeItem(at: root)
    }

    /// A server whose lists answer only once a sign-in has happened.
    private func routed(_ signedIn: Fixtures.Box<Bool>) {
        StubProtocol.route = { request in
            let path = request.url!.path
            if path == "/api/session" {
                if request.httpMethod == "POST" {
                    signedIn.value = true
                    return .json(200, #"{"authenticated":true}"#)
                }
                return .json(200, #"{"required":true,"authenticated":\#(signedIn.value)}"#)
            }
            guard signedIn.value else { return .json(401, #"{"detail":"请登录"}"#) }
            return Fixtures.lists()[String(path.dropFirst(5))] ?? .json(404, "{}")
        }
    }

    private var item: Item {
        get throws { try APIClient.decode(Item.self, from: Data(Fixtures.item.utf8)) }
    }

    func testWithoutAServerTheAppAsksForOne() async {
        await model.start()
        XCTAssertEqual(model.phase, .setup)
        XCTAssertFalse(model.starting)
    }

    func testConnectThenLogInLoadsEveryList() async {
        let signedIn = Fixtures.Box(false)
        routed(signedIn)
        await model.connect(to: server)
        XCTAssertEqual(model.phase, .login)
        XCTAssertFalse(model.starting)

        let failure = await model.logIn(username: "mos", password: "pw", remember: true)
        XCTAssertNil(failure)
        XCTAssertEqual(model.phase, .main)
        XCTAssertEqual(model.overview.map(\.name), ["上证指数"])
        XCTAssertEqual(model.watch.count, 1)
        XCTAssertEqual(model.lastScan?.matched, 6)
        XCTAssertEqual(model.strategies.first?.name, "先绿色，后主力吸筹")
        XCTAssertEqual(model.periods, ["1m", "5m", "1d", "1w", "1mo"])
        XCTAssertFalse(model.stale)
        XCTAssertEqual(model.rememberedUsername, "mos")
        XCTAssertEqual(ServerAddress.stored(), server)
        XCTAssertEqual(DiskCache(server: server).data("overview"), Data("[\(Fixtures.index)]".utf8))
    }

    func testRejectedLoginStaysOnTheLoginForm() async {
        StubProtocol.route = { _ in .json(401, #"{"detail":"用户名或密码错误"}"#) }
        await model.connect(to: server)
        XCTAssertEqual(model.phase, .login)
        let failure = await model.logIn(username: "mos", password: "wrong", remember: true)
        XCTAssertEqual(failure, "用户名或密码错误")
        XCTAssertEqual(model.phase, .login)
        XCTAssertFalse(model.remembersLogin)
    }

    func testRememberedLoginRenewsAnExpiredSession() async {
        let signedIn = Fixtures.Box(false)
        routed(signedIn)
        await model.connect(to: server)
        let failure = await model.logIn(username: "mos", password: "pw", remember: true)
        XCTAssertNil(failure)

        signedIn.value = false
        await model.refresh()
        XCTAssertEqual(model.phase, .main, "a remembered login renews the session without showing a form")
        XCTAssertEqual(model.overview.count, 1)

        model.forgetLogin()
        signedIn.value = false
        await model.refresh()
        XCTAssertEqual(model.phase, .login)
    }

    func testOfflineLaunchShowsWhatWasKept() async {
        let cache = DiskCache(server: server)
        cache.set(Data("[\(Fixtures.index)]".utf8), for: "overview")
        cache.set(Data("[\(Fixtures.task)]".utf8), for: "tasks")
        StubProtocol.route = { _ in .offline }
        await model.connect(to: server)
        XCTAssertEqual(model.phase, .main)
        XCTAssertTrue(model.stale)
        XCTAssertEqual(model.overview.first?.name, "上证指数")
        XCTAssertEqual(model.lastScan?.matched, 6)
    }

    func testBarsRequestTheConfiguredMovingAverages() async throws {
        StubProtocol.route = { request in
            request.url!.path.hasPrefix("/api/bars/") ? .json(200, Fixtures.detail) : .json(200, #"{"required":true,"authenticated":true}"#)
        }
        await model.connect(to: server)
        let payload = try await model.bars(for: QuoteRequest(item: item, period: "1w")).get()
        XCTAssertEqual(payload.detail.bars.count, 2)
        XCTAssertEqual(payload.detail.period, "1d")
        XCTAssertEqual(StubProtocol.request(to: "bars/SH:stock:600519")?.url?.query,
                       "period=1w&source=akshare&adjustment=qfq&ma=5&ma=10&ma=20&ma=60")
    }

    func testFavoritesSurviveALaunch() throws {
        let example = try item
        XCTAssertFalse(model.isFavorite(example))
        model.toggleFavorite(example)
        XCTAssertTrue(model.isFavorite(example))
        let relaunched = AppModel(session: StubProtocol.session()) { _ in InMemoryCredentials() }
        XCTAssertEqual(relaunched.favorites.map(\.id), [example.id])
        model.toggleFavorite(example)
        XCTAssertTrue(model.favorites.isEmpty)
    }
}
