package com.yyyywaiwai.airquick

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.unit.Density
import java.io.File
import java.util.Locale
import kotlin.test.*

class GuideTest {
    private lateinit var originalLocale: Locale
    @BeforeTest fun rememberLocale() { originalLocale = Locale.getDefault() }
    @AfterTest fun restoreLocale() { Locale.setDefault(originalLocale) }

    @Test fun onboardingDefersTransportUntilGetStartedAndHelpShowsSections() {
        for ((tag, labels) in mapOf(
            "en" to listOf("How AirQuickApp works", "Sending from the share sheet", "Get started", "Receive", "Help", "How it works", "Requirements", "Limitations", "OK"),
            "ja" to listOf("AirQuickApp のしくみ", "共有シートからの送信", "はじめる", "受信", "ヘルプ", "転送のしくみ", "必要な環境", "制限事項", "OK"),
            "zh-Hans" to listOf("AirQuickApp 的工作原理", "从共享表单发送", "开始使用", "接收", "帮助", "工作原理", "使用条件", "限制", "确定"),
        )) {
            Locale.setDefault(Locale.forLanguageTag(tag))
            val visibilityLabel = when (tag) {
                "ja" -> "「すべての人」"
                "zh-Hans" -> "所有人（10 分钟内）"
                else -> "Everyone for 10 minutes"
            }
            for ((width, height) in listOf(375 to 667, 390 to 844, 820 to 1180)) {
                val bridge = AppBridge(initialDeviceType = if (width == 820) 2 else 1)
                val commands = mutableListOf<String>()
                bridge.onCommand = { commands += it }
                bridge.update("""{"type":"onboarding","show":true}""")
                val scene = ImageComposeScene(width, height, density = Density(1f)) { AirQuickApp(bridge) }
                try {
                    var frame = 0L
                    fun render() { frame += 1_000_000_000L; scene.render(frame) }
                    fun nodes() = scene.semanticsOwners.flatMap { it.rootSemanticsNode.allNodes() }
                    fun has(label: String) = nodes().any { label in it.labels() }
                    fun hasVisibilityRequirement() = nodes().any { node ->
                        node.labels().any { visibilityLabel in it }
                    }
                    fun insideWindow(label: String): Boolean {
                        val bounds = nodes().first { label in it.labels() }.boundsInWindow
                        return bounds.left >= 0 && bounds.top >= 0 && bounds.right <= width && bounds.bottom <= height
                    }
                    fun tap(label: String) {
                        val point = nodes().first { label in it.labels() }.boundsInWindow.center
                        scene.sendPointerEvent(PointerEventType.Press, point)
                        scene.sendPointerEvent(PointerEventType.Release, point)
                        repeat(3) { render() }
                    }
                    fun screenshot(name: String) {
                        val file = File("../../.build/airquick-app/guide-20261129/fixtures/$tag/${width}dp-$name.png")
                        file.parentFile.mkdirs()
                        file.writeBytes(scene.render(frame).encodeToData()!!.bytes)
                    }
                    render()
                    assertTrue(has(labels[0]), "$tag ${width}dp: onboarding title")
                    assertTrue(has(labels[1]), "$tag ${width}dp: share-sheet section")
                    assertTrue(hasVisibilityRequirement(), "$tag ${width}dp: onboarding visibility requirement")
                    assertFalse(has(labels[3]), "$tag ${width}dp: home must not be composed")
                    assertTrue(commands.isEmpty(), "$tag ${width}dp: transport must not start during onboarding")
                    assertTrue(insideWindow(labels[2]), "$tag ${width}dp: Get started must be visible without scrolling")
                    screenshot("onboarding")
                    tap(labels[2])
                    val seen = commands.indexOfFirst { it.contains("onboardingSeen") }
                    assertTrue(seen >= 0, "$tag ${width}dp: onboardingSeen command")
                    assertTrue(commands.drop(seen + 1).any { it.contains("\"status\"") }, "$tag ${width}dp: status after onboardingSeen")
                    assertTrue(commands.drop(seen + 1).any { it.contains("startReceiving") }, "$tag ${width}dp: startReceiving after onboardingSeen")
                    assertTrue(has(labels[3]), "$tag ${width}dp: home Receive")
                    assertFalse(has(labels[0]), "$tag ${width}dp: onboarding dismissed")
                    tap(labels[4])
                    assertTrue(has(labels[5]), "$tag ${width}dp: help how-it-works section")
                    assertTrue(has(labels[6]), "$tag ${width}dp: help requirements section")
                    assertTrue(hasVisibilityRequirement(), "$tag ${width}dp: help visibility requirement")
                    assertTrue(has(labels[7]), "$tag ${width}dp: help limitations section")
                    if (tag == "ja" && width == 375) {
                        val legendHeight = nodes().first { "Bluetooth で探す" in it.labels() }.boundsInWindow.height
                        assertTrue(legendHeight < 27f, "ja help legend must not wrap mid-word: height=$legendHeight")
                    }
                    assertTrue(insideWindow(labels[8]), "$tag ${width}dp: OK inside window")
                    screenshot("help")
                    tap(labels[8])
                    assertFalse(has(labels[6]), "$tag ${width}dp: help dismissed")
                } finally { scene.close() }
            }
            // Tall renders for review: the whole onboarding and the whole help dialog.
            val fullDir = "../../.build/airquick-app/guide-20261129/fixtures/$tag"
            val onboardingBridge = AppBridge()
            onboardingBridge.update("""{"type":"status","deviceName":"iPhone","deviceType":1}""")
            onboardingBridge.update("""{"type":"onboarding","show":true}""")
            val onboardingScene = ImageComposeScene(390, 2000, density = Density(1f)) { AirQuickApp(onboardingBridge) }
            try {
                File("$fullDir/390dp-onboarding-full.png").writeBytes(onboardingScene.render(1_000_000_000L).encodeToData()!!.bytes)
            } finally { onboardingScene.close() }
            val helpBridge = AppBridge()
            helpBridge.update("""{"type":"status","deviceName":"iPhone","deviceType":1}""")
            val helpScene = ImageComposeScene(390, 2000, density = Density(1f)) { AirQuickApp(helpBridge) }
            try {
                var frame = 0L
                fun render() { frame += 1_000_000_000L; helpScene.render(frame) }
                fun nodes() = helpScene.semanticsOwners.flatMap { it.rootSemanticsNode.allNodes() }
                render()
                val point = nodes().first { labels[4] in it.labels() }.boundsInWindow.center
                helpScene.sendPointerEvent(PointerEventType.Press, point)
                helpScene.sendPointerEvent(PointerEventType.Release, point)
                repeat(3) { render() }
                File("$fullDir/390dp-help-full.png").writeBytes(helpScene.render(frame).encodeToData()!!.bytes)
            } finally { helpScene.close() }
        }
    }

