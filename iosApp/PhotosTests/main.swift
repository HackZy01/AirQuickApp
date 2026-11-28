import Foundation
import Darwin

func check(_ value: @autoclosure () -> Bool, line: Int = #line) {
    precondition(value(), "line \(line)")
}

let manager = FileManager.default
let workspace = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
let root = workspace.appendingPathComponent("Received", isDirectory: true)
let destination = root.appendingPathComponent("transfer", isDirectory: true)
try manager.createDirectory(at: destination, withIntermediateDirectories: true)
defer { try? manager.removeItem(at: workspace) }

func file(_ name: String, parent: URL = destination) throws -> URL {
    let url = parent.appendingPathComponent(name)
    try Data("fixture".utf8).write(to: url)
    return url
}

let photo = try file("photo.JPG")
let video = try file("video.mp4")
let invalidPhoto = try file("unsupported.heic")
let document = try file("document.pdf")
let outside = try file("outside.jpg", parent: workspace)
let sibling = workspace.appendingPathComponent("Received-other", isDirectory: true)
try manager.createDirectory(at: sibling, withIntermediateDirectories: true)
let siblingFile = try file("sibling.jpg", parent: sibling)
let missing = destination.appendingPathComponent("missing.jpg")
let directory = destination.appendingPathComponent("directory.jpg", isDirectory: true)
try manager.createDirectory(at: directory, withIntermediateDirectories: true)
let link = destination.appendingPathComponent("link.jpg")
try manager.createSymbolicLink(at: link, withDestinationURL: photo)
let outsideLink = destination.appendingPathComponent("outside-link.jpg")
try manager.createSymbolicLink(at: outsideLink, withDestinationURL: outside)
let linkedDirectory = root.appendingPathComponent("linked-directory")
try manager.createSymbolicLink(at: linkedDirectory, withDestinationURL: sibling)
let insideLinkedDirectory = root.appendingPathComponent("inside-linked-directory")
try manager.createSymbolicLink(at: insideLinkedDirectory, withDestinationURL: destination)
let linkedRoot = workspace.appendingPathComponent("linked-root")
try manager.createSymbolicLink(at: linkedRoot, withDestinationURL: root)
let remote = URL(string: "https://example.invalid/photo.jpg")!

for ext in ["jpg", "JPEG", "png", "heic", "gif", "mov", "mp4", "m4v"] {
    check(AirQuickPhotos.isMedia(destination.appendingPathComponent("test.\(ext)")))
}
for ext in ["txt", "pdf", "mp3", "zip", ""] {
    check(!AirQuickPhotos.isMedia(destination.appendingPathComponent("test.\(ext)")))
}
check(!AirQuickPhotos.isMedia(remote))

var authorizationCount = 0
var imported: [URL] = []
var currentSnapshotURL: URL?
var snapshots: [URL] = []
func save(_ urls: [URL], root: URL = root, allow: Bool = true, reject: Set<URL> = [], callbackOnWorker: Bool = false,
          beforeReply: ((URL) -> Void)? = nil, beforeAuthorization: (() -> Void)? = nil,
          removeItem: ((URL) throws -> Void)? = nil) -> AirQuickPhotoSaveResult {
    authorizationCount = 0
    imported = []
    snapshots = []
    currentSnapshotURL = nil
    var result: AirQuickPhotoSaveResult?
    AirQuickPhotos.save(urls, root: root, authorize: { reply in
        authorizationCount += 1
        beforeAuthorization?()
        if callbackOnWorker { DispatchQueue.global().async { reply(allow) } }
        else { reply(allow) }
    }, importAsset: { snapshot, reply in
        check(Thread.isMainThread)
        guard let source = urls.first(where: { $0.isFileURL && $0.lastPathComponent == snapshot.lastPathComponent }) else {
            preconditionFailure("missing fixture source")
        }
        check(snapshot != source && snapshot.deletingLastPathComponent() != source.deletingLastPathComponent())
        var sourceStat = stat(), snapshotStat = stat()
        check(source.path.withCString { lstat($0, &sourceStat) } == 0)
        check(snapshot.path.withCString { lstat($0, &snapshotStat) } == 0)
        check(sourceStat.st_ino != snapshotStat.st_ino && snapshotStat.st_nlink == 1)
        check((snapshotStat.st_mode & 0o077) == 0)
        imported.append(source)
        snapshots.append(snapshot)
        currentSnapshotURL = snapshot
        beforeReply?(source)
        if callbackOnWorker { DispatchQueue.global().async { reply(!reject.contains(source)) } }
        else { reply(!reject.contains(source)) }
    }, removeItem: removeItem, completion: { value in
        check(Thread.isMainThread)
        check(result == nil)
        result = value
    })
    let deadline = Date().addingTimeInterval(5)
    while result == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    guard let result else { preconditionFailure("Photos fixture timed out") }
    for snapshot in snapshots {
        check(!manager.fileExists(atPath: snapshot.path))
        check(!manager.fileExists(atPath: snapshot.deletingLastPathComponent().path))
    }
    return result
}

