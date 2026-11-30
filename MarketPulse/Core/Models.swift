import Foundation

/// The JSON the server sends uses snake_case; `APIClient` and `SnapshotCache` decode with camelCase keys.
struct Item: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let market: String
    let kind: String
    let code: String
    let name: String
    var category: String?
    var latestQuote: Double?
    var changePercent: Double?

    var kindName: String { Status.kind[kind] ?? kind }

    enum CodingKeys: String, CodingKey {
        case id, market, kind, code, name, category
        case latestQuote = "latest_quote"
        case changePercent = "change_percent"
    }
}

struct SessionState: Decodable, Sendable {
    let required: Bool
    let authenticated: Bool
}

struct Ack: Decodable, Sendable {
    let authenticated: Bool?
}

struct MarketIndex: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let item: Item?
    let time: Double?
    let close: Double?
    let change: Double?
}

struct Quote: Decodable, Hashable, Sendable {
    var open, high, low, close: Double?
    var change: Double?
    var time: String?
}

/// One K-line. The server computes over a hundred indicator columns per bar; the chart receives them untouched
/// and `values` keeps every numeric one under the server's own name for the readouts.
struct Bar: Decodable, Sendable {
    let time: String
    var available: String?
    var provisional: Bool?
    var open, high, low, close, vol, amount: Double?
    var confirmed, complete: Bool?
    var values: [String: Double]

    private enum CoreKey: String, CodingKey {
        case time, available, provisional, open, high, low, close, vol, amount, confirmed, complete
    }

    private struct AnyKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: Decoder) throws {
        let core = try decoder.container(keyedBy: CoreKey.self)
        time = try core.decode(String.self, forKey: .time)
        available = try? core.decodeIfPresent(String.self, forKey: .available)
        provisional = (try? core.decodeIfPresent(Bool.self, forKey: .provisional)) ?? nil
        open = (try? core.decodeIfPresent(Double.self, forKey: .open)) ?? nil
        high = (try? core.decodeIfPresent(Double.self, forKey: .high)) ?? nil
        low = (try? core.decodeIfPresent(Double.self, forKey: .low)) ?? nil
        close = (try? core.decodeIfPresent(Double.self, forKey: .close)) ?? nil
        vol = (try? core.decodeIfPresent(Double.self, forKey: .vol)) ?? nil
        amount = (try? core.decodeIfPresent(Double.self, forKey: .amount)) ?? nil
        confirmed = (try? core.decodeIfPresent(Bool.self, forKey: .confirmed)) ?? nil
        complete = (try? core.decodeIfPresent(Bool.self, forKey: .complete)) ?? nil
        var values: [String: Double] = [:]
        let all = try decoder.container(keyedBy: AnyKey.self)
        for key in all.allKeys {
            if let number = try? all.decode(Double.self, forKey: key) { values[key.stringValue] = number }
        }
        self.values = values
    }

    func value(_ name: String) -> Double? { values[name] }
}

struct Detail: Decodable, Sendable {
    let item: Item
    let period: String
    let bars: [Bar]
    let quote: Quote?
    let source: String
    let adjustment: String
    let fetched: Double?
    let complete: Int
    let status: String
}

struct ScanTask: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let status: String
    let total: Int
    let done: Int
    let created: Double
    var kind: String?
    var matched, insufficient, failed, notMatched: Int?
    var strategy: String?

    private enum CodingKeys: String, CodingKey {
        case id, status, total, done, created, kind, matched, insufficient, failed, strategy
        case notMatched = "not_matched"
    }

    var isActive: Bool { status == "running" || status == "queued" || status == "cancelling" }
    var isComplete: Bool { status == "complete" }
    var progress: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
    var title: String {
        switch kind {
        case "scan": strategy ?? "筛选"
        case "update": "更新日线"
        case "catalog": "同步品种"
        default: strategy ?? kind ?? "任务"
        }
    }
}

