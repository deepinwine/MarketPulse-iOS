import SwiftUI

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: Tab = .market

    enum Tab: Hashable { case market, watchlist, signals, settings }

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label("行情", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(Tab.market)
            WatchlistView()
                .tabItem { Label("自选", systemImage: "star") }
                .tag(Tab.watchlist)
            SignalsView()
                .tabItem { Label("信号", systemImage: "bolt") }
                .tag(Tab.signals)
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
    }
}