let none = save([document, remote])
check(none.savedCount == 0 && none.failedCount == 0 && none.error.isEmpty)
check(authorizationCount == 0 && imported.isEmpty)

let invalid = save([outside, siblingFile, missing, directory, link, outsideLink, linkedDirectory.appendingPathComponent("sibling.jpg"), insideLinkedDirectory.appendingPathComponent("photo.JPG")])
check(invalid.savedCount == 0 && invalid.failedCount == 8 && invalid.error == "photo_save_failed")
check(authorizationCount == 0 && imported.isEmpty)

let invalidRoot = save([photo], root: linkedRoot)
check(invalidRoot.savedCount == 0 && invalidRoot.failedCount == 1 && invalidRoot.error == "photo_save_failed")
check(authorizationCount == 0 && imported.isEmpty)

let denied = save([photo, video, document], allow: false)
check(denied.savedCount == 0 && denied.failedCount == 2 && denied.error == "photo_permission_denied")
check(authorizationCount == 1 && imported.isEmpty)

let saved = save([photo, video, photo, document], callbackOnWorker: true)
check(saved.savedCount == 2 && saved.failedCount == 0 && saved.error.isEmpty)
check(saved.removedURLs == [photo, video] && saved.cleanupFailedCount == 0)
check(authorizationCount == 1 && imported == [photo, video])
check(!manager.fileExists(atPath: photo.path) && !manager.fileExists(atPath: video.path))
check(manager.fileExists(atPath: document.path))
_ = try file("photo.JPG"); _ = try file("video.mp4")

let partial = save([photo, invalidPhoto, video, outside, document], reject: [invalidPhoto], callbackOnWorker: true)
check(partial.savedCount == 2 && partial.failedCount == 2 && partial.error == "photo_save_failed")
check(partial.removedURLs == [photo, video] && partial.cleanupFailedCount == 0)
check(imported == [photo, invalidPhoto, video])
check(!manager.fileExists(atPath: photo.path) && !manager.fileExists(atPath: video.path))
check(manager.fileExists(atPath: invalidPhoto.path) && manager.fileExists(atPath: document.path))
_ = try file("photo.JPG"); _ = try file("video.mp4")

let failed = save([photo, video], reject: [photo, video])
check(failed.savedCount == 0 && failed.failedCount == 2 && failed.error == "photo_save_failed")
check(failed.removedURLs.isEmpty && failed.cleanupFailedCount == 0)
for url in [photo, video, invalidPhoto, document, outside] {
    let contents = try Data(contentsOf: url)
    check(contents == Data("fixture".utf8))
}

enum RemoveError: Error { case denied }
let cleanup = save([photo], removeItem: { _ in
    check(!Thread.isMainThread)
    throw RemoveError.denied
})
check(cleanup.savedCount == 1 && cleanup.failedCount == 0 && cleanup.error.isEmpty)
check(cleanup.removedURLs.isEmpty && cleanup.cleanupFailedCount == 1)
check((try? Data(contentsOf: photo)) == Data("fixture".utf8))

// PhotoKit can update ctime without changing the resource bytes; that is safe to clean up.
func statInfo(_ url: URL) -> stat {
    var value = stat()
    precondition(url.path.withCString { lstat($0, &value) } == 0)
    return value
}
func sameTime(_ a: timespec, _ b: timespec) -> Bool { a.tv_sec == b.tv_sec && a.tv_nsec == b.tv_nsec }
let empty = try file("empty.png")
try Data().write(to: empty)
let emptyResult = save([empty])
check(emptyResult.savedCount == 1 && emptyResult.cleanupFailedCount == 0 && emptyResult.removedURLs == [empty])
check(!manager.fileExists(atPath: empty.path))
let metadataOnly = try file("metadata-only.png")
let metadataBefore = statInfo(metadataOnly)
let metadataResult = save([metadataOnly], beforeReply: { url in
    usleep(1_000)
    check(url.path.withCString { chmod($0, 0o600) } == 0)
    let after = statInfo(url)
    check(after.st_ino == metadataBefore.st_ino && after.st_size == metadataBefore.st_size)
    check(sameTime(after.st_mtimespec, metadataBefore.st_mtimespec))
    check(!sameTime(after.st_ctimespec, metadataBefore.st_ctimespec))
})
check(metadataResult.savedCount == 1 && metadataResult.failedCount == 0 && metadataResult.cleanupFailedCount == 0)
check(metadataResult.removedURLs == [metadataOnly] && !manager.fileExists(atPath: metadataOnly.path))

