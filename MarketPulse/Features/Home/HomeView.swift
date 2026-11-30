import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var results: [Item] = []
    @State private var search: Task<Void, Never>?
    @State private var path = NavigationPath()

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if searching {
                    searchResults
                } else if model.stale && model.overview.isEmpty && model.tasks.isEmpty {
                    OfflineCard()
                } else {
                    marketSection
                    dataSection
                    scanSection
                    pickSection
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("行情")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "证券名称、代码或类别")
            .onChange(of: query) { _, text in schedule(text) }
            .refreshable { await model.refresh() }
            .navigationDestinations()
        }
    }

    private var marketSection: some View {
        Section {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(model.overview) { index in
                    IndexCard(index: index) { path.append($0) }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        } header: {
            HStack {
                Text("大盘指数")
                Spacer()
                Text("收盘行情")
                    .font(.caption)
                    .fontWeight(.regular)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            if model.stale {
                Text("更新失败，显示上次取得的数据。下拉可以重试。")
            }
        }
    }

    private var dataSection: some View {
        Section {
            if let task = model.activeTask {
                TaskProgress(task: task)
            }
            Button {
                Task { await model.start("bars/update-market") }
            } label: {
                Label("更新行情", systemImage: "arrow.clockwise")
            }
            .disabled(model.activeTask != nil)
            Button {
                Task { await model.start("instruments/refresh") }
            } label: {
                Label("同步品种目录", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(model.activeTask != nil)
        } header: {
            Text("数据")
        } footer: {
            Text("更新行情会拉取全市场已收盘的日线，由服务器在后台执行，可以随时离开这一页。")
        }
    }

    private var scanSection: some View {
        Section("最近筛选") {
            if let scan = model.lastScan {
                NavigationLink(value: scan) {
                    ScanSummary(task: scan)
                }
            } else {
                EmptyHint("还没有筛选记录。筛选结果出来后会显示在这里。")
            }
        }
    }

    private var pickSection: some View {
        Section {
            let picks = model.favorites.map { Pick(item: $0.item, note: "自选", request: QuoteRequest(item: $0.item, period: model.chart.defaultPeriod, source: $0.source, adjustment: $0.adjustment)) }
                + model.watch.prefix(4).map { Pick(item: $0.item, note: Status.label($0.status), request: QuoteRequest(item: $0.item, period: $0.period, trigger: $0.trigger)) }
            if picks.isEmpty {
                EmptyHint("在个股页点星标，或把筛选结果加入观察池，就会出现在这里。")
            } else {
                ForEach(picks.prefix(8)) { pick in
                    NavigationLink(value: pick.request) {
                        ItemRow(item: pick.item) {
                            Text(pick.note)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } header: {
            HStack {
                Text("关注")
                Spacer()
                NavigationLink("全部") {
                    WatchlistContent(title: "关注")
                }
                .font(.caption)
            }
        }
    }

    private var searchResults: some View {
        Section {
            if results.isEmpty {
                EmptyHint("没有匹配的证券")
            } else {
                ForEach(results) { item in
                    NavigationLink(value: QuoteRequest(item: item, period: model.chart.defaultPeriod)) {
                        ItemRow(item: item) {
                            PriceChange(price: item.latestQuote, change: item.changePercent)
                        }
                    }
                }
            }
        } header: {
            Text(results.isEmpty ? "搜索" : "搜索结果 · 前 \(results.count) 条")
        }
    }

    /// The web app waits 180ms after the last keystroke before asking the server.
    private func schedule(_ text: String) {
        search?.cancel()
        let keyword = text.trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else {
            results = []
            return
        }
        search = Task {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            if case .success(let page) = await model.search(keyword), !Task.isCancelled {
                results = page.items
            }
        }
    }

    private struct Pick: Identifiable {
        let item: Item
        let note: String
        let request: QuoteRequest
        var id: String { item.id + note }
    }
}

struct IndexCard: View {
    let index: MarketIndex
    let open: (QuoteRequest) -> Void

    private var ready: Bool { index.item != nil && index.close != nil }

    var body: some View {
        if let item = index.item, index.close != nil {
            Button {
                open(QuoteRequest(item: item, period: "1d", source: "akshare", adjustment: "raw"))
            } label: {
                card
            }
            .buttonStyle(.plain)
        } else {
            card
                .foregroundStyle(.secondary)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(index.name)
                    .font(.subheadline)
                Spacer()
                if ready {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            Text(Format.number(index.close))
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(tone(index.change))
            HStack(alignment: .firstTextBaseline) {
                Text(Format.percent(index.change))
                    .monospacedDigit()
                Spacer()
                Text(index.close == nil ? "暂无收盘数据" : Format.day(epoch: index.time))
                    .monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(tone(index.change))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct TaskProgress: View {
    let task: ScanTask

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(task.title)
                    .font(.body.weight(.medium))
                Spacer()
                Text("\(task.done) / \(task.total)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: task.progress)
            Text(Status.label(task.status))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct ScanSummary: View {
    let task: ScanTask

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(task.strategy ?? "筛选")
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Spacer()
                StatusPill(text: Status.label(task.status), color: signalColor(task.status))
            }
            HStack(spacing: 18) {
                count("已触发", task.matched, .rising)
                count("数据不足", task.insufficient, .caution)
                count("已扫描", task.total, .secondary)
            }
            Text(Format.clock(epoch: task.created))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func count(_ label: String, _ value: Int?, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(.secondary)
            Text("\(value ?? 0)").foregroundStyle(color)
        }
        .font(.subheadline)
        .monospacedDigit()
    }
}
