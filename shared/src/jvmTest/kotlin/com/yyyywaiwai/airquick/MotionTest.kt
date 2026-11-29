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

class MotionTest {
    private lateinit var originalLocale: Locale
    @BeforeTest fun rememberLocale() { originalLocale = Locale.getDefault() }
    @AfterTest fun restoreLocale() { Locale.setDefault(originalLocale) }

    private class Harness(reduceMotion: Boolean = false) : AutoCloseable {
        val bridge = AppBridge()
        val scene = ImageComposeScene(390, 844, density = Density(1f)) { AirQuickApp(bridge) }
        private var frame = 0L

        init {
            bridge.update("""{"type":"status","deviceName":"iPhone","deviceType":1}""")
            if (reduceMotion) bridge.update("""{"type":"accessibility","reduceMotion":true}""")
        }

        fun render() { frame += 16_000_000L; scene.render(frame) }
        fun settle() = repeat(150) { render() }
        fun nodes() = scene.semanticsOwners.flatMap { it.rootSemanticsNode.allNodes() }
        fun has(label: String) = nodes().any { label in it.labels() }
        fun count(label: String) = nodes().count { label in it.labels() }
        fun bounds(label: String) = nodes().first { label in it.labels() }.boundsInWindow
        fun tap(label: String) {
            val point = bounds(label).center
            scene.sendPointerEvent(PointerEventType.Press, point)
            scene.sendPointerEvent(PointerEventType.Release, point)
        }
        fun strip(name: String) {
            val dir = File("../../.build/airquick-app/motion-20261129/$name")
            dir.mkdirs()
            val captures = setOf(0, 3, 6, 10, 16, 40)
            for (i in 0..40) {
                if (i > 0) render()
                if (i in captures) File(dir, "%02d.png".format(i)).writeBytes(scene.render(frame).encodeToData()!!.bytes)
            }
        }
        override fun close() = scene.close()
    }

    @Test fun pageTransitionSlidesAndSettles() {
        Locale.setDefault(Locale.forLanguageTag("en"))
        Harness().use { h ->
            h.render()
            h.tap("More options")
            h.render()
            h.tap("Settings")
            var midLeft: Float? = null
            repeat(40) {
                h.render()
                if (midLeft == null && h.has("Device name")) midLeft = h.bounds("Device name").left
            }
            assertTrue(h.has("Device name"), "settings label must appear")
            assertNotNull(midLeft, "settings must already be entering mid-transition")
            h.settle()
            val settledLeft = h.bounds("Device name").left
            assertNotEquals(settledLeft, midLeft, 0.5f, "page must move during the transition")
            assertFalse(h.has("Waiting to receive"), "home content must be gone after settling")
        }
    }

    @Test fun backFromSettingsAndDownloadsReturnsToHome() {
        Locale.setDefault(Locale.forLanguageTag("en"))
        for ((page, pageContent) in listOf("Settings" to "Device name", "Downloads" to "No files saved in the app")) {
            Harness().use { h ->
                h.render()
                h.tap("More options")
                h.render()
                h.tap(page)
                h.settle()
                assertTrue(h.has(pageContent))
                h.tap("Back")
                h.settle()
                assertTrue(h.has("Receive from nearby devices"))
                assertFalse(h.has("Back"))
                assertFalse(h.has(pageContent))
            }
        }
    }

    @Test fun reduceMotionSkipsMovement() {
        Locale.setDefault(Locale.forLanguageTag("en"))
        Harness(reduceMotion = true).use { h ->
            h.render()
            h.tap("More options")
            h.render()
            h.tap("Settings")
            var firstLeft: Float? = null
            repeat(40) {
                h.render()
                if (firstLeft == null && h.has("Device name")) firstLeft = h.bounds("Device name").left
            }
            assertNotNull(firstLeft, "settings label must appear")
            h.settle()
            assertEquals(h.bounds("Device name").left, firstLeft, 0.5f, "reduce motion must not slide the page")
            assertFalse(h.has("Waiting to receive"))
        }
    }

