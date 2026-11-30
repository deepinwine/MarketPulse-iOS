import UIKit

/// The「连接服务器」alert. Connect stays disabled until the field holds a valid HTTPS origin.
@MainActor
enum ServerPrompt {
    static let title = "连接 MarketPulse"
    static let message = "填写已部署的 HTTPS 地址，用于更新行情、筛选和同步自选。"
    static let complaint = "请输入有效的 HTTPS 地址，例如 https://stock.example.com"

    static func make(text: String, onConnect: @escaping @MainActor (URL) -> Void) -> UIAlertController {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        let connect = UIAlertAction(title: "连接", style: .default) { [weak alert] _ in
            guard let origin = ServerAddress.origin(alert?.textFields?.first?.text ?? "") else { return }
            onConnect(origin)
        }
        alert.addAction(connect)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addTextField { [weak connect, weak alert] field in
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.spellCheckingType = .no
            field.placeholder = "https://你的服务地址"
            field.text = text
            field.clearButtonMode = .whileEditing
            connect?.isEnabled = ServerAddress.origin(text) != nil
            field.addAction(UIAction { [weak field, weak connect, weak alert] _ in
                let value = field?.text ?? ""
                let valid = ServerAddress.origin(value) != nil
                connect?.isEnabled = valid
                alert?.message = valid || value.trimmingCharacters(in: .whitespaces).isEmpty ? message : complaint
            }, for: .editingChanged)
        }
        return alert
    }
}
