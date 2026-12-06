import AppIntents
import SwiftUI
import WidgetKit

@main
struct AirQuickControlsBundle: WidgetBundle {
    var body: some Widget {
        OpenReceiveControl()
        OpenSendControl()
    }
}

struct OpenReceiveControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.yyyywaiwai.AirQuickApp.Controls.OpenReceive") {
            ControlWidgetButton(action: OpenAirQuickScreenIntent(screen: .receive)) {
                Label("Receive", systemImage: "square.and.arrow.down")
            }
        }
        .displayName("Receive with AirQuickApp")
        .description("Opens AirQuickApp ready to receive files.")
    }
}

struct OpenSendControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.yyyywaiwai.AirQuickApp.Controls.OpenSend") {
            ControlWidgetButton(action: OpenAirQuickScreenIntent(screen: .send)) {
                Label("Send", systemImage: "square.and.arrow.up")
            }
        }
        .displayName("Send with AirQuickApp")
        .description("Opens AirQuickApp on the Send screen.")
    }
}
