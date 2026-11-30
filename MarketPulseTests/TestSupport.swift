import Foundation
import XCTest

/// Stands in for the server: every request is answered by whatever the test routed, so no test touches the network.
final class StubProtocol: URLProtocol {
    /// URLProtocol instances are created by the session, so the routing lives on the type.
    nonisolated(unsafe) static var route: (@Sendable (URLRequest) -> Reply) = { _ in .json(200, "{}") }
    nonisolated(unsafe) static var requests: [URLRequest] = []

    enum Reply {
        case json(Int, String)
        case failure(Int, String)
        case offline
    }

    static func reset() {
        requests = []
        route = { _ in .json(200, "{}") }
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: configuration)
    }

    /// The last request sent to a path.
    static func request(to path: String) -> URLRequest? {
        requests.last { $0.url?.path == "/api/\(path)" }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        switch Self.route(request) {
        case .json(let status, let text):
            respond(status, text, contentType: "application/json")
        case .failure(let status, let text):
            respond(status, text, contentType: "text/plain")
        case .offline:
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
        }
    }

    private func respond(_ status: Int, _ text: String, contentType: String) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/2",
                                       headerFields: ["Content-Type": contentType])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

extension URLRequest {
    /// URLSession hands URLProtocol a stream rather than `httpBody`.
    var bodyData: Data? {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: bufferSize)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

enum Fixtures {
    /// A mutable value a @Sendable routing closure can keep state in.
    final class Box<T>: @unchecked Sendable {
        var value: T
        init(_ value: T) { self.value = value }
    }
    static let item = """
    {"id":"SH:stock:600519","market":"SH","kind":"stock","code":"600519","name":"示例股份","category":"","industry":"示例",
     "concepts":[],"listed":"2001-08-27","status":"上市","source":"akshare","updated":"2026-11-27T07:00:00+00:00",
     "vendor_symbol":"1.600519","latest_quote":1500.5,"change_percent":1.25}
    """

    static let index = """
    {"id":"SH:index:000001","name":"上证指数","item":\(item),"time":1795762800,"close":3606.49,"change":3.73}
    """

    /// Two bars with a handful of the indicator columns the server really sends, nulls included.
    static let detail = """
    {"item":\(item),"period":"1d","bars":[
      {"time":"2026-11-26T07:00:00+00:00","available":"2026-11-26T07:00:00+00:00","open":1490.0,"high":1502.0,"low":1488.5,"close":1498.0,
       "vol":12345.0,"amount":18480000000.0,"confirmed":true,"complete":true,"ma5":null,"ma10":1501.25,"red_value":12.5,
       "wash_value":null,"d":-0.42,"td9_display":0,"td13_display":0,"macd_diff":1.5,"macd_dea":1.25,"macd_hist_value":0.5,
       "macd_bottom":false,"rsi6":55.5},
      {"time":"2026-11-27T07:00:00+00:00","available":"2026-11-27T07:00:00+00:00","open":1498.0,"high":1510.0,"low":1495.0,"close":1500.5,
       "vol":23456.0,"amount":35200000000.0,"confirmed":false,"complete":true,"provisional":true,"ma5":1500.1,"ma10":1503.5,
       "red_value":null,"wash_value":3.0,"d":0.18,"td9_display":3,"td13_display":0,"macd_diff":1.6,"macd_dea":1.3,
       "macd_hist_value":0.6,"macd_bottom":true,"rsi6":58.0}
    ],"quote":{"open":1498.0,"high":1510.0,"low":1495.0,"close":1500.5,"vol":23456.0,"amount":35200000000.0,"confirmed":1,
    "time":"2026-11-27T07:00:00+00:00","change":0.17},"source":"akshare","adjustment":"qfq","fetched":1795762800.5,
    "complete":2,"status":"available"}
    """

    static let task = """
    {"id":"abc123","status":"complete","total":10000,"done":10000,"created":1795762800,"kind":"scan","matched":6,
     "insufficient":1,"not_matched":9990,"failed":3,"strategy":"示例策略","source":"akshare"}
    """

    static let watch = """
    {"id":"示例策略|SH:stock:600519|1w|1795700000","state":"active","started":1795700000,"updated":1795762800,
     "item":\(item),"period":"1w","strategy":"示例策略","adjustment":"qfq","status":"matched","price":1500.5,"change":0.17,
     "first_green":true,"first_red":null,"green_date":"2026-11-20","confirmed":true,"trigger":"2026-11-20T07:00:00+00:00"}
    """

    static let meta = #"{"periods":["1m","5m","1d","1w","1mo"],"indicators":[],"fields":[],"templates":[],"schedule_interval":0}"#

    static let strategy = """
    {"id":"template_demo","name":"先绿色，后主力吸筹","description":"","ids":[],"kinds":["stock"],"periods":[],"adjustment":"qfq",
     "source":"akshare","rule":{"op":"sequence","children":[{"op":"leaf","condition":{"signal":"first_green","period":"1w"}}]},
     "scheduled":false,"favorite":true,"modified":1795762800}
    """

    /// Every list the model loads at once, for paths relative to /api/.
    static func lists() -> [String: StubProtocol.Reply] {
        ["market/overview": .json(200, "[\(index)]"),
         "watchlist": .json(200, "[\(watch)]"),
         "notifications": .json(200, "[]"),
         "tasks": .json(200, "[\(task)]"),
         "strategies": .json(200, "[\(strategy)]"),
         "meta": .json(200, meta)]
    }
}
