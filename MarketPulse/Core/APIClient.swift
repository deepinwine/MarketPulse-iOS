import Foundation

enum APIError: Error, LocalizedError, Equatable, Sendable {
    case unreachable(String)
    /// The server's own sentence when it gave one, as it does for a rejected login.
    case unauthorized(String?)
    case rateLimited
    case rejected(String)
    case malformed

    var errorDescription: String? {
        switch self {
        case .unreachable(let detail): detail
        case .unauthorized(let message): message ?? "登录已失效，请重新登录"
        case .rateLimited: "请求过于频繁，请稍后重试"
        case .rejected(let message): message
        case .malformed: "服务器返回了无法识别的数据"
        }
    }
}

/// A decoded value together with whether it came from the server just now or from the kept copy.
struct Loaded<T> {
    var value: T
    var stale: Bool
}

/// Talks to one MarketPulse server. The session cookie travels in the shared cookie store, which iOS persists,
/// so a login outlives the process.
struct APIClient: Sendable {
    let server: URL
    private let session: URLSession

    init(server: URL, session: URLSession = APIClient.defaultSession) {
        self.server = server
        self.session = session
    }

    static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 25
        return URLSession(configuration: configuration)
    }()

    static let decoder = JSONDecoder()

    /// `path` is relative to the server's `/api/`.
    func url(_ path: String, _ query: [URLQueryItem] = []) -> URL {
        let base = server.absoluteString.hasSuffix("/") ? server.absoluteString : server.absoluteString + "/"
        var components = URLComponents(string: base + "api/" + path)!
        if !query.isEmpty { components.queryItems = query }
        return components.url!
    }

    func data(_ path: String, query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil) async throws -> Data {
        var request = URLRequest(url: url(path, query))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let payload: Data
        let response: URLResponse
        do {
            (payload, response) = try await session.data(for: request)
        } catch {
            throw APIError.unreachable(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.malformed }
        switch http.statusCode {
        case 200..<300:
            return payload
        case 401:
            throw APIError.unauthorized(Self.message(in: payload))
        case 429:
            throw APIError.rateLimited
        default:
            throw APIError.rejected(Self.message(in: payload) ?? "请求失败（\(http.statusCode)）")
        }
    }

    func get<T: Decodable & Sendable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try Self.decode(T.self, from: try await data(path, query: query))
    }

    func post<T: Decodable & Sendable>(_ path: String, json: some Encodable & Sendable = Empty()) async throws -> T {
        try Self.decode(T.self, from: try await data(path, method: "POST", body: JSONEncoder().encode(json)))
    }

    func delete(_ path: String) async throws {
        _ = try await data(path, method: "DELETE")
    }

    // The forms below never throw: parallel loaders report their own outcome and the model applies the successes.

    func fetchData(_ path: String, query: [URLQueryItem] = []) async -> Result<Data, APIError> {
        do {
            return .success(try await data(path, query: query))
        } catch let error as APIError {
            return .failure(error)
        } catch {
            return .failure(.malformed)
        }
    }

    /// Fetches a list, keeps the raw JSON, and answers from that copy when the server cannot be reached.
    func load<T: Decodable & Sendable>(_ path: String, query: [URLQueryItem] = [], cache: DiskCache? = nil, key: String) async -> Result<Loaded<T>, APIError> {
        switch await fetchData(path, query: query) {
        case .success(let raw):
            guard let value = try? Self.decode(T.self, from: raw) else { return .failure(.malformed) }
            cache?.set(raw, for: key)
            return .success(Loaded(value: value, stale: false))
        case .failure(.unreachable(let detail)):
            if let kept = cache?.data(key), let value = try? Self.decode(T.self, from: kept) {
                return .success(Loaded(value: value, stale: true))
            }
            return .failure(.unreachable(detail))
        case .failure(let error):
            return .failure(error)
        }
    }

    /// Sends a request that creates or changes something. `body` is already-encoded JSON.
    func send<T: Decodable & Sendable>(_ path: String, query: [URLQueryItem] = [], method: String = "POST", body: Data? = nil) async -> Result<T, APIError> {
        do {
            return .success(try Self.decode(T.self, from: try await data(path, query: query, method: method, body: body)))
        } catch let error as APIError {
            return .failure(error)
        } catch {
            return .failure(.malformed)
        }
    }

    /// A body the server sent but this app cannot read is reported as such, not as a decoding crash.
    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.malformed
        }
    }

    static func json(_ value: some Encodable) -> Data? {
        try? JSONEncoder().encode(value)
    }

    private struct Empty: Encodable {}

    /// FastAPI reports a rejected request as either a sentence or a list of field problems.
    private static func message(in payload: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let detail = object["detail"] else { return nil }
        if let text = detail as? String { return text }
        if let problems = detail as? [[String: Any]] {
            let text = problems.compactMap { $0["msg"] as? String }.joined(separator: "；")
            return text.isEmpty ? nil : text
        }
        return nil
    }
}
