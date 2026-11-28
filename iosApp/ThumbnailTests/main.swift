import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let video = root.appendingPathComponent("video.mp4")
func decoded(_ encoded: String) -> CGImage? {
    guard let data = Data(base64Encoded: encoded),
          let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}
let imageURL = root.appendingPathComponent("image.jpg")
let context = CGContext(data: nil, width: 800, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(CGColor(red: 0.1, green: 0.6, blue: 0.4, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: 800, height: 400))
let destination = CGImageDestinationCreateWithURL(imageURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImagePropertyOrientation: 6] as CFDictionary)
precondition(CGImageDestinationFinalize(destination))
let original = try Data(contentsOf: imageURL)
let preview = AirQuickThumbnails.first(in: [imageURL], root: root)
let image = decoded(preview)!
precondition(image.width == 128 && image.height == 256, "EXIF rotation must be applied")
precondition(preview.count <= 131072)
let afterPreview = try Data(contentsOf: imageURL)
precondition(afterPreview == original)
let videoPreview = AirQuickThumbnails.first(in: [video], root: root)
let frame = decoded(videoPreview)!
precondition(frame.width == 256 && frame.height == 144)
let corrupt = root.appendingPathComponent("broken.jpg")
try Data("invalid image".utf8).write(to: corrupt)
let corruptVideo = root.appendingPathComponent("broken.mp4")
try Data("invalid movie".utf8).write(to: corruptVideo)
let ordinary = root.appendingPathComponent("ordinary.txt")
try original.write(to: ordinary)
let missing = root.appendingPathComponent("missing.jpg")
let outside = root.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".jpg")
try original.write(to: outside)
defer { try? FileManager.default.removeItem(at: outside) }
let symlink = root.appendingPathComponent("symlink.jpg")
try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: outside)
for url in [corrupt, corruptVideo, ordinary, missing, outside, symlink, URL(string: "https://example.invalid/image.jpg")!] {
    precondition(AirQuickThumbnails.first(in: [url], root: root).isEmpty)
}
precondition(AirQuickThumbnails.first(in: [corrupt, ordinary, imageURL], root: root) == preview)
try FileManager.default.removeItem(at: imageURL)
precondition(decoded(preview) != nil, "Preview survives removal of a Photos-imported original")
print("Image/video thumbnail, orientation, invalid file, boundary and retained-preview tests passed")
