import Foundation
import UniformTypeIdentifiers

/// A selection is published only after every source has a validated sandbox copy.
final class AirQuickSelection {
    private let directory: URL
    private let expectedCount: Int
    private var files: [[String: Any]] = []
    private var total: Int64 = 0
    private var completed = false

    init(count: Int, documents: URL? = nil) throws {
        guard (1...1024).contains(count) else { throw Self.invalid("file_count_limit") }
        expectedCount = count
        let root = try documents ?? FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        directory = root.appendingPathComponent("Outgoing", isDirectory: true).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit { if !completed { discard() } }

    private func discard() { try? FileManager.default.removeItem(at: directory) }

    func append(_ url: URL, suggestedName: String? = nil) throws {
        let manager = FileManager.default
        let limit: Int64 = 4 * 1024 * 1024 * 1024
        let reserve: Int64 = 64 * 1024 * 1024
        guard url.isFileURL, files.count < expectedCount else { throw Self.invalid("file_count_limit") }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize, size >= 0,
              Int64(size) <= limit - total else { throw Self.invalid("file_size_limit") }
        guard let available = try directory.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity,
              Int64(available) >= Int64(size) + reserve else { throw Self.invalid("not_enough_space") }
        let fileDirectory = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: fileDirectory, withIntermediateDirectories: true)
        var name = url.lastPathComponent
        if let suggestedName, !suggestedName.isEmpty, suggestedName != ".", suggestedName != "..",
           !suggestedName.contains("/"), !suggestedName.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
            name = suggestedName
            // The representation's extension wins if Photos supplied a different format.
            if !url.pathExtension.isEmpty && (name as NSString).pathExtension.lowercased() != url.pathExtension.lowercased() {
                if let suggestedType = UTType(filenameExtension: (name as NSString).pathExtension),
                   suggestedType.conforms(to: .image) || suggestedType.conforms(to: .movie) || suggestedType.conforms(to: .video) {
                    name = (name as NSString).deletingPathExtension
                }
                name += "." + url.pathExtension
            }
        }
        let destination = fileDirectory.appendingPathComponent(name)
        try manager.copyItem(at: url, to: destination)
        #if os(iOS)
        // Keep a selected file readable if the user locks the device during transfer.
        try manager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: destination.path)
        #endif
        guard try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize == size else { throw Self.invalid("file_changed") }
        total += Int64(size)
        files.append(["name": destination.lastPathComponent, "url": destination.absoluteString, "size": size])
    }

    func finish() throws -> [[String: Any]] {
        guard files.count == expectedCount else { throw Self.invalid("file_count_limit") }
        completed = true
        return files
    }

    static func copy(_ urls: [URL], documents: URL? = nil) throws -> [[String: Any]] {
        let selection = try AirQuickSelection(count: urls.count, documents: documents)
        for url in urls { try selection.append(url) }
        return try selection.finish()
    }

    private static func invalid(_ key: String) -> NSError {
        NSError(domain: "AirQuickApp", code: 1, userInfo: [NSLocalizedDescriptionKey: NSLocalizedString(key, comment: "")])
    }

    static func cleanupOutgoing(documents: URL? = nil) {
        guard let root = try? documents ?? FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: false) else { return }
        try? FileManager.default.removeItem(at: root.appendingPathComponent("Outgoing", isDirectory: true))
    }

    static func filterSupportedAttachments(_ providers: [NSItemProvider]) -> [NSItemProvider] {
        providers.filter { isSupportedShareAttachment($0) }
    }

    private static func isSupportedShareAttachment(_ provider: NSItemProvider) -> Bool {
        provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
            || preferredFileRepresentationType(for: provider, includeText: false) != nil
    }

    static func loadPhotos(_ providers: [NSItemProvider], documents: URL? = nil, completion: @escaping (Result<[[String: Any]], Error>) -> Void) {
        loadProviders(providers, documents: documents, sharedItems: false, completion: completion)
    }

    static func loadSharedItems(_ providers: [NSItemProvider], documents: URL? = nil, completion: @escaping (Result<[[String: Any]], Error>) -> Void) {
        loadProviders(providers, documents: documents, sharedItems: true, completion: completion)
    }

    private static func loadProviders(_ providers: [NSItemProvider], documents: URL?, sharedItems: Bool,
                                      completion: @escaping (Result<[[String: Any]], Error>) -> Void) {
        do {
            let selection = try AirQuickSelection(count: providers.count, documents: documents)
            loadNext(providers[...], into: selection, sharedItems: sharedItems, completion: completion)
        } catch { completion(.failure(error)) }
    }

    private static func loadNext(_ providers: ArraySlice<NSItemProvider>, into selection: AirQuickSelection, sharedItems: Bool,
                                 completion: @escaping (Result<[[String: Any]], Error>) -> Void) {
        guard let provider = providers.first else {
            do { completion(.success(try selection.finish())) }
            catch { selection.discard(); completion(.failure(error)) }
            return
        }
        let advance = {
            DispatchQueue.global(qos: .userInitiated).async {
                loadNext(providers.dropFirst(), into: selection, sharedItems: sharedItems, completion: completion)
            }
        }
        if sharedItems && provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, error in
                if let url, url.isFileURL {
                    do {
                        try selection.append(url, suggestedName: provider.suggestedName)
                        advance()
                        return
                    } catch {
                        if let fallbackType = preferredFileRepresentationType(for: provider, includeText: true) {
                            loadRepresentation(provider, typeIdentifier: fallbackType, into: selection, onSuccess: advance, onFailure: completion)
                            return
                        }
                        selection.discard()
                        completion(.failure(error))
                        return
                    }
                }
                if let fallbackType = preferredFileRepresentationType(for: provider, includeText: true) {
                    loadRepresentation(provider, typeIdentifier: fallbackType, into: selection, onSuccess: advance, onFailure: completion)
                    return
                }
                selection.discard()
                completion(.failure(error ?? invalid("file_read_failed")))
            }
            return
        }
        let identifier = sharedItems
            ? preferredFileRepresentationType(for: provider, includeText: false)
            : preferredMediaType(for: provider)
        guard let identifier else { selection.discard(); completion(.failure(invalid("file_read_failed"))); return }
        loadRepresentation(provider, typeIdentifier: identifier, into: selection, onSuccess: advance, onFailure: completion)
    }

    private static func loadRepresentation(_ provider: NSItemProvider, typeIdentifier: String, into selection: AirQuickSelection,
                                           onSuccess: @escaping () -> Void, onFailure: @escaping (Result<[[String: Any]], Error>) -> Void) {
        provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
            do {
                if let error { throw error }
                guard let url else { throw invalid("file_read_failed") }
                // Provider URLs expire when this callback returns; copy synchronously here.
                try selection.append(url, suggestedName: provider.suggestedName)
                onSuccess()
            } catch { selection.discard(); onFailure(.failure(error)) }
        }
    }

    private static func preferredMediaType(for provider: NSItemProvider) -> String? {
        provider.registeredTypeIdentifiers.first { identifier in
            guard let type = UTType(identifier) else { return false }
            return type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .video)
        }
    }

    private static func preferredFileRepresentationType(for provider: NSItemProvider, includeText: Bool) -> String? {
        if let media = provider.registeredTypeIdentifiers.first(where: { identifier in
            guard let type = UTType(identifier) else { return false }
            return type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .video) || type.conforms(to: .audio)
        }) {
            return media
        }
        return provider.registeredTypeIdentifiers.first { identifier in
            guard let type = UTType(identifier) else { return false }
            if type.conforms(to: .url) || type == .fileURL { return false }
            if !includeText && type.conforms(to: .text) { return false }
            return includeText ? (type.conforms(to: .data) || type.conforms(to: .text)) : type.conforms(to: .data)
        }
    }
}
