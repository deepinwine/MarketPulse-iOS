import XCTest
@testable import MarketPulse

final class APIClientTests: XCTestCase {
    private let server = URL(string: "https://stock.example.com")!
    private lazy var client = APIClient(server: server, session: StubProtocol.session())

    override func setUp() {
        super.setUp()
        StubProtocol.reset()
    }

    func testURLJoinsTheServerAndEncodesTheQuery() {
        let url = client.url("bars/SH:index:000001", [URLQueryItem(name: "ma", value: "5"), URLQueryItem(name: "q", value: "平安 银行&更多")])
        XCTAssertEqual(url.host, "stock.example.com")
        XCTAssertEqual(url.path, "/api/bars/SH:index:000001")
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                       [URLQueryItem(name: "ma", value: "5"), URLQueryItem(name: "q", value: "平安 银行&更多")])
        let slashed = APIClient(server: URL(string: "https://stock.example.com/")!)
        XCTAssertEqual(slashed.url("session").absoluteString, "https://stock.example.com/api/session")
    }

    func testGetDecodesTheServersSnakeCase() async throws {
        StubProtocol.route = { _ in .json(200, #"{"required":true,"authenticated":false}"#) }
        let state: SessionState = try await client.get("session")
        XCTAssertTrue(state.required)
        XCTAssertFalse(state.authenticated)
    }

    func testEveryFailureHasItsOwnError() async {
        let cases: [(Int, String, APIError)] = [
            (401, #"{"detail":"请登录"}"#, .unauthorized("请登录")),
            (429, #"{"detail":"请求过于频繁，请稍后重试"}"#, .rateLimited),
            (400, #"{"detail":"品种不存在"}"#, .rejected("品种不存在")),
            (422, #"{"detail":[{"msg":"第一条"},{"msg":"第二条"}]}"#, .rejected("第一条；第二条")),
            (500, "boom", .rejected("请求失败（500）")),
            (200, "not json", .malformed),
        ]
        for (status, body, expected) in cases {
            StubProtocol.route = { _ in .json(status, body) }
            do {
                let _: SessionState = try await client.get("session")
                XCTFail("status \(status) should not decode")
            } catch let error as APIError {
                XCTAssertEqual(error, expected, "status \(status)")
            } catch {
                XCTFail("unexpected error \(error) for status \(status)")
            }
        }
    }

    func testTransportFailuresReadAsUnreachable() async {
        StubProtocol.route = { _ in .offline }
        let outcome = await client.fetchData("session")
        guard case .failure(.unreachable) = outcome else { return XCTFail("expected an unreachable server, got \(outcome)") }
    }

    func testPostSendsJSON() async throws {
        StubProtocol.route = { _ in .json(200, #"{"authenticated":true}"#) }
        let ack: Ack = try await client.post("session", json: Credentials(username: "mos", password: "pw"))
        XCTAssertEqual(ack.authenticated, true)
        let request = try XCTUnwrap(StubProtocol.request(to: "session"))
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let sent = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(request.bodyData)) as? [String: String])
        XCTAssertEqual(sent, ["username": "mos", "password": "pw"])
    }

    func testSendCarriesTheQuery() async throws {
        StubProtocol.route = { _ in .json(200, #"{"id":"job"}"#) }
        let created: Result<TaskRef, APIError> = await client.send("watchlist/cancel", query: [URLQueryItem(name: "identifier", value: "a|b")])
        XCTAssertEqual(try created.get().id, "job")
        XCTAssertEqual(StubProtocol.request(to: "watchlist/cancel")?.url?.query, "identifier=a%7Cb")
    }

    func testLoadKeepsTheRawJSONAndFallsBackToItWhenOffline() async throws {
        let cache = DiskCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
        defer { try? FileManager.default.removeItem(at: cache.directory) }

        StubProtocol.route = { _ in .json(200, "[\(Fixtures.index)]") }
        let fresh: Result<Loaded<[MarketIndex]>, APIError> = await client.load("market/overview", cache: cache, key: "overview")
        XCTAssertEqual(try fresh.get().value.first?.name, "上证指数")
        XCTAssertFalse(try fresh.get().stale)
        XCTAssertEqual(cache.data("overview"), Data("[\(Fixtures.index)]".utf8))

        StubProtocol.route = { _ in .offline }
        let kept: Result<Loaded<[MarketIndex]>, APIError> = await client.load("market/overview", cache: cache, key: "overview")
        XCTAssertTrue(try kept.get().stale)
        XCTAssertEqual(try kept.get().value.first?.close, 3606.49)

        // A kept copy never papers over a rejected session or a broken list.
        StubProtocol.route = { _ in .json(401, #"{"detail":"请登录"}"#) }
        let expired: Result<Loaded<[MarketIndex]>, APIError> = await client.load("market/overview", cache: cache, key: "overview")
        XCTAssertEqual(expired.error, APIError.unauthorized("请登录"))
        StubProtocol.route = { _ in .json(200, #"[{"unexpected":true}]"#) }
        let broken: Result<Loaded<[MarketIndex]>, APIError> = await client.load("market/overview", cache: cache, key: "overview")
        XCTAssertEqual(broken.error, APIError.malformed)
    }
}

private extension Result {
    var error: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
