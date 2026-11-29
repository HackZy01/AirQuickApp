import Foundation
import Darwin

enum AirQuickDownloadsError: Error {
    case invalidURL
    case deleteFailed
}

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

    static func deleteFile(at url: URL, root: URL, excludingDirectories: Set<String> = []) throws {
        guard let target = try resolveSafeTarget(url, root: root) else { return }
        let canonicalRoot = root.standardizedFileURL.resolvingSymlinksInPath()
        if excludingDirectories.contains(where: { target.path.hasPrefix($0 + "/") }) {
            throw AirQuickDownloadsError.deleteFailed
        }
        var coordinationError: NSError?
        var actionError: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forDeleting, error: &coordinationError) { coordinatedURL in
            do {
                guard let verified = try resolveSafeTarget(coordinatedURL, root: canonicalRoot) else { return }
                if excludingDirectories.contains(where: { verified.path.hasPrefix($0 + "/") }) {
                    throw AirQuickDownloadsError.deleteFailed
                }
                if unlink(verified.path) != 0 && errno != ENOENT {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            } catch {
                actionError = error
            }
        }
        if let actionError { throw actionError }
        if let coordinationError { throw coordinationError }
        pruneEmptyDirectories(from: target.deletingLastPathComponent(), root: canonicalRoot, excludingDirectories: excludingDirectories)
    }

    static func deleteAll(root: URL, excludingDirectories: Set<String> = []) throws {
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        let entries = try files(root: root)
        var firstError: Error?
        for entry in entries {
            guard let raw = entry["url"] as? String, let url = URL(string: raw) else { continue }
            do {
                try deleteFile(at: url, root: root, excludingDirectories: excludingDirectories)
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if let firstError { throw firstError }
    }

    private enum StatResult {
        case found(mode_t)
        case missing
        case error(Int32)
    }

    private static func lstatMode(_ path: String) -> StatResult {
        var info = stat()
        if path.withCString({ lstat($0, &info) }) == 0 {
            return .found(info.st_mode & S_IFMT)
        }
        return errno == ENOENT ? .missing : .error(errno)
    }

    private static func resolveSafeTarget(_ url: URL, root: URL) throws -> URL? {
        guard url.isFileURL else { throw AirQuickDownloadsError.invalidURL }
        let rawRootPath = root.standardizedFileURL.path
        let canonicalRoot = root.standardizedFileURL.resolvingSymlinksInPath()
        let canonicalRootPath = canonicalRoot.path
        let standardizedPath = url.standardizedFileURL.path

        let matchingRootPath: String
        if standardizedPath.hasPrefix(canonicalRootPath + "/") {
            matchingRootPath = canonicalRootPath
        } else if standardizedPath.hasPrefix(rawRootPath + "/") {
            matchingRootPath = rawRootPath
        } else {
            throw AirQuickDownloadsError.invalidURL
        }

        let relativePath = String(standardizedPath.dropFirst(matchingRootPath.count + 1))
        let components = relativePath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !components.isEmpty, components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw AirQuickDownloadsError.invalidURL
        }

        switch lstatMode(canonicalRootPath) {
        case .found(let mode):
            guard mode == S_IFDIR else { throw AirQuickDownloadsError.invalidURL }
        case .missing:
            return nil
        case .error(let code):
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }

        var current = canonicalRoot
        for component in components.dropLast() {
            current = current.appendingPathComponent(component, isDirectory: true)
            switch lstatMode(current.path) {
            case .found(let mode):
                guard mode == S_IFDIR else { throw AirQuickDownloadsError.invalidURL }
            case .missing:
                return nil
            case .error(let code):
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
        }

        let target = current.appendingPathComponent(components.last!, isDirectory: false)
        switch lstatMode(target.path) {
        case .found(let mode):
            guard mode == S_IFREG else { throw AirQuickDownloadsError.invalidURL }
            return target
        case .missing:
            return nil
        case .error(let code):
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }

    private static func pruneEmptyDirectories(from start: URL, root: URL, excludingDirectories: Set<String>) {
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
        let prefix = rootPath + "/"
        var current = start.standardizedFileURL.resolvingSymlinksInPath()
        while current.path != rootPath && current.path.hasPrefix(prefix) {
            if excludingDirectories.contains(current.path) { break }
            guard case .found(let mode) = lstatMode(current.path), mode == S_IFDIR else { break }
            if rmdir(current.path) != 0 { break }
            current.deleteLastPathComponent()
        }
    }
}
