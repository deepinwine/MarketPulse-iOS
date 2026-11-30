import Foundation
import Observation
import SwiftUI

enum Appearance: String, CaseIterable, Identifiable, Sendable {
    case system, dark, light

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "跟随系统"
        case .dark: "深色"
        case .light: "浅色"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .dark: .dark
        case .light: .light
        }
    }
}

/// One chart's worth of data: the decoded readouts plus the server's own JSON, which the web chart consumes.
struct ChartPayload: Sendable {
    let detail: Detail
    let raw: Data
}

/// Owns the session and every list the screens show.
@MainActor @Observable
final class AppModel {
    enum Phase: Equatable { case setup, login, main }

    private(set) var phase: Phase = .main
    /// True until launch has decided which screen to show.
    private(set) var starting = true
    private(set) var server: URL?
    private(set) var api: APIClient?
    @ObservationIgnored private(set) var cache: DiskCache?
    @ObservationIgnored private var credentials: any CredentialKeeping = InMemoryCredentials()
    @ObservationIgnored private let makeCredentials: @Sendable (URL) -> any CredentialKeeping
    @ObservationIgnored private let session: URLSession

    /// True when the newest refresh could not reach the server and the lists are kept copies.
    private(set) var stale = false
    private(set) var refreshing = false
    private(set) var lastUpdated: Date?
    var notice: String?

    var overview: [MarketIndex] = []
    var watch: [Watch] = []
    var notifications: [Signal] = []
    var tasks: [ScanTask] = []
    var strategies: [StrategySummary] = []
    var periods: [String] = Format.standardPeriods
    /// The background task being followed, such as a market-wide update.
    var running: ScanTask?
    var chart = ChartPreferences.load() {
        didSet { chart.save() }
    }
    var favorites: [Favorite] = [] {
        didSet { Self.store(favorites) }
    }
    var appearance = Appearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .system {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
    }

    var lastScan: ScanTask? { tasks.first { $0.kind == "scan" && !$0.isActive } }
    var scans: [ScanTask] { tasks.filter { $0.kind == "scan" } }
    var activeTask: ScanTask? { running ?? tasks.first { $0.isActive } }

    /// Tests pass a session whose protocol stubs the server.
    init(session: URLSession = APIClient.defaultSession,
         makeCredentials: @escaping @Sendable (URL) -> any CredentialKeeping = { KeychainCredentials(server: $0) }) {
        self.session = session
        self.makeCredentials = makeCredentials
        favorites = Self.loadFavorites()
    }

    // MARK: Launch and session

    func start() async {
        guard let saved = ServerAddress.stored() else {
            phase = .setup
            starting = false
            return
        }
        await connect(to: saved)
    }

    /// Points the app at a server: shows what was kept for it at once, then checks the session.
    func connect(to server: URL) async {
        UserDefaults.standard.set(server.absoluteString, forKey: ServerAddress.storedKey)
        self.server = server
        api = APIClient(server: server, session: session)
        cache = DiskCache(server: server)
        credentials = makeCredentials(server)
        restore()
        phase = .main
        starting = true
        await resume()
        starting = false
    }

    private func resume() async {
        guard let api else { return }
        switch await api.fetchData("session") {
        case .success(let raw):
            guard let state = try? APIClient.decode(SessionState.self, from: raw) else {
                report(.malformed)
                phase = .login
                return
            }
            if state.authenticated {
                await refresh()
            } else if let remembered = credentials.load(), (try? await signIn(remembered)) != nil {
                await refresh()
            } else {
                phase = .login
            }
        case .failure(.unreachable):
            // Whatever was kept stays on screen; the banner offers a retry.
            stale = true
            if overview.isEmpty && tasks.isEmpty { notice = "暂时无法连接服务器" }
        case .failure(let error):
            // Nothing native works without a session, so let the user sign in again.
            report(error)
            phase = .login
        }
    }

    private func signIn(_ credentials: Credentials) async throws {
        guard let api else { throw APIError.malformed }
        let _: Ack = try await api.post("session", json: credentials)
    }