// Restore mtime after a same-size edit across the 64 KiB chunk boundary: ctime triggers a hash mismatch.
let editedRestored = try file("edited-restored.png")
let originalPayload = Data(repeating: 0x31, count: 2 * 64 * 1024 + 17)
try originalPayload.write(to: editedRestored)
let editBefore = statInfo(editedRestored)
let editResult = save([editedRestored], beforeReply: { url in
    usleep(1_000)
    let fd = open(url.path, O_WRONLY)
    check(fd >= 0)
    check(lseek(fd, off_t(originalPayload.count - 1), SEEK_SET) == off_t(originalPayload.count - 1))
    var byte: UInt8 = 0x32
    check(withUnsafePointer(to: &byte) { write(fd, $0, 1) } == 1)
    var times = [editBefore.st_atimespec, editBefore.st_mtimespec]
    check(times.withUnsafeMutableBufferPointer { futimens(fd, $0.baseAddress) } == 0)
    check(close(fd) == 0)
    let after = statInfo(url)
    check(after.st_ino == editBefore.st_ino && after.st_size == editBefore.st_size)
    check(sameTime(after.st_mtimespec, editBefore.st_mtimespec))
    check(!sameTime(after.st_ctimespec, editBefore.st_ctimespec))
})
check(editResult.savedCount == 1 && editResult.failedCount == 0 && editResult.cleanupFailedCount == 1)
check(editResult.removedURLs.isEmpty && manager.fileExists(atPath: editedRestored.path))
check((try? Data(contentsOf: editedRestored))?.last == 0x32)

// Photos reads the fixed snapshot even if the source briefly changes and is undone.
let editedThenUndone = try file("edit-undo.png")
let undoBefore = statInfo(editedThenUndone)
var bytesSeenByPhotos: Data?
let undoResult = save([editedThenUndone], beforeReply: { url in
    let fd = open(url.path, O_WRONLY)
    check(fd >= 0)
    let intermediate = Array("mutated".utf8)
    check(intermediate.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } == intermediate.count)
    bytesSeenByPhotos = currentSnapshotURL.flatMap { try? Data(contentsOf: $0) }
    check(lseek(fd, 0, SEEK_SET) == 0)
    let restored = Array("fixture".utf8)
    check(restored.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } == restored.count)
    var times = [undoBefore.st_atimespec, undoBefore.st_mtimespec]
    check(times.withUnsafeMutableBufferPointer { futimens(fd, $0.baseAddress) } == 0)
    check(close(fd) == 0)
})
check(bytesSeenByPhotos == Data("fixture".utf8))
check(undoResult.savedCount == 1 && undoResult.cleanupFailedCount == 0 && undoResult.removedURLs == [editedThenUndone])
check(!manager.fileExists(atPath: editedThenUndone.path))

let modified = try file("modified.png")
let modifiedResult = save([modified], beforeReply: { url in try! Data("mutated".utf8).write(to: url) })
check(modifiedResult.savedCount == 1 && modifiedResult.failedCount == 0 && modifiedResult.cleanupFailedCount == 1)
check(modifiedResult.removedURLs.isEmpty && (try? Data(contentsOf: modified)) == Data("mutated".utf8))

let replaced = try file("replaced.jpg")
let preserved = destination.appendingPathComponent("preserved.jpg")
let replacedResult = save([replaced], beforeReply: { url in
    try! manager.moveItem(at: url, to: preserved)
    try! Data("replacement".utf8).write(to: url)
})
check(replacedResult.savedCount == 1 && replacedResult.cleanupFailedCount == 1 && replacedResult.removedURLs.isEmpty)
check((try? Data(contentsOf: replaced)) == Data("replacement".utf8))
check((try? Data(contentsOf: preserved)) == Data("fixture".utf8))

let fileSwap = try file("file-swap.jpg")
let fileSwapPreserved = destination.appendingPathComponent("file-swap-preserved.jpg")
let swapped = save([fileSwap], beforeReply: { url in
    try! manager.moveItem(at: url, to: fileSwapPreserved)
    try! manager.createSymbolicLink(at: url, withDestinationURL: outside)
})
check(swapped.savedCount == 1 && swapped.cleanupFailedCount == 1 && swapped.removedURLs.isEmpty)
check((try? Data(contentsOf: fileSwapPreserved)) == Data("fixture".utf8))
check((try? Data(contentsOf: outside)) == Data("fixture".utf8))
check((try? manager.destinationOfSymbolicLink(atPath: fileSwap.path)) != nil)

