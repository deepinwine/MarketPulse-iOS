import Foundation

/// The HTTPS origins the shell agrees to show.
enum ServerAddress {
    /// Prefilled the first time, so connecting to the usual server is a single tap.
    static let usual = URL(string: "https://pulse.deepinwine.com:8443/")!
    static let storedKey = "server"

    static func stored() -> URL? {
        UserDefaults.standard.string(forKey: storedKey).flatMap(origin)
    }

    /// Reduces what the user typed to an origin such as https://example.com:8443/, or nil for anything else.
    static func origin(_ value: String) -> URL? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: text),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              parts.port.map({ (1...65535).contains($0) }) ?? true
        else { return nil }
        parts.path = "/"
        return parts.url
    }

    static func isSameOrigin(_ url: URL, as origin: URL) -> Bool {
        url.scheme?.lowercased() == "https" && origin.scheme?.lowercased() == "https"
            && url.host?.lowercased() == origin.host?.lowercased()
            && port(url) == port(origin) && url.user == nil && url.password == nil
    }

    static func label(_ origin: URL) -> String {
        guard let host = origin.host else { return origin.absoluteString }
        return host + (origin.port.map { ":\($0)" } ?? "")
    }

    private static func port(_ url: URL) -> Int { url.port ?? 443 }
}
