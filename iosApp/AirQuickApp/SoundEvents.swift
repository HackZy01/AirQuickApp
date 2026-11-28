import Foundation

struct SoundEvents {
    private var transferStates: [String: String] = [:]

    mutating func sound(for json: String) -> String? {
        guard let data = json.data(using: .utf8),
              let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = event["type"] as? String else { return nil }
        if type == "error" { return "failure" }
        guard type == "transfer", let id = event["id"] as? String,
              let direction = event["direction"] as? String,
              let state = event["state"] as? String else { return nil }
        let key = direction + ":" + id
        guard transferStates[key] != state else { return nil }
        transferStates[key] = state
        switch (direction, state) {
        case ("incoming", "consent"): return "receive_consent"
        case ("incoming", "finished"): return "receive_success"
        case ("outgoing", "finished"): return "send_success"
        case (_, "failed"): return "failure"
        default: return nil
        }
    }
}