let preImport = try file("pre-import.jpg")
let beforeImport = save([preImport], beforeAuthorization: { try! Data("changed before import".utf8).write(to: preImport) })
check(beforeImport.savedCount == 0 && beforeImport.failedCount == 1 && beforeImport.error == "photo_save_failed")
check(beforeImport.removedURLs.isEmpty && beforeImport.cleanupFailedCount == 0 && imported.isEmpty)
check((try? Data(contentsOf: preImport)) == Data("changed before import".utf8))

let targetDir = root.appendingPathComponent("race-dir", isDirectory: true)
try manager.createDirectory(at: targetDir, withIntermediateDirectories: true)
let racePhoto = try file("race.jpg", parent: targetDir)
let movedDir = root.appendingPathComponent("race-dir-preserved", isDirectory: true)
let foreignDir = workspace.appendingPathComponent("foreign", isDirectory: true)
try manager.createDirectory(at: foreignDir, withIntermediateDirectories: true)
let foreignPhoto = try file("race.jpg", parent: foreignDir)
let raced = save([racePhoto], beforeReply: { _ in
    try! manager.moveItem(at: targetDir, to: movedDir)
    try! manager.createSymbolicLink(at: targetDir, withDestinationURL: foreignDir)
})
check(raced.savedCount == 1 && raced.cleanupFailedCount == 1 && raced.removedURLs.isEmpty)
check((try? Data(contentsOf: movedDir.appendingPathComponent("race.jpg"))) == Data("fixture".utf8))
check((try? Data(contentsOf: foreignPhoto)) == Data("fixture".utf8))

let rootSwap = workspace.appendingPathComponent("root-swap", isDirectory: true)
try manager.createDirectory(at: rootSwap, withIntermediateDirectories: true)
let rootSwapPhoto = try file("root.jpg", parent: rootSwap)
let rootPreserved = workspace.appendingPathComponent("root-preserved", isDirectory: true)
let rootForeign = workspace.appendingPathComponent("root-foreign", isDirectory: true)
try manager.createDirectory(at: rootForeign, withIntermediateDirectories: true)
let rootForeignPhoto = try file("root.jpg", parent: rootForeign)
let rootRaced = save([rootSwapPhoto], root: rootSwap, beforeReply: { _ in
    try! manager.moveItem(at: rootSwap, to: rootPreserved)
    try! manager.createSymbolicLink(at: rootSwap, withDestinationURL: rootForeign)
})
check(rootRaced.savedCount == 1 && rootRaced.cleanupFailedCount == 1 && rootRaced.removedURLs.isEmpty)
check((try? Data(contentsOf: rootPreserved.appendingPathComponent("root.jpg"))) == Data("fixture".utf8))
check((try? Data(contentsOf: rootForeignPhoto)) == Data("fixture".utf8))

check(denied.removedURLs.isEmpty && denied.cleanupFailedCount == 0)
check(invalid.removedURLs.isEmpty && invalid.cleanupFailedCount == 0)
// iOS file coordination can canonicalize a legal alias above Received, not within it.
let realParent = workspace.appendingPathComponent("real-parent", isDirectory: true)
let realRoot = realParent.appendingPathComponent("Received", isDirectory: true)
try manager.createDirectory(at: realRoot, withIntermediateDirectories: true)
let aliasParent = workspace.appendingPathComponent("alias-parent", isDirectory: true)
try manager.createSymbolicLink(at: aliasParent, withDestinationURL: realParent)
let aliasRoot = aliasParent.appendingPathComponent("Received", isDirectory: true)
let canonicalPhoto = try file("canonical.png", parent: realRoot).resolvingSymlinksInPath()
let canonicalResult = save([canonicalPhoto], root: aliasRoot)
check(canonicalResult.savedCount == 1 && canonicalResult.cleanupFailedCount == 0)
check(canonicalResult.removedURLs == [canonicalPhoto] && !manager.fileExists(atPath: canonicalPhoto.path))
let aliasedPhoto = try file("aliased.png", parent: aliasRoot)
let aliasedResult = save([aliasedPhoto], root: aliasRoot)
check(aliasedResult.savedCount == 1 && aliasedResult.cleanupFailedCount == 0)
check(aliasedResult.removedURLs == [aliasedPhoto] && !manager.fileExists(atPath: aliasedPhoto.path))
print("AirQuickPhotos tests passed (classification, boundaries, permission, success-only cleanup, mutation, substitution, failed deletion, main queue)")
