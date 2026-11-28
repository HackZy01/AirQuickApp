import Foundation

enum AirQuickDownloads {
    static func makeDestination(root: URL) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let destination = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        #if canImport(UIKit)
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        #else
        let attributes: [FileAttributeKey: Any] = [:]
        #endif
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false, attributes: attributes)
        return destination
    }

    static func files(root: URL) throws -> [[String: Any]] {
        let manager = FileManager.default
        guard manager.fileExists(atPath: root.path) else { return [] }
        let root = root.standardizedFileURL.resolvingSymlinksInPath()
        let prefix = root.path + "/"
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        var traversalError: Error?
        guard let enumerator = manager.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles], errorHandler: { _, error in
            traversalError = error
            return false
        }) else {
            throw CocoaError(.fileReadUnknown)
        }
        var files: [[String: Any]] = []
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: keys) else { continue }
            guard values.isSymbolicLink != true,
                  url.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(prefix) else {
                if values.isDirectory == true { enumerator.skipDescendants() }
                continue
            }
            guard values.isRegularFile == true else { continue }
            files.append(["name": url.lastPathComponent, "url": url.absoluteString, "size": values.fileSize ?? 0])
        }
        if let traversalError { throw traversalError }
        return files.sorted { ($0["url"] as? String ?? "") < ($1["url"] as? String ?? "") }
    }
}
