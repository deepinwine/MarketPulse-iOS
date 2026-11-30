import Foundation

/// The last response of every list, kept per server so the app opens on real content instead of a spinner.
struct DiskCache: Sendable {
    let directory: URL

    init(server: URL) {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MarketPulse", isDirectory: true)
        directory = root.appendingPathComponent(server.host ?? "server", isDirectory: true)
    }

    init(directory: URL) {
        self.directory = directory
    }

    func data(_ key: String) -> Data? {
        try? Data(contentsOf: directory.appendingPathComponent(key + ".json"))
    }

    func set(_ data: Data?, for key: String) {
        let file = directory.appendingPathComponent(key + ".json")
        guard let data else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// When the newest cached list was fetched.
    var savedAt: Date? {
        data("saved-at").flatMap { String(data: $0, encoding: .utf8) }.flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
    }

    func touch() {
        set(Data(String(Date().timeIntervalSince1970).utf8), for: "saved-at")
    }
}
