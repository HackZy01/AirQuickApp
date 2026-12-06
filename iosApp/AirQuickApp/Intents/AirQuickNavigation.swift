import Foundation

/// Hands screen requests from App Intents to the Compose UI. An intent can run before the UI
/// exists (cold launch from Control Center), so the latest request is held until a handler attaches.
@MainActor
final class AirQuickNavigation {
    static let shared = AirQuickNavigation()

    private var pending: AirQuickScreen?
    private var handler: ((AirQuickScreen) -> Void)?

    func open(_ screen: AirQuickScreen) {
        if let handler { handler(screen) } else { pending = screen }
    }

    func attach(_ handler: @escaping (AirQuickScreen) -> Void) {
        self.handler = handler
        if let screen = pending {
            pending = nil
            handler(screen)
        }
    }

    static func eventJSON(_ screen: AirQuickScreen) -> String {
        #"{"type":"navigate","screen":""# + screen.rawValue + #""}"#
    }
}
