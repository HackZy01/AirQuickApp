import AppIntents

// Compiled into both the app and the controls extension: a control's OpenIntent must exist in
// both targets so the system can bring the app forward and run perform() in the app process.

enum AirQuickScreen: String, AppEnum {
    case receive
    case send

    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Screen"))
    static let caseDisplayRepresentations: [AirQuickScreen: DisplayRepresentation] = [
        .receive: DisplayRepresentation(title: LocalizedStringResource("Receive"), image: .init(systemName: "square.and.arrow.down")),
        .send: DisplayRepresentation(title: LocalizedStringResource("Send"), image: .init(systemName: "square.and.arrow.up")),
    ]
}

struct OpenAirQuickScreenIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open AirQuickApp Screen"
    static let description = IntentDescription(LocalizedStringResource("Opens AirQuickApp on the Receive or Send screen."))

    @Parameter(title: LocalizedStringResource("Screen"), default: .receive)
    var target: AirQuickScreen

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$target) screen")
    }

    init() {}

    init(screen: AirQuickScreen) {
        target = screen
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !AIRQUICK_CONTROLS_EXTENSION
        AirQuickNavigation.shared.open(target)
        #endif
        return .result()
    }
}