    @Test fun selectionListExpandsGradually() {
        Locale.setDefault(Locale.forLanguageTag("en"))
        Harness().use { h ->
            h.render()
            h.tap("Send")
            h.settle()
            h.bridge.update("""{"type":"selection","files":[{"name":"a.pdf","url":"file:///a.pdf","size":1},{"name":"b.pdf","url":"file:///b.pdf","size":2},{"name":"c.pdf","url":"file:///c.pdf","size":3}]}""")
            h.settle()
            val collapsedTop = h.bounds("Send to nearby devices").top
            h.tap("Show selected files")
            val tops = mutableListOf<Float>()
            repeat(40) {
                h.render()
                tops += h.bounds("Send to nearby devices").top
            }
            val expandedTop = tops.last()
            assertTrue(expandedTop > collapsedTop + 20f, "list expansion must push the next section down")
            assertNotNull(tops.firstOrNull { it > collapsedTop + 1f && it < expandedTop - 1f },
                "expansion must be gradual, not a jump")
            h.settle()
            assertTrue(h.has("a.pdf") && h.has("b.pdf") && h.has("c.pdf"), "all file names must be listed after settling")
        }
    }

    @Test fun settledTreeKeepsLabels() {
        Locale.setDefault(Locale.forLanguageTag("en"))
        Harness().use { h ->
            h.render()
            h.tap("Send")
            h.settle()
            assertEquals(1, h.count("Send to nearby devices"), "send section label must appear exactly once")
            assertFalse(h.has("Receive from nearby devices"), "receive content must be gone")
            h.tap("Logs")
            h.settle()
            assertEquals(1, h.count("Refresh"), "logs controls must appear exactly once")
            assertFalse(h.has("Send to nearby devices"), "send content must be gone")
            h.tap("Receive")
            h.settle()
            assertEquals(1, h.count("Receive from nearby devices"), "receive section label must appear exactly once")
            assertFalse(h.has("Send to nearby devices"), "send content must be gone")
            assertFalse(h.has("Refresh"), "logs content must be gone")
        }
    }

    @Test fun motionStrips() {
        Locale.setDefault(Locale.forLanguageTag("en"))
        Harness().use { h ->
            h.render()
            h.tap("More options")
            h.render()
            h.tap("Settings")
            h.strip("main-to-settings")
        }
        Harness().use { h ->
            h.render()
            h.tap("Send")
            h.strip("receive-to-send")
        }
        Harness().use { h ->
            h.render()
            h.tap("Send")
            h.settle()
            h.bridge.update("""{"type":"selection","files":[{"name":"a.pdf","url":"file:///a.pdf","size":1},{"name":"b.pdf","url":"file:///b.pdf","size":2},{"name":"c.pdf","url":"file:///c.pdf","size":3}]}""")
            h.settle()
            h.tap("Show selected files")
            h.strip("selection-expand")
        }
        Harness().use { h ->
            h.render()
            h.bridge.update("""{"type":"selection","files":[{"name":"a.pdf","url":"file:///a.pdf","size":1}]}""")
            h.bridge.update("""{"type":"devices","devices":[{"id":"a","name":"Pixel 9","type":1}]}""")
            h.tap("Send")
            h.settle()
            h.bridge.send(Peer("a", "Pixel 9", 1))
            val id = h.bridge.transfers.last().id
            h.bridge.update("""{"type":"transfer","id":"$id","state":"sending","progress":0.4}""")
            h.settle()
            h.bridge.update("""{"type":"transfer","id":"$id","state":"finished"}""")
            h.strip("send-finished")
        }
    }
}

private fun SemanticsNode.allNodes(): List<SemanticsNode> = listOf(this) + children.flatMap { it.allNodes() }
private fun SemanticsNode.labels(): List<String> =
    config.getOrNull(SemanticsProperties.Text).orEmpty().map { it.text } +
        config.getOrNull(SemanticsProperties.ContentDescription).orEmpty()
