import XCTest
@testable import MarketPulse

final class ModelsTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try APIClient.decode(T.self, from: Data(json.utf8))
    }

    func testItemReadsSnakeCaseAndSkipsTheRest() throws {
        let item = try decode(Item.self, Fixtures.item)
        XCTAssertEqual(item.id, "SH:stock:600519")
        XCTAssertEqual(item.latestQuote, 1500.5)
        XCTAssertEqual(item.changePercent, 1.25)
        XCTAssertEqual(item.kindName, "股票")
    }

    func testMarketIndexCarriesItsInstrumentAndEpoch() throws {
        let index = try decode(MarketIndex.self, Fixtures.index)
        XCTAssertEqual(index.item?.code, "600519")
        XCTAssertEqual(index.close, 3606.49)
        XCTAssertEqual(index.change, 3.73)
        XCTAssertEqual(index.time, 1795762800)
    }

    func testDetailKeepsNamedColumnsAndCollectsTheRest() throws {
        let detail = try decode(Detail.self, Fixtures.detail)
        XCTAssertEqual(detail.bars.count, 2)
        let first = detail.bars[0]
        let latest = detail.bars[1]
        XCTAssertEqual(first.time, "2026-11-26T07:00:00+00:00")
        XCTAssertNil(first.value("ma5"), "a null column stays null")
        XCTAssertEqual(first.value("ma10"), 1501.25)
        XCTAssertEqual(first.value("red_value"), 12.5)
        XCTAssertNil(first.values["confirmed"], "flags are not readings")
        XCTAssertNil(first.values["time"], "nor is text")
        XCTAssertEqual(latest.provisional, true)
        XCTAssertEqual(latest.vol, 23456)
        XCTAssertEqual(detail.quote?.change, 0.17)
        XCTAssertEqual(detail.fetched, 1795762800.5)
        XCTAssertEqual(detail.complete, 2)
        XCTAssertEqual(detail.status, "available")
    }

    func testTaskKnowsWhetherItIsStillRunning() throws {
        let finished = try decode(ScanTask.self, Fixtures.task)
        XCTAssertFalse(finished.isActive)
        XCTAssertTrue(finished.isComplete)
        XCTAssertEqual(finished.progress, 1)
        XCTAssertEqual(finished.notMatched, 9990)
        XCTAssertEqual(finished.title, "示例策略")
        let running = try decode(ScanTask.self, Fixtures.task.replacingOccurrences(of: "\"status\":\"complete\"", with: "\"status\":\"running\""))
        XCTAssertTrue(running.isActive)
        XCTAssertFalse(running.isComplete)
    }

    func testWatchAndSignalTolerateLooseOptionalFields() throws {
        let entry = try decode(Watch.self, Fixtures.watch)
        XCTAssertEqual(entry.id, "示例策略|SH:stock:600519|1w|1795700000")
        XCTAssertEqual(entry.status, "matched")
        XCTAssertEqual(entry.period, "1w")
        XCTAssertEqual(entry.item.name, "示例股份")
        XCTAssertEqual(entry.price, 1500.5)
        // The web app's Row type lets first_green be a flag or a count; neither may break the row.
        let signal = try decode(Signal.self, Fixtures.watch.replacingOccurrences(of: "\"first_green\":true", with: "\"first_green\":1"))
        XCTAssertNil(signal.firstGreen)
        XCTAssertEqual(signal.period, "1w")
        XCTAssertEqual(signal.trigger, "2026-11-20T07:00:00+00:00")
    }

    func testStrategySummaryIgnoresTheRule() throws {
        let strategy = try decode(StrategySummary.self, Fixtures.strategy)
        XCTAssertEqual(strategy.id, "template_demo")
        XCTAssertEqual(strategy.name, "先绿色，后主力吸筹")
        XCTAssertEqual(strategy.favorite, true)
        let page = try decode(SignalPage.self, "{\"items\":[\(Fixtures.watch)],\"total\":1}")
        XCTAssertEqual(page.total, 1)
        XCTAssertEqual(page.items.first?.item.code, "600519")
    }
}

