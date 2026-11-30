import SwiftUI

struct ServerSetupView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ServerAddress.usual.absoluteString
    @State private var connecting = false

    private var origin: URL? { ServerAddress.origin(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://你的服务地址", text: $text)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("server")
                } header: {
                    Text("服务器")
                } footer: {
                    if !text.trimmingCharacters(in: .whitespaces).isEmpty && origin == nil {
                        Text("请输入有效的 HTTPS 地址，例如 https://stock.example.com")
                            .foregroundStyle(.rising)
                    } else {
                        Text("填写已部署的 HTTPS 地址，用于更新行情、筛选和同步自选。")
                    }
                }
                Section {
                    Button {
                        Task { await connect() }
                    } label: {
                        HStack {
                            Spacer()
                            if connecting {
                                ProgressView()
                            } else {
                                Text("继续").fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(origin == nil || connecting)
                    .accessibilityIdentifier("continue")
                }
            }
            .navigationTitle("连接 MarketPulse")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func connect() async {
        guard let origin else { return }
        connecting = true
        await model.connect(to: origin)
        connecting = false
    }
}

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var username = ""
    @State private var password = ""
    @State private var remember = true
    @State private var failure: String?
    @State private var sending = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("用户名", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("username")
                    SecureField("密码", text: $password)
                        .textContentType(.password)
                        .accessibilityIdentifier("password")
                } footer: {
                    if let failure {
                        Text(failure)
                            .foregroundStyle(.rising)
                    } else if let server = model.server {
                        Text(ServerAddress.label(server))
                    }
                }
                Section {
                    Toggle("记住登录", isOn: $remember)
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            Spacer()
                            if sending {
                                ProgressView()
                            } else {
                                Text("登录").fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(username.isEmpty || password.isEmpty || sending)
                    .accessibilityIdentifier("submit")
                } footer: {
                    Text("记住登录后，会话过期时会自动重新登录。登录信息只保存在这台设备的钥匙串里。")
                }
                Section {
                    Button("更换服务器", role: .destructive) {
                        Task { await model.forgetServer() }
                    }
                }
            }
            .navigationTitle("登录 MarketPulse")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func submit() async {
        sending = true
        failure = await model.logIn(username: username, password: password, remember: remember)
        sending = false
    }
}
