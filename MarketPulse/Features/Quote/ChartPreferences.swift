import Foundation

struct MALine: Codable, Hashable, Identifiable, Sendable {
    var period: Int
    var color: String
    var width: Int
    var id: Int { period }
}

enum BullishStyle: String, Codable, Sendable {
    case solid, hollow
}

enum OverlayMode: String, Codable, Sendable {
    case bare, ma, monitor, both
}

enum ChartSlot: String, Codable, CaseIterable, Sendable {
    case clean, mos, volume, amount, rsi, macd, standardMacd, none

    var name: String {
        switch self {
        case .clean: "主力清洗"
        case .mos: "神秘资金"
        case .volume: "成交量"
        case .amount: "成交额"
        case .rsi: "RSI"
        case .macd: "MACD 底背离"
        case .standardMacd: "MACD（标准）"
        case .none: "隐藏"
        }
    }
}

/// Everything the quote page and its chart need to agree on. Stored in UserDefaults as JSON.
struct ChartPreferences: Codable, Equatable, Sendable {
    static let palette = ["#eab657", "#e77bd0", "#5ea9f3", "#9f8bed", "#39bd9e", "#dc704f"]
    static let storeKey = "chart-preferences"

    var movingAverages = [MALine(period: 5, color: "#eab657", width: 1), MALine(period: 10, color: "#e77bd0", width: 1),
                          MALine(period: 20, color: "#5ea9f3", width: 1), MALine(period: 60, color: "#9f8bed", width: 1)]
    var priceHeight = 300
    var panelHeight = 94
    var bullishStyle: BullishStyle = .solid
    var slots: [ChartSlot] = [.clean, .mos]
    var mode: OverlayMode = .ma
    var showTd9 = false
    var showTd13 = false
    var defaultPeriod = "1d"

    var maEnabled: Bool { mode == .ma || mode == .both }
    var monitorEnabled: Bool { mode == .monitor || mode == .both }

    static func load() -> ChartPreferences {
        UserDefaults.standard.data(forKey: storeKey)
            .flatMap { try? JSONDecoder().decode(ChartPreferences.self, from: $0) } ?? ChartPreferences()
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.storeKey)
    }
}

struct ChartPanel: Identifiable, Equatable, Sendable {
    let slot: ChartSlot
    /// The slot's position among the two sub-charts, which stays stable when the other one is hidden.
    let index: Int
    let top: Int
    let height: Int
    var id: Int { index }
}

/// Where each sub-chart sits inside the chart canvas. `chart.js` derives the same numbers, so the native readout
/// strips line up with the grids the web view draws.
struct ChartLayout: Equatable, Sendable {
    let priceHeight: Int
    let panels: [ChartPanel]
    let height: Int

    init(_ preferences: ChartPreferences) {
        priceHeight = preferences.priceHeight
        var top = preferences.priceHeight + 24
        var panels: [ChartPanel] = []
        for (index, slot) in preferences.slots.enumerated() where slot != .none {
            let height = slot == .volume || slot == .amount ? Int((Double(preferences.panelHeight) * 56 / 94).rounded()) : preferences.panelHeight
            panels.append(ChartPanel(slot: slot, index: index, top: top, height: height))
            top += height + 41
        }
        self.panels = panels
        height = top + 22
    }
}
