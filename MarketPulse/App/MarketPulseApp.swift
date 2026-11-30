import SwiftUI

@main
struct MarketPulseApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(.accent)
                .preferredColorScheme(model.appearance.scheme)
                .task { await model.start() }
                .onChange(of: scenePhase) { _, phase in
                    // Coming back to the foreground brings the lists up to date; the first activation is start()'s.
                    guard phase == .active, !model.starting, model.phase == .main else { return }
                    Task { await model.refresh() }
                }
        }
    }
}