    @Test fun shareScreenNeverShowsOnboardingButHelpHasSameSections() {
        Locale.setDefault(Locale.forLanguageTag("en"))
        val bridge = AppBridge()
        bridge.update("""{"type":"status","deviceName":"iPhone","deviceType":1}""")
        bridge.update("""{"type":"onboarding","show":true}""")
        val scene = ImageComposeScene(390, 844, density = Density(1f)) { AirQuickShareScreen(bridge) {} }
        try {
            var frame = 0L
            fun render() { frame += 1_000_000_000L; scene.render(frame) }
            fun nodes() = scene.semanticsOwners.flatMap { it.rootSemanticsNode.allNodes() }
            fun has(label: String) = nodes().any { label in it.labels() }
            fun tap(label: String) {
                val point = nodes().first { label in it.labels() }.boundsInWindow.center
                scene.sendPointerEvent(PointerEventType.Press, point)
                scene.sendPointerEvent(PointerEventType.Release, point)
                repeat(3) { render() }
            }
            render()
            assertFalse(has("How AirQuickApp works"), "share extension must not show the onboarding")
            tap("Help")
            assertTrue(has("How it works"))
            assertTrue(has("Requirements"))
            assertTrue(has("Limitations"))
        } finally { scene.close() }
    }
}

private fun SemanticsNode.allNodes(): List<SemanticsNode> = listOf(this) + children.flatMap { it.allNodes() }
private fun SemanticsNode.labels(): List<String> =
    config.getOrNull(SemanticsProperties.Text).orEmpty().map { it.text } +
        config.getOrNull(SemanticsProperties.ContentDescription).orEmpty()
