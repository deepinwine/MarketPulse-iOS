import WebKit

/// Saves what the page asks to download, such as the exported CSV, and hands each finished file to `completion`.
@MainActor
final class DownloadCoordinator: NSObject, WKDownloadDelegate {
    var completion: (@MainActor (URL) -> Void)?
    private var destinations: [ObjectIdentifier: URL] = [:]

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping @MainActor (URL?) -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = suggestedFilename.split(separator: "/").last.map(String.init) ?? ""
        let destination = directory.appendingPathComponent(name.isEmpty || name == "." || name == ".." ? "导出" : name)
        try? FileManager.default.removeItem(at: destination)
        destinations[ObjectIdentifier(download)] = destination
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let destination = destinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        completion?(destination)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        destinations[ObjectIdentifier(download)] = nil
    }
}
