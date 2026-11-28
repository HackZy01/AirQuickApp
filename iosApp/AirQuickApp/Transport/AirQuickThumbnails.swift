import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// A single representative preview, kept in memory rather than in the user's library.
enum AirQuickThumbnails {
    private static let queue = DispatchQueue(label: "AirQuickApp.thumbnails", qos: .userInitiated)

    static func load(_ urls: [URL], completion: @escaping (String) -> Void) {
        queue.async {
            let thumbnail = first(in: urls)
            DispatchQueue.main.async { completion(thumbnail) }
        }
    }

    // Call off the main thread. Only sandboxed originals are decoded, never remote URLs.
    static func first(in urls: [URL], root: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]) -> String {
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        for url in urls {
            let preview: String? = autoreleasepool {
                guard url.isFileURL,
                      url.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(rootPath),
                      let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      values.isRegularFile == true, values.isSymbolicLink != true,
                      let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
                let image: CGImage?
                if type.conforms(to: .image) {
                    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                          let width = properties[kCGImagePropertyPixelWidth] as? Int,
                          let height = properties[kCGImagePropertyPixelHeight] as? Int,
                          width > 0, height > 0, width <= 100_000_000 / height else { return nil }
                    image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 256,
                        kCGImageSourceShouldCacheImmediately: true,
                    ] as CFDictionary)
                } else if type.conforms(to: .movie) || type.conforms(to: .video) {
                    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                    generator.appliesPreferredTrackTransform = true
                    generator.maximumSize = CGSize(width: 256, height: 256)
                    image = try? generator.copyCGImage(at: .zero, actualTime: nil)
                } else { return nil }
                guard let image, image.width <= 256, image.height <= 256 else { return nil }
                let data = NSMutableData()
                guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
                CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
                guard CGImageDestinationFinalize(destination), data.length <= 96 * 1024 else { return nil }
                return (data as Data).base64EncodedString()
            }
            if let preview { return preview }
        }
        return ""
    }
}
