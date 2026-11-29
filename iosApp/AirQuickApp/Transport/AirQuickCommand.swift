import Foundation

struct AirQuickCommand: Decodable {
    let action: String
    let id: String?
    let deviceId: String?
    let url: String?
    let urls: [String]?
    let text: String?
    let accept: Bool?
    let direction: String?
    let deviceName: String?
    let mediaSaveDestination: String?

    static func decode(_ json: String) -> AirQuickCommand? {
        guard json.utf8.count <= 5 * 1024 * 1024, let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static func validID(_ id: String?) -> Bool {
        guard let id = id, !id.isEmpty, id.utf8.count <= 128 else { return false }
        return !id.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}
