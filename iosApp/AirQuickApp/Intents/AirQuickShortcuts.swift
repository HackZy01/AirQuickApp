import AppIntents

struct AirQuickShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenAirQuickScreenIntent(screen: .receive),
            phrases: [
                "Receive files with \(.applicationName)",
                "Open \(.applicationName) receive screen",
            ],
            shortTitle: "Receive",
            systemImageName: "square.and.arrow.down"
        )
        AppShortcut(
            intent: OpenAirQuickScreenIntent(screen: .send),
            phrases: [
                "Send files with \(.applicationName)",
                "Open \(.applicationName) send screen",
            ],
            shortTitle: "Send",
            systemImageName: "square.and.arrow.up"
        )
    }
}