/// A matching or notified instrument as the scan results, notifications and watchlist all report it.
struct Signal: Decodable, Hashable, Sendable {
    let item: Item
    let period: String
    let status: String
    var price, change: Double?
    var strategy, trigger: String?
    var firstGreen, firstRed: Bool?
    var greenDate, redDate: String?
    var confirmed, complete: Bool?
    var fetched: Double?

    private enum Key: String, CodingKey {
        case item, period, status, price, change, strategy, trigger, confirmed, complete, fetched
        case firstGreen = "first_green", firstRed = "first_red"
        case greenDate = "green_date", redDate = "red_date"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        item = try c.decode(Item.self, forKey: .item)
        period = try c.decode(String.self, forKey: .period)
        status = try c.decode(String.self, forKey: .status)
        func soft<T: Decodable>(_ key: Key) -> T? { try? c.decodeIfPresent(T.self, forKey: key) }
        price = soft(.price)
        change = soft(.change)
        strategy = soft(.strategy)
        trigger = soft(.trigger)
        firstGreen = soft(.firstGreen)
        firstRed = soft(.firstRed)
        greenDate = soft(.greenDate)
        redDate = soft(.redDate)
        confirmed = soft(.confirmed)
        complete = soft(.complete)
        fetched = soft(.fetched)
    }
}

struct Watch: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let state: String
    let started: Double
    let updated: Double
    let item: Item
    let period: String
    var status: String?
    var price, change: Double?
    var strategy, trigger: String?

    private enum Key: String, CodingKey {
        case id, state, started, updated, item, period, status, price, change, strategy, trigger
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id)
        state = try c.decode(String.self, forKey: .state)
        started = try c.decode(Double.self, forKey: .started)
        updated = try c.decode(Double.self, forKey: .updated)
        item = try c.decode(Item.self, forKey: .item)
        period = try c.decode(String.self, forKey: .period)
        func soft<T: Decodable>(_ key: Key) -> T? { try? c.decodeIfPresent(T.self, forKey: key) }
        status = soft(.status)
        price = soft(.price)
        change = soft(.change)
        strategy = soft(.strategy)
        trigger = soft(.trigger)
    }
}

struct SignalPage: Decodable, Sendable {
    let items: [Signal]
    let total: Int
}

struct CatalogPage: Decodable, Sendable {
    let items: [Item]
    let total: Int
}

struct StrategySummary: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    var description: String?
    var scheduled: Bool?
    var favorite: Bool?
    var modified: Double?
}

struct Meta: Decodable, Sendable {
    let periods: [String]
}

struct TaskRef: Decodable, Sendable {
    let id: String
}

struct UpdateRequest: Encodable, Sendable {
    var ids: [String]
    var bases: [String] = ["1d"]
    var adjustment: String = "qfq"
    var days: Int = 1460
}

/// What the quote page needs to open an instrument.
struct QuoteRequest: Hashable, Sendable {
    var item: Item
    var period: String = "1d"
    var trigger: String?
    var source: String = "akshare"
    var adjustment: String = "qfq"
}

struct Favorite: Codable, Hashable, Identifiable, Sendable {
    var item: Item
    var source: String
    var adjustment: String
    var id: String { item.id }
}

enum Status {
    static let kind = ["stock": "股票", "etf": "ETF", "index": "指数", "lof": "LOF"]

    static let labels = [
        "matched": "已触发", "insufficient": "数据不足", "not_matched": "未触发", "failed": "失败",
        "running": "进行中", "queued": "排队中", "cancelling": "正在取消", "cancelled": "已取消",
        "complete": "已完成", "interrupted": "已中断", "waiting": "等待后续信号", "inactive": "信号失效或已过期",
        "green": "绿色", "purple": "紫色", "neutral": "无有效信号", "red": "主力进场", "wash": "洗盘",
        "yellow": "主力拉高", "blue": "出货", "active": "观察中",
    ]

    static func label(_ raw: String?) -> String { raw.map { labels[$0] ?? $0 } ?? "—" }

    static let adjustments = ["raw": "不复权", "qfq": "前复权", "hfq": "后复权"]
}
