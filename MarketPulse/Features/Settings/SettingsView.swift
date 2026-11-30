import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var webPresented = false
    @State private var confirmingChange = false

    private var appearance: Binding<Appearance> {
        Binding(get: { model.appearance }, set: { model.appearance = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("服务器") {
                    LabeledContent("地址", value: model.server.map(ServerAddress.label) ?? "—")
                    Button("更换服务器", role: .destructive) {
                        confirmingChange = true
                    }
                }
                Section {
                    if let username = model.rememberedUsername {
                        LabeledContent("账号", value: username)
                    }
                    Button("退出登录", role: .destructive) {
                        Task { await model.logOut() }
                    }
                    if model.remembersLogin {
                        Button("忘记登录信息") { model.forgetLogin() }
                    }
                } header: {
                    Text("账户")
                } footer: {
                    Text(model.remembersLogin ? "登录信息保存在这台设备的钥匙串里，会话过期时自动重新登录。" : "没有保存登录信息，每次会话过期后需要重新登录。")
                }
                Section("外观") {
                    Picker("外观", selection: appearance) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Button {
                        webPresented = true
                    } label: {
                        Label("打开网页版", systemImage: "safari")
                    }
                    .accessibilityIdentifier("open-web")
                } header: {
                    Text("网页版")
                } footer: {
                    Text("策略编辑、导入 CSV 等尚未移植到原生界面的功能，先在网页版里使用。")
                }
                Section("关于") {
                    LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(isPresented: $webPresented) {
                WebFallbackView()
            }
            .confirmationDialog("更换服务器会退出登录，确定吗？", isPresented: $confirmingChange, titleVisibility: .visible) {
                Button("更换服务器", role: .destructive) {
                    Task { await model.forgetServer() }
                }
            }
        }
    }
}

/// The server's full web app behind a native close button.
struct WebFallbackView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WebPage(server: model.server ?? ServerAddress.usual)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("网页版")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { dismiss() }
                    }
                }
        }
    }
}

struct WebPage: UIViewControllerRepresentable {
    let server: URL

    func makeUIViewController(context: Context) -> ServerViewController {
        ServerViewController(server: server)
    }

    func updateUIViewController(_ controller: ServerViewController, context: Context) {
        controller.adoptSession()
    }
}
