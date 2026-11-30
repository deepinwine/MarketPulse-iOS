import SwiftUI

struct QuoteView: View {
    let request: QuoteRequest
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var period: String
    @State private var payload: ChartPayload?
    @State private var failure: String?
    @State private var loading = false
    @State private var selected: String?
    @State private var zoom: ClosedRange<Double> = 0...100
    @State private var commandNumber = 0
    @State private var command: ChartCommand?
    @State private var settingsPresented = false
    @State private var followingUpdate = false

    init(request: QuoteRequest) {
        self.request = request
        _period = State(initialValue: request.period)
    }

    private struct LoadKey: Equatable {
        let period: String
        let averages: [MALine]
    }

    private var detail: Detail? { payload?.detail }

    private var readoutBar: Bar? {
        guard let bars = detail?.bars else { return nil }
        return selected.flatMap { time in bars.first { $0.time == time } } ?? bars.last
    }

    /// The price under the title: the server's quote, else the last two closes.
    private var latest: Quote {
        if let quote = detail?.quote { return quote }
        let closes = detail?.bars.filter { $0.close != nil }.suffix(2) ?? []
        var quote = Quote()
        quote.close = closes.last?.close
        quote.time = closes.last?.time
        if closes.count == 2, let last = closes.last?.close, let prior = closes.first?.close {
            quote.change = 100 * (last / prior - 1)
        }
        return quote
    }

