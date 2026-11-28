package com.yyyywaiwai.airquick

import androidx.compose.ui.window.ComposeUIViewController

fun MainViewController(bridge: AppBridge) = ComposeUIViewController { AirQuickApp(bridge) }

fun ShareViewController(bridge: AppBridge, onClose: () -> Unit) = ComposeUIViewController {
    AirQuickShareScreen(bridge, onClose)
}
