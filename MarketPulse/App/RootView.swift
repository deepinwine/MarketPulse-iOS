import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()
            switch model.phase {
            case .setup:
                ServerSetupView()
                .transition(.opacity)
            case .login:
                LoginView()
                .transition(.opacity)
            case .main:
                MainTabView()
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.phase)
        .overlay(alignment: .top) { NoticeView() }
        .overlay(alignment: .top) {
            if model.refreshing || model.starting {
                GeometryReader { proxy in
                    ProgressView()
                        .frame(width: proxy.size.width)
                        .offset(y: proxy.safeAreaInsets.top)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

/// A sentence from the model, shown above everything for a few seconds.
struct NoticeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let notice = model.notice {
            Text(notice)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .padding(.top, 8)
                .onTapGesture { model.notice = nil }
                .task(id: notice) {
                    try? await Task.sleep(for: .seconds(3.5))
                    model.notice = nil
                }
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// Shown instead of a list when nothing was kept and the server cannot be reached.
struct OfflineCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.slash")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("暂时无法连接服务器")
                .font(.headline)
            if let server = model.server {
                Text(ServerAddress.label(server))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button("重试") {
                Task { await model.refresh() }
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
        .listRowSeparator(.hidden)
    }
}

extension View {
    func navigationDestinations() -> some View {
        navigationDestination(for: QuoteRequest.self) { QuoteView(request: $0) }
            .navigationDestination(for: ScanTask.self) { ScanResultsView(task: $0) }
    }
}