    var body: some View {
        let layout = ChartLayout(model.chart)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                headline
                readout
                legend
                PeriodBar(periods: model.periods, period: $period)
                    .padding(.vertical, 8)
                chartArea(layout)
            }
            .padding(.bottom, 16)
        }
        .background(Color.canvas)
        .navigationTitle(request.item.name)
        .navigationBarTitleDisplayMode(.inline)
        // A chart wants the whole screen; the tabs come back with the parent.
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    model.toggleFavorite(request.item)
                } label: {
                    Image(systemName: model.isFavorite(request.item) ? "star.fill" : "star")
                }
                .accessibilityLabel(model.isFavorite(request.item) ? "移除自选" : "加自选")
                .accessibilityIdentifier("favorite")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    settingsPresented = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .accessibilityLabel("图表设置")
                .accessibilityIdentifier("chart-settings")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            actionBar
        }
        .task(id: LoadKey(period: period, averages: model.chart.movingAverages)) {
            await load()
        }
        .onChange(of: model.running?.id) { before, after in
            if before != nil, after == nil, followingUpdate {
                followingUpdate = false
                Task { await load() }
            }
        }
        .sheet(isPresented: $settingsPresented) {
            ChartSettingsView(chart: model.chart)
        }
    }

    private var headline: some View {
        let latest = latest
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(request.item.code) · \(request.item.kindName)")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Format.number(latest.close))
                    .font(.system(size: 30, weight: .bold))
                    .monospacedDigit()
                Text(Format.percent(latest.change))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(tone(latest.change))
            .accessibilityIdentifier("quote-price")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var readout: some View {
        let bar = readoutBar
        let color = candleTone(bar)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(Format.clock(bar.map { $0.provisional == true ? ($0.available ?? $0.time) : $0.time }))
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                Text(barState(bar) + (selected == nil ? " · 最新 K 线" : " · 所选 K 线"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if selected != nil {
                    Button("回到最新") {
                        selected = nil
                        send(.resetPointer)
                    }
                    .font(.caption)
                }
            }
            HStack(spacing: 0) {
                ForEach([("开盘", bar?.open), ("最高", bar?.high), ("最低", bar?.low), ("收盘", bar?.close)], id: \.0) { price in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(price.0)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(Format.number(price.1))
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(color)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder private var legend: some View {
        if model.chart.maEnabled {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(model.chart.movingAverages) { line in
                        HStack(spacing: 4) {
                            Text("MA\(line.period)")
                            Text(readoutBar?.value("ma\(line.period)").map(Format.number) ?? "数据不足")
                        }
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Color(hex: line.color))
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 8)
        }
    }

    private func chartArea(_ layout: ChartLayout) -> some View {
        ZStack(alignment: .topLeading) {
            if let payload {
                ChartView(
                    detail: String(decoding: payload.raw, as: UTF8.self),
                    options: ChartOptions(model.chart, light: scheme != .dark, trigger: request.trigger).json,
                    command: command,
                    onSelect: { selected = $0 },
                    onZoom: { start, end in zoom = start...max(start, end) }
                )
            } else if loading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let failure {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(failure)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("重试") {
                        Task { await load() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ForEach(layout.panels) { panel in
                PanelReadout(bar: readoutBar, slot: panel.slot) {
                    changeSlot(panel.index, to: $0)
                }
                .frame(height: 27, alignment: .leading)
                .offset(y: CGFloat(panel.top))
            }
            HStack(spacing: 26) {
                panButton("chevron.left", label: "查看更早的 K 线", enabled: zoom.lowerBound > 0.00001) { send(.earlier) }
                panButton("chevron.right", label: "查看更新的 K 线", enabled: zoom.upperBound < 99.99999) { send(.later) }
            }
            .frame(maxWidth: .infinity)
            .offset(y: CGFloat(layout.priceHeight - 26))
        }
        .frame(height: CGFloat(layout.height))
        .opacity(loading ? 0.6 : 1)
    }

    private func panButton(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.4))
                .frame(width: 34, height: 26)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var actionBar: some View {
        HStack(spacing: 16) {
            Button {
                Task { await update() }
            } label: {
                Label("更新 K 线", systemImage: "arrow.down.circle")
            }
            .disabled(model.activeTask != nil)
            Spacer()
            Menu {
                LabeledContent("来源", value: detail?.source == "csv" ? "CSV" : "AkShare")
                LabeledContent("复权", value: Status.adjustments[detail?.adjustment ?? request.adjustment] ?? "—")
                LabeledContent("完整 K 线", value: "\(detail?.complete ?? 0) / \(detail?.bars.count ?? 0) 根")
                LabeledContent("获取时间", value: Format.clock(epoch: detail?.fetched))
                LabeledContent("指标", value: "待校验")
            } label: {
                Label("行情说明", systemImage: "info.circle")
            }
            .accessibilityIdentifier("quote-info")
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func candleTone(_ bar: Bar?) -> Color {
        guard let bar, let close = bar.close, let open = bar.open else { return .secondary }
        return close >= open ? .rising : .falling
    }

    private func barState(_ bar: Bar?) -> String {
        guard let bar else { return "暂无行情" }
        if bar.close == nil { return "行情缺失" }
        if bar.confirmed == true { return "已确认" }
        return bar.provisional == true ? "进行中" : "未确认"
    }

    private func send(_ action: ChartCommand.Action) {
        commandNumber += 1
        command = ChartCommand(number: commandNumber, action: action)
    }

    /// Swapping in a value the other sub-chart shows trades the two, the way the web app does.
    private func changeSlot(_ index: Int, to slot: ChartSlot) {
        var slots = model.chart.slots
        guard slots.indices.contains(index) else { return }
        let other = 1 - index
        if slot != .none, slots.indices.contains(other), slots[other] == slot {
            slots[other] = slots[index]
        }
        slots[index] = slot
        model.chart.slots = slots
    }

    private func load() async {
        loading = true
        failure = nil
        defer { loading = false }
        var wanted = request
        wanted.period = period
        switch await model.bars(for: wanted) {
        case .success(let loaded):
            guard !Task.isCancelled else { return }
            payload = loaded
            selected = nil
        case .failure(let error):
            guard !Task.isCancelled else { return }
            if payload == nil { failure = error.errorDescription }
        }
    }

    private func update() async {
        followingUpdate = true
        let minuteBased = period.hasSuffix("m") && !period.hasSuffix("mo")
        await model.start("bars/update", json: UpdateRequest(ids: [request.item.id], bases: [minuteBased ? "1m" : "1d"], adjustment: request.adjustment))
        if model.running == nil {
            followingUpdate = false
        }
    }
}

struct PeriodBar: View {
    let periods: [String]
    @Binding var period: String

    /// Days and longer first, so the usual choices are on screen without scrolling; the server lists minutes first.
    private var ordered: [String] {
        periods.filter { !Self.isMinute($0) } + periods.filter(Self.isMinute)
    }

    private static func isMinute(_ period: String) -> Bool {
        period.hasSuffix("m") && !period.hasSuffix("mo")
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ordered, id: \.self) { candidate in
                    let chosen = candidate == period
                    Button {
                        period = candidate
                    } label: {
                        Text(Format.periodName(candidate))
                            .font(.caption.weight(chosen ? .semibold : .regular))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(chosen ? Color.accent.opacity(0.18) : Color.clear, in: Capsule())
                            .foregroundStyle(chosen ? Color.accent : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("period-\(candidate)")
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct Reading: Identifiable {
    let label: String
    let value: String
    var color: Color = .primary
    var id: String { label }
}

/// The figures a sub-chart reads out for the selected bar, as the web app's `readings` lists them.
func readings(_ bar: Bar?, slot: ChartSlot) -> [Reading] {
    switch slot {
    case .clean:
        return [("red_value", "主力进场", "#ef5364"), ("wash_value", "洗盘", "#00dc7d"),
                ("yellow_value", "主力拉高", "#eebc42"), ("blue_value", "出货", "#528af3")]
            .map { Reading(label: $0.1, value: Format.compact(bar?.value($0.0)), color: Color(hex: $0.2)) }
    case .mos:
        guard let d = bar?.value("d") else { return [Reading(label: "状态", value: "数据不足")] }
        let half = 50 * abs(d)
        let state: Reading
        if d < 0 {
            state = Reading(label: "状态", value: "绿色", color: .falling)
        } else if d > 0 {
            state = Reading(label: "状态", value: "紫色", color: .violet)
        } else {
            state = Reading(label: "状态", value: "零带宽")
        }
        return [state, Reading(label: "上沿", value: Format.compact(50 + half)), Reading(label: "下沿", value: Format.compact(50 - half))]
    case .volume:
        return [Reading(label: "数值", value: Format.compact(bar?.vol))]
    case .amount:
        return [Reading(label: "数值", value: Format.compact(bar?.amount))]
    case .rsi:
        return [6, 12, 24].map { Reading(label: "RSI\($0)", value: Format.number(bar?.value("rsi\($0)"))) }
    case .macd, .standardMacd:
        let prefix = slot == .standardMacd ? "macd_standard_" : "macd_"
        return [("DIF", prefix + "diff"), ("DEA", prefix + "dea"), ("柱体", prefix + (slot == .standardMacd ? "hist" : "hist_value"))]
            .map { Reading(label: $0.0, value: Format.number(bar?.value($0.1))) }
    case .none:
        return []
    }
}

/// Sits over the top of one sub-chart: its name is a menu for swapping it, beside its current readings.
struct PanelReadout: View {
    let bar: Bar?
    let slot: ChartSlot
    let onChange: (ChartSlot) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(ChartSlot.allCases.filter { $0 != .none }, id: \.self) { candidate in
                    Button(candidate.name) { onChange(candidate) }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(slot.name)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .contentShape(.rect)
            }
            .accessibilityIdentifier("panel-\(slot.rawValue)")
            ForEach(readings(bar, slot: slot)) { reading in
                HStack(spacing: 3) {
                    Text(reading.label)
                        .foregroundStyle(.secondary)
                    Text(reading.value)
                        .foregroundStyle(reading.color)
                }
                .font(.caption2)
                .monospacedDigit()
            }
        }
        .padding(.horizontal, 8)
    }
}
