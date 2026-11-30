import SwiftUI

struct WatchlistView: View {
    var body: some View {
        NavigationStack {
            WatchlistContent(title: "自选")
                .navigationDestinations()
        }
    }
}

/// The server's watch pool and this device's own picks, behind a segmented control.
struct WatchlistContent: View {
    let title: String
    @Environment(AppModel.self) private var model
    @State private var section: Pane = .pool

    enum Pane: String, CaseIterable {
        case pool = "观察池"
        case picks = "自选"
    }

    var body: some View {
        List {
            Picker("列表", selection: $section) {
                ForEach(Pane.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            switch section {
            case .picks:
                picks
            case .pool:
                pool
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refresh() }
    }

    private var picks: some View {
        Section {
            if model.favorites.isEmpty {
                EmptyHint("在个股页点星标加入自选。自选保存在这台设备上。")
            }
            ForEach(model.favorites) { favorite in
                NavigationLink(value: QuoteRequest(item: favorite.item, period: model.chart.defaultPeriod, source: favorite.source, adjustment: favorite.adjustment)) {
                    ItemRow(item: favorite.item) {
                        PriceChange(price: favorite.item.latestQuote, change: favorite.item.changePercent)
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button("移除", role: .destructive) {
                        model.favorites.removeAll { $0.id == favorite.id }
                    }
                }
            }
        }
    }

    private var pool: some View {
        Section {
            if model.watch.isEmpty {
                EmptyHint("观察池是空的。在网页版的筛选结果里点「观察」加入的证券会出现在这里。")
            }
            ForEach(model.watch) { entry in
                NavigationLink(value: QuoteRequest(item: entry.item, period: entry.period, trigger: entry.trigger)) {
                    WatchRow(entry: entry)
                }
                .swipeActions(edge: .trailing) {
                    Button("停止观察", role: .destructive) {
                        Task {
                            if await model.cancelWatch(entry) == false { model.notice = "停止观察失败，请稍后再试" }
                        }
                    }
                    .disabled(entry.state == "cancelled")
                }
            }
        } footer: {
            if model.stale {
                Text("更新失败，显示上次取得的数据")
            }
        }
    }
}

private struct WatchRow: View {
    let entry: Watch

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ItemRow(item: entry.item) {
                PriceChange(price: entry.price ?? entry.item.latestQuote, change: entry.change ?? entry.item.changePercent)
            }
            HStack(spacing: 8) {
                StatusPill(text: Status.label(entry.status), color: signalColor(entry.status))
                Text("\(entry.strategy ?? "") · \(Format.periodName(entry.period))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}
