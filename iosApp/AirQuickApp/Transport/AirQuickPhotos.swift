import Foundation
import Darwin
import CryptoKit
import Photos
import UniformTypeIdentifiers
import os

private let photosLog = OSLog(subsystem: "com.yyyywaiwai.AirQuickApp", category: "photos")
private func logPhotos(_ message: String, type: OSLogType = .default) {
    os_log("%{public}@", log: photosLog, type: type, message)
}

struct AirQuickPhotoSaveResult {
    let savedCount: Int
    let failedCount: Int
    let error: String
    let removedURLs: [URL]
    let cleanupFailedCount: Int

    init(savedCount: Int, failedCount: Int, error: String,
         removedURLs: [URL] = [], cleanupFailedCount: Int = 0) {
        self.savedCount = savedCount
        self.failedCount = failedCount
        self.error = error
        self.removedURLs = removedURLs
        self.cleanupFailedCount = cleanupFailedCount
    }
}

enum AirQuickPhotos {
    static func isMedia(_ url: URL) -> Bool { resourceType(url) != nil }

    private static func resourceType(_ url: URL) -> PHAssetResourceType? {
        guard url.isFileURL, let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
        if type.conforms(to: .image) { return .photo }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        return nil
    }

    static func save(_ urls: [URL], completion: @escaping (AirQuickPhotoSaveResult) -> Void) {
        let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Received", isDirectory: true)
        save(urls, root: root, authorize: { reply in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                reply(status == .authorized || status == .limited)
            }
        }, importAsset: { url, reply in
            guard let type = resourceType(url) else { reply(false); return }
            PHPhotoLibrary.shared().performChanges({
                let options = PHAssetResourceCreationOptions()
                // Moving can consume a corrupt original even when Photos reports failure.
                options.shouldMoveFile = false
                options.originalFilename = url.lastPathComponent
                PHAssetCreationRequest.forAsset().addResource(with: type, fileURL: url, options: options)
            }, completionHandler: { success, error in
                let failure = error as NSError?
                logPhotos("AirQuickApp: photo_import success=\(success ? 1 : 0) error_domain=\(safeErrorDomain(failure)) error_code=\(failure?.code ?? 0)",
                          type: success ? .default : .error)
                reply(success)
            })
        }, completion: completion)
    }

    // Keep disk and Photos operations injectable so host tests never access a user's library.
    static func save(_ urls: [URL], root: URL,
                     authorize: (@escaping (Bool) -> Void) -> Void,
                     importAsset: @escaping (URL, @escaping (Bool) -> Void) -> Void,
                     removeItem: ((URL) throws -> Void)? = nil,
                     completion: @escaping (AirQuickPhotoSaveResult) -> Void) {
        let rootPath = root.standardizedFileURL.path
        // File coordination may return /private/var for the same /var container on iOS.
        let canonicalRootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
        let rootInfo = fileInfo(rootPath)
        var seen = Set<URL>()
        let media = urls.filter { isMedia($0) && seen.insert($0.standardizedFileURL).inserted }

        // Check every component without following links, and require the same root inode.
        func safeInfo(_ url: URL) -> FileInfo? {
            let path = url.standardizedFileURL.path
            let matchingRoot = path.hasPrefix(rootPath + "/") ? rootPath : canonicalRootPath
            guard path.hasPrefix(matchingRoot + "/"), let rootInfo,
                  rootInfo.mode == S_IFDIR, let currentRoot = fileInfo(rootPath),
                  currentRoot.mode == S_IFDIR, currentRoot.device == rootInfo.device,
                  currentRoot.inode == rootInfo.inode,
                  let canonicalRoot = fileInfo(canonicalRootPath), canonicalRoot.mode == S_IFDIR,
                  canonicalRoot.device == rootInfo.device, canonicalRoot.inode == rootInfo.inode,
                  let info = fileInfo(path), info.mode == S_IFREG,
                  FileManager.default.isReadableFile(atPath: path) else { return nil }
            var parent = url.standardizedFileURL.deletingLastPathComponent()
            while parent.path != matchingRoot {
                guard parent.path.hasPrefix(matchingRoot + "/"),
                      let parentInfo = fileInfo(parent.path), parentInfo.mode == S_IFDIR else { return nil }
                parent.deleteLastPathComponent()
            }
            return info
        }
        func diagnose(_ stage: String, _ url: URL, _ expected: FileInfo) {
            let safe = safeInfo(url)
            let current = fileInfo(url.standardizedFileURL.path)
            let sameCTime = current?.changedSeconds == expected.changedSeconds &&
                current?.changedNanoseconds == expected.changedNanoseconds
            logPhotos("AirQuickApp: photo_snapshot stage=\(stage) safe=\(safe != nil ? 1 : 0) same_payload=\(current?.samePayload(as: expected) == true ? 1 : 0) same_ctime=\(sameCTime ? 1 : 0)")
        }
        let files = media.compactMap { url -> (URL, FileInfo)? in
            guard let info = safeInfo(url) else {
                logPhotos("AirQuickApp: photo_snapshot stage=preflight_rejected", type: .error)
                return nil
            }
            return (url, info)
        }
        func finish(saved: Int, removed: [URL] = [], cleanupFailed: Int = 0, error: String = "") {
            let failed = media.count - saved
            DispatchQueue.main.async {
                completion(AirQuickPhotoSaveResult(savedCount: saved, failedCount: failed,
                    error: error.isEmpty && failed > 0 ? "photo_save_failed" : error,
                    removedURLs: removed, cleanupFailedCount: cleanupFailed))
            }
        }
        guard !files.isEmpty else { finish(saved: 0); return }
        authorize { allowed in
            guard allowed else { finish(saved: 0, error: "photo_permission_denied"); return }
            // Each asset has its own transaction so one unsupported file does not block the rest.
            func next(_ index: Int, saved: Int, removed: [URL], cleanupFailed: Int) {
                guard index < files.count else {
                    finish(saved: saved, removed: removed, cleanupFailed: cleanupFailed)
                    return
                }
                let (url, original) = files[index]
                guard safeInfo(url) == original else {
                    diagnose("before_snapshot", url, original)
                    next(index + 1, saved: saved, removed: removed, cleanupFailed: cleanupFailed)
                    return
                }
                // A private copy ensures Photos cannot read an intermediate edit of the source.
                DispatchQueue.global(qos: .utility).async {
                    let snapshotDir = FileManager.default.temporaryDirectory
                        .appendingPathComponent("AirQuickPhoto-" + UUID().uuidString, isDirectory: true)
                    let snapshotURL = snapshotDir.appendingPathComponent(url.lastPathComponent)
                    guard mkdir(snapshotDir.path, mode_t(0o700)) == 0 else {
                        logPhotos("AirQuickApp: photo_snapshot stage=mkdir_failed errno=\(errno)", type: .error)
                        DispatchQueue.main.async { next(index + 1, saved: saved, removed: removed, cleanupFailed: cleanupFailed) }
                        return
                    }
                    var baseline: SHA256.Digest?
                    var coordinationError: NSError?
                    var accessorEntered = false
                    NSFileCoordinator().coordinate(readingItemAt: url.standardizedFileURL, options: [], error: &coordinationError) { coordinatedURL in
                        accessorEntered = true
                        guard safeInfo(url) == original, safeInfo(coordinatedURL) == original else {
                            diagnose("read_before_source", url, original)
                            diagnose("read_before_coordinated", coordinatedURL, original)
                            return
                        }
                        guard let digest = fileDigest(coordinatedURL, expected: original, copyTo: snapshotURL) else {
                            logPhotos("AirQuickApp: photo_snapshot stage=copy_or_hash_failed", type: .error)
                            diagnose("copy_or_hash_source", url, original)
                            diagnose("copy_or_hash_coordinated", coordinatedURL, original)
                            return
                        }
                        guard safeInfo(url) == original, safeInfo(coordinatedURL) == original else {
                            diagnose("read_after_source", url, original)
                            diagnose("read_after_coordinated", coordinatedURL, original)
                            return
                        }
                        baseline = digest
                    }
                    if let coordinationError {
                        logPhotos("AirQuickApp: photo_snapshot stage=read_coordination_error error_domain=\(safeErrorDomain(coordinationError)) error_code=\(coordinationError.code)", type: .error)
                        baseline = nil
                    } else if !accessorEntered {
                        logPhotos("AirQuickApp: photo_snapshot stage=read_accessor_not_called", type: .error)
                    }
                    guard let baseline, safeInfo(url) == original else {
                        diagnose("snapshot_not_ready", url, original)
                        try? FileManager.default.removeItem(at: snapshotDir)
                        DispatchQueue.main.async { next(index + 1, saved: saved, removed: removed, cleanupFailed: cleanupFailed) }
                        return
                    }
                    DispatchQueue.main.async {
                        guard safeInfo(url) == original else {
                            diagnose("before_import", url, original)
                            DispatchQueue.global(qos: .utility).async {
                                try? FileManager.default.removeItem(at: snapshotDir)
                                DispatchQueue.main.async { next(index + 1, saved: saved, removed: removed, cleanupFailed: cleanupFailed) }
                            }
                            return
                        }
                        importAsset(snapshotURL) { success in
                            DispatchQueue.global(qos: .utility).async {
                                var deleted = false
                                if success {
                                    // Files can edit Documents in place; coordinate and recheck before removal.
                                    var coordinationError: NSError?
                                    var sourceMatches = false, coordinatedMatches = false
                                    var deletionError = 0
                                    NSFileCoordinator().coordinate(writingItemAt: url.standardizedFileURL, options: .forDeleting, error: &coordinationError) { coordinatedURL in
                                        guard let source = safeInfo(url), let coordinated = safeInfo(coordinatedURL) else { return }
                                        sourceMatches = source.samePayload(as: original)
                                        coordinatedMatches = coordinated.samePayload(as: original)
                                        guard sourceMatches, coordinatedMatches, source == coordinated else { return }
                                        if source != original {
                                            guard let digest = fileDigest(coordinatedURL, expected: coordinated), digest == baseline else { return }
                                        }
                                        guard safeInfo(url) == source, safeInfo(coordinatedURL) == coordinated else { return }
                                        do {
                                            if let removeItem { try removeItem(coordinatedURL) }
                                            else if unlink(coordinatedURL.path) != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                                            deleted = true
                                        } catch { deletionError = (error as NSError).code }
                                    }
                                    if !deleted {
                                        logPhotos("AirQuickApp: photo_cleanup source_matches=\(sourceMatches ? 1 : 0) coordinated_matches=\(coordinatedMatches ? 1 : 0) coordination_error=\(coordinationError?.code ?? 0) delete_error=\(deletionError)", type: .error)
                                    }
                                }
                                do { try FileManager.default.removeItem(at: snapshotDir) }
                                catch { logPhotos("AirQuickApp: photo_snapshot_cleanup_error=\((error as NSError).code)", type: .error) }
                                let didDelete = deleted
                                DispatchQueue.main.async {
                                    next(index + 1, saved: saved + (success ? 1 : 0), removed: didDelete ? removed + [url] : removed,
                                         cleanupFailed: cleanupFailed + (success && !didDelete ? 1 : 0))
                                }
                            }
                        }
                    }
                }
            }
            DispatchQueue.main.async { next(0, saved: 0, removed: [], cleanupFailed: 0) }
        }
    }

    private static func safeErrorDomain(_ error: NSError?) -> String {
        guard let error else { return "none" }
        switch error.domain {
        case "PHPhotosErrorDomain", "NSCocoaErrorDomain", "NSPOSIXErrorDomain", "NSOSStatusErrorDomain", "NSFileProviderErrorDomain":
            return error.domain
        default: return "other"
        }
    }

    private struct FileInfo: Equatable {
        let device: dev_t
        let inode: ino_t
        let mode: mode_t
        let size: off_t
        let modifiedSeconds: Int64
        let modifiedNanoseconds: Int64
        let changedSeconds: Int64
        let changedNanoseconds: Int64

        func samePayload(as other: FileInfo) -> Bool {
            device == other.device && inode == other.inode && mode == other.mode && size == other.size &&
                modifiedSeconds == other.modifiedSeconds && modifiedNanoseconds == other.modifiedNanoseconds
        }
    }

    private static func fileDigest(_ url: URL, expected: FileInfo, copyTo destination: URL? = nil) -> SHA256.Digest? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        let copyFD: Int32
        if let destination {
            copyFD = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
            guard copyFD >= 0 else { return nil }
        } else { copyFD = -1 }
        defer { if copyFD >= 0 { close(copyFD) } }
        guard expected.size >= 0, fileInfo(fd) == expected else { return nil }
        var hasher = SHA256()
        var remaining = expected.size
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while remaining > 0 {
            let limit = Int(min(remaining, off_t(buffer.count)))
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, limit) }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            guard count > 0 else { return nil }
            if copyFD >= 0 {
                var offset = 0
                while offset < count {
                    let written = buffer.withUnsafeBytes { write(copyFD, $0.baseAddress!.advanced(by: offset), count - offset) }
                    if written < 0 && errno == EINTR { continue }
                    guard written > 0 else { return nil }
                    offset += written
                }
            }
            hasher.update(data: Data(buffer[..<count]))
            remaining -= off_t(count)
        }
        // Do not chase a concurrently growing file beyond the captured size.
        while true {
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, 1) }
            if count < 0 && errno == EINTR { continue }
            guard count == 0 else { return nil }
            break
        }
        guard fileInfo(fd) == expected else { return nil }
        if copyFD >= 0 {
            guard let snapshotInfo = fileInfo(copyFD), snapshotInfo.mode == S_IFREG,
                  snapshotInfo.size == expected.size else { return nil }
        }
        return hasher.finalize()
    }

    private static func fileInfo(_ fd: Int32) -> FileInfo? {
        var info = stat()
        guard fstat(fd, &info) == 0 else { return nil }
        return fileInfo(info)
    }

    private static func fileInfo(_ path: String) -> FileInfo? {
        var info = stat()
        guard path.withCString({ lstat($0, &info) }) == 0 else { return nil }
        return fileInfo(info)
    }

    private static func fileInfo(_ info: stat) -> FileInfo {
        return FileInfo(device: info.st_dev, inode: info.st_ino, mode: info.st_mode & S_IFMT,
                        size: info.st_size, modifiedSeconds: Int64(info.st_mtimespec.tv_sec),
                        modifiedNanoseconds: Int64(info.st_mtimespec.tv_nsec),
                        changedSeconds: Int64(info.st_ctimespec.tv_sec),
                        changedNanoseconds: Int64(info.st_ctimespec.tv_nsec))
    }
}
