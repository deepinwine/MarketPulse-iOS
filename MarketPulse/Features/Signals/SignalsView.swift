import SwiftUI

struct SignalsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                Section("筛选记录") {
                    if model.scans.isEmpty {
                        EmptyHint("还没有筛选记录。")
                    }
                    ForEach(model.scans) { task in
                        NavigationLink(value: task) {
                            ScanHistoryRow(task: task)
                        }
                    }
                }
                Section("信号通知") {
                    if model.notifications.isEmpty {
                        EmptyHint("还没有通知。观察中的证券出现新信号时会记录在这里。")
                    }
                    ForEach(Array(model.notifications.enumerated()), id: \.offset) { _, signal in
                        NavigationLink(value: QuoteRequest(item: signal.item, period: signal.period, trigger: signal.trigger)) {
                            SignalRow(signal: signal)
                        }
                    }
                }
            }
            .navigationTitle("信号")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await model.refresh() }
            .navigationDestinations()
        }
    }
}

private struct ScanHistoryRow: View {
    let task: ScanTask

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(task.strategy ?? "筛选")
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(Format.clock(epoch: task.created))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 5) {
                StatusPill(text: Status.label(task.status), color: signalColor(task.status))
                Text("已触发 \(task.matched ?? 0)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct SignalRow: View {
    let signal: Signal

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ItemRow(item: signal.item) {
                PriceChange(price: signal.price ?? signal.item.latestQuote, change: signal.change ?? signal.item.changePercent)
            }
            HStack(spacing: 8) {
                StatusPill(text: Status.label(signal.status), color: signalColor(signal.status))
                Text([signal.strategy, Format.periodName(signal.period)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if let fetched = signal.fetched {
                    Text(Format.stamp(fetched))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// What one scan found, behind the same status tabs the web app offers. A page holds 300 rows.
struct ScanResultsView: View {
    let task: ScanTask
    @Environment(AppModel.self) private var model
    @State private var filter = "matched"
    @State private var rows: [Signal] = []
    @State private var total = 0
    @State private var loading = false

    private let filters: [(status: String, title: String)] = [("matched", "已触发"), ("insufficient", "数据不足"), ("not_matched", "未触发"), ("", "全部")]

    var body: some View {
        List {
            if loading && rows.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .listRowSeparator(.hidden)
            } else if rows.isEmpty {
                EmptyHint("没有符合条件的记录")
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    NavigationLink(value: QuoteRequest(item: row.item, period: row.period, trigger: row.trigger)) {
                        ItemRow(item: row.item) {
                            VStack(alignment: .trailing, spacing: 3) {
                                PriceChange(price: row.price, change: row.change)
                                Text(Format.periodName(row.period))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if total > rows.count {
                    Text("仅显示前 \(rows.count) 条，共 \(total) 条")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(task.strategy ?? "筛选结果")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker("状态", selection: $filter) {
                ForEach(filters, id: \.status) { Text($0.title).tag($0.status) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .task(id: filter) { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        if case .success(let page) = await model.results(of: task, status: filter) {
            rows = page.items
            total = page.total
        }
    }
}