final class FormatTests: XCTestCase {
    func testNumbersReadLikeTheWebApp() {
        XCTAssertEqual(Format.number(3606.49), "3,606.49")
        XCTAssertEqual(Format.number(nil), "—")
        XCTAssertEqual(Format.percent(3.73), "+3.73%")
        XCTAssertEqual(Format.percent(-1.5), "-1.50%")
        XCTAssertEqual(Format.percent(nil), "—")
        XCTAssertEqual(Format.compact(123_456_789), "1.23亿")
        XCTAssertEqual(Format.compact(45_678.9), "4.57万")
        XCTAssertEqual(Format.compact(12.3456), "12.35")
        XCTAssertEqual(Format.compact(nil), "—")
    }

    func testStampsAreReadInShanghaiTime() {
        XCTAssertEqual(Format.clock("2026-11-27T07:00:00+00:00"), "2026/11/27 15:00")
        XCTAssertEqual(Format.clock("2026-11-27T07:00:00.123456+00:00"), "2026/11/27 15:00")
        XCTAssertEqual(Format.day(epoch: 1795762800), "2026/11/27")
        XCTAssertEqual(Format.stamp(1795762800), "11/27 15:00")
        XCTAssertEqual(Format.clock(nil as String?), "—")
    }

    func testPeriodNames() {
        let names = ["1d": "日线", "1w": "周线", "1mo": "月线", "3mo": "季线", "6mo": "半年线", "12mo": "年线",
                     "5m": "5分钟", "2w": "2周", "3d": "3日"]
        for (period, name) in names {
            XCTAssertEqual(Format.periodName(period), name)
        }
    }

    func testStatusLabels() {
        XCTAssertEqual(Status.label("matched"), "已触发")
        XCTAssertEqual(Status.label("unheard-of"), "unheard-of")
        XCTAssertEqual(Status.label(nil), "—")
    }
}

final class ChartLayoutTests: XCTestCase {
    func testDefaultLayoutMatchesTheWebApp() {
        let layout = ChartLayout(ChartPreferences())
        XCTAssertEqual(layout.panels.map(\.slot), [.clean, .mos])
        XCTAssertEqual(layout.panels.map(\.top), [324, 459])
        XCTAssertEqual(layout.panels.map(\.height), [94, 94])
        XCTAssertEqual(layout.height, 616)
    }

    func testVolumeRowsAreShorterAndHiddenOnesTakeNoSpace() {
        var preferences = ChartPreferences()
        preferences.slots = [.volume, .none]
        let short = ChartLayout(preferences)
        XCTAssertEqual(short.panels.map(\.height), [56])
        XCTAssertEqual(short.height, 443)
        preferences.slots = [.none, .none]
        XCTAssertEqual(ChartLayout(preferences).height, 346)
    }

    func testPreferencesRoundTripThroughStorage() throws {
        var preferences = ChartPreferences()
        preferences.slots = [.macd, .volume]
        preferences.mode = .both
        preferences.showTd9 = true
        preferences.priceHeight = 360
        let restored = try JSONDecoder().decode(ChartPreferences.self, from: JSONEncoder().encode(preferences))
        XCTAssertEqual(restored, preferences)
    }

    func testChartOptionsCarryEverythingTheScriptReads() throws {
        let json = ChartOptions(ChartPreferences(), light: true, trigger: "2026-11-20T07:00:00+00:00").json
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(object["light"] as? Bool, true)
        XCTAssertEqual(object["slots"] as? [String], ["clean", "mos"])
        XCTAssertEqual(object["mode"] as? String, "ma")
        XCTAssertEqual(object["priceHeight"] as? Int, 300)
        XCTAssertEqual((object["movingAverages"] as? [[String: Any]])?.count, 4)
        XCTAssertEqual(object["trigger"] as? String, "2026-11-20T07:00:00+00:00")
    }
}

final class DiskCacheTests: XCTestCase {
    private var cache: DiskCache!

    override func setUp() {
        super.setUp()
        cache = DiskCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cache.directory)
        super.tearDown()
    }

    func testKeepsAndDropsValues() {
        XCTAssertNil(cache.data("overview"))
        cache.set(Data("[]".utf8), for: "overview")
        XCTAssertEqual(cache.data("overview"), Data("[]".utf8))
        cache.set(nil, for: "overview")
        XCTAssertNil(cache.data("overview"))
    }

    func testRecordsWhenTheListsWereSaved() {
        XCTAssertNil(cache.savedAt)
        cache.touch()
        XCTAssertEqual(cache.savedAt?.timeIntervalSinceNow ?? 1, 0, accuracy: 5)
    }
}