    /// Returns a sentence to show when the server refused the pair, nil on success.
    func logIn(username: String, password: String, remember: Bool) async -> String? {
        let entered = Credentials(username: username, password: password)
        do {
            try await signIn(entered)
        } catch {
            return (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
        if remember { try? credentials.save(entered) } else { credentials.clear() }
        stale = false
        phase = .main
        await refresh()
        return nil
    }

    func logOut() async {
        try? await api?.delete("session")
        credentials.clear()
        running = nil
        phase = .login
    }

    func forgetServer() async {
        await logOut()
        UserDefaults.standard.removeObject(forKey: ServerAddress.storedKey)
        server = nil
        api = nil
        cache = nil
        overview = []
        watch = []
        notifications = []
        tasks = []
        strategies = []
        lastUpdated = nil
        stale = false
        phase = .setup
    }

    private func restore() {
        guard let cache else { return }
        overview = Self.kept([MarketIndex].self, "overview", cache) ?? []
        watch = Self.kept([Watch].self, "watchlist", cache) ?? []
        notifications = Self.kept([Signal].self, "notifications", cache) ?? []
        tasks = Self.kept([ScanTask].self, "tasks", cache) ?? []
        strategies = Self.kept([StrategySummary].self, "strategies", cache) ?? []
        periods = Self.kept(Meta.self, "meta", cache)?.periods ?? Format.standardPeriods
        lastUpdated = cache.savedAt
    }

    private static func kept<T: Decodable>(_ type: T.Type, _ key: String, _ cache: DiskCache) -> T? {
        cache.data(key).flatMap { try? APIClient.decode(T.self, from: $0) }
    }

    private enum Outcome { case fresh, kept, offline, expired, failed(APIError) }

    private static func outcome<T>(_ result: Result<Loaded<T>, APIError>) -> Outcome {
        switch result {
        case .success(let loaded): return loaded.stale ? .kept : .fresh
        case .failure(.unauthorized): return .expired
        case .failure(.unreachable): return .offline
        case .failure(let error): return .failed(error)
        }
    }

    private static func value<T>(_ result: Result<Loaded<T>, APIError>) -> T? {
        try? result.get().value
    }

    // MARK: Lists

    func refresh(retrying: Bool = true) async {
        guard let api, let cache, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }

        async let home: Result<Loaded<[MarketIndex]>, APIError> = api.load("market/overview", cache: cache, key: "overview")
        async let pool: Result<Loaded<[Watch]>, APIError> = api.load("watchlist", cache: cache, key: "watchlist")
        async let news: Result<Loaded<[Signal]>, APIError> = api.load("notifications", cache: cache, key: "notifications")
        async let jobs: Result<Loaded<[ScanTask]>, APIError> = api.load("tasks", cache: cache, key: "tasks")
        async let library: Result<Loaded<[StrategySummary]>, APIError> = api.load("strategies", cache: cache, key: "strategies")
        async let catalogue: Result<Loaded<Meta>, APIError> = api.load("meta", cache: cache, key: "meta")
        let fetched = await (home, pool, news, jobs, library, catalogue)

        // Each list is replaced only when its own request succeeded; the others stay as they were.
        overview = Self.value(fetched.0) ?? overview
        watch = Self.value(fetched.1) ?? watch
        notifications = Self.value(fetched.2) ?? notifications
        tasks = Self.value(fetched.3) ?? tasks
        strategies = Self.value(fetched.4) ?? strategies
        periods = Self.value(fetched.5)?.periods ?? periods
        var offline = false
        var fresh = false
        var expired = false
        for outcome in [Self.outcome(fetched.0), Self.outcome(fetched.1), Self.outcome(fetched.2),
                        Self.outcome(fetched.3), Self.outcome(fetched.4), Self.outcome(fetched.5)] {
            switch outcome {
            case .fresh:
                fresh = true
            case .kept, .offline:
                offline = true
            case .expired:
                expired = true
            case .failed(let error):
                report(error)
            }
        }

        if expired {
            // One silent re-login with the remembered account; after that the login screen takes over.
            if retrying, let remembered = credentials.load(), (try? await signIn(remembered)) != nil {
                await refresh(retrying: false)
            } else {
                phase = .login
            }
            return
        }
        stale = offline
        if fresh {
            lastUpdated = Date()
            cache.touch()
        }
    }

    func bars(for request: QuoteRequest) async -> Result<ChartPayload, APIError> {
        guard let api else { return .failure(.malformed) }
        var query = [URLQueryItem(name: "period", value: request.period),
                     URLQueryItem(name: "source", value: request.source),
                     URLQueryItem(name: "adjustment", value: request.adjustment)]
        query += chart.movingAverages.map { URLQueryItem(name: "ma", value: String($0.period)) }
        return await authorized {
            switch await api.fetchData("bars/" + request.item.id, query: query) {
            case .success(let raw):
                guard let detail = try? APIClient.decode(Detail.self, from: raw) else { return .failure(.malformed) }
                return .success(ChartPayload(detail: detail, raw: raw))
            case .failure(let error):
                return .failure(error)
            }
        }
    }

    func search(_ text: String) async -> Result<CatalogPage, APIError> {
        guard let api, let cache else { return .failure(.malformed) }
        let query = [URLQueryItem(name: "q", value: text), URLQueryItem(name: "limit", value: "50")]
        return await authorized { () -> Result<CatalogPage, APIError> in
            let loaded: Result<Loaded<CatalogPage>, APIError> = await api.load("instruments", query: query, cache: cache, key: "search")
            return loaded.map { $0.value }
        }
    }

    func results(of task: ScanTask, status: String = "") async -> Result<SignalPage, APIError> {
        guard let api else { return .failure(.malformed) }
        let query = [URLQueryItem(name: "status", value: status), URLQueryItem(name: "limit", value: "300")]
        return await authorized {
            switch await api.fetchData("tasks/\(task.id)/results", query: query) {
            case .success(let raw):
                guard let page = try? APIClient.decode(SignalPage.self, from: raw) else { return .failure(.malformed) }
                return .success(page)
            case .failure(let error):
                return .failure(error)
            }
        }
    }

    func cancelWatch(_ watch: Watch) async -> Bool {
        guard let api else { return false }
        let outcome: Result<Ack, APIError> = await api.send("watchlist/cancel", query: [URLQueryItem(name: "identifier", value: watch.id)])
        guard case .success = outcome else { return false }
        self.watch.removeAll { $0.id == watch.id }
        return true
    }

    var remembersLogin: Bool { credentials.load() != nil }

    var rememberedUsername: String? { credentials.load()?.username }

    /// Drops the remembered login; the current session stays valid until it expires.
    func forgetLogin() {
        credentials.clear()
    }

    /// Runs a request; a 401 gets one silent re-login with the remembered account before the login screen shows.
    private func authorized<T: Sendable>(_ attempt: () async -> Result<T, APIError>) async -> Result<T, APIError> {
        let first = await attempt()
        if case .failure(.unauthorized) = first {
            if let remembered = credentials.load(), (try? await signIn(remembered)) != nil { return await attempt() }
            phase = .login
        }
        return first
    }

    func report(_ error: APIError?) {
        guard let error else { return }
        notice = error.errorDescription
    }

    // MARK: Background tasks

    /// Starts a server-side job and follows its progress until it finishes.
    func start(_ path: String) async {
        guard let api else { return }
        await begin(api.send(path))
    }

    func start<Body: Encodable & Sendable>(_ path: String, json: Body) async {
        guard let api else { return }
        await begin(api.send(path, body: APIClient.json(json)))
    }

    private func begin(_ created: Result<TaskRef, APIError>) async {
        guard let api else { return }
        switch created {
        case .success(let ref):
            if let task: ScanTask = try? await api.get("tasks/\(ref.id)") {
                running = task
                follow(task.id)
            }
        case .failure(let error):
            report(error)
        }
    }

    private func follow(_ id: String) {
        Task {
            while true {
                try? await Task.sleep(for: .milliseconds(650))
                guard let api, let task: ScanTask = try? await api.get("tasks/\(id)") else { return }
                running = task
                if !task.isActive {
                    running = nil
                    await refresh()
                    return
                }
            }
        }
    }

    // MARK: Favorites

    func isFavorite(_ item: Item) -> Bool {
        favorites.contains { $0.id == item.id }
    }

    func toggleFavorite(_ item: Item) {
        if let index = favorites.firstIndex(where: { $0.id == item.id }) {
            favorites.remove(at: index)
        } else {
            favorites.append(Favorite(item: item, source: "akshare", adjustment: item.kind == "index" ? "raw" : "qfq"))
        }
    }

    private static var favoritesFile: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return root.appendingPathComponent("MarketPulse/favorites.json")
    }

    private static func loadFavorites() -> [Favorite] {
        (try? Data(contentsOf: favoritesFile)).flatMap { try? JSONDecoder().decode([Favorite].self, from: $0) } ?? []
    }

    private static func store(_ favorites: [Favorite]) {
        guard let data = try? JSONEncoder().encode(favorites) else { return }
        try? FileManager.default.createDirectory(at: favoritesFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: favoritesFile, options: .atomic)
    }
}
