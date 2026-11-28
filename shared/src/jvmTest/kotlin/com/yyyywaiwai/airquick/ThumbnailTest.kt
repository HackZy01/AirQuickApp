package com.yyyywaiwai.airquick

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.unit.Density
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import java.awt.Color
import java.awt.image.BufferedImage
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.Base64
import javax.imageio.ImageIO
import kotlin.test.*

class ThumbnailTest {
    private fun fixture(width: Int = 256): String {
        val image = BufferedImage(width, 128, BufferedImage.TYPE_INT_RGB)
        image.createGraphics().apply {
            color = Color(0x21866A); fillRect(0, 0, width, 128)
            color = Color(0xFAC05E); fillOval(width / 2, 16, 80, 80)
            dispose()
        }
        return ByteArrayOutputStream().use {
            ImageIO.write(image, "png", it)
            Base64.getEncoder().encodeToString(it.toByteArray())
        }
    }

    @Test fun rejectsInvalidAndOversizedPreviews() {
        assertNotNull(decodeThumbnail(fixture()))
        for (data in listOf("", "invalid-base64!", "a".repeat(131073), "dGV4dA==", fixture(257))) {
            assertNull(decodeThumbnail(data))
        }
    }

    @Test fun rendersSelectionAndReceivedPreviewAfterOriginalRemoval() {
        val output = File("../../.build/airquick-app/thumbnails-20261106/fixtures").absoluteFile
        check(output.mkdirs() || output.isDirectory)
        for ((width, height) in listOf(390 to 844, 820 to 1180)) {
            for (direction in listOf("incoming", "outgoing")) {
                val bridge = AppBridge()
                val preview = fixture()
                bridge.update("""{"type":"status","deviceName":"Fixture phone","receiving":true}""")
                if (direction == "incoming") {
                    bridge.update("""{"type":"transfer","id":"in","direction":"incoming","state":"saving","files":[{"name":"photo.jpg","size":4096}],"thumbnail":"$preview"}""")
                    bridge.update("""{"type":"transfer","id":"in","state":"finished","photoSavedCount":1,"urls":[]}""")
                } else {
                    bridge.update("""{"type":"selection","files":[{"name":"movie.mp4","url":"file:///movie.mp4","size":4096}],"thumbnail":"$preview"}""")
                    bridge.send(Peer("peer", "Fixture Android"))
                }
                val scene = ImageComposeScene(width, height, density = Density(1f)) { AirQuickApp(bridge) }
                try {
                    scene.render(0)
                    if (direction == "outgoing") {
                        val point = Offset(width * 0.5f, height - 40f)
                        scene.sendPointerEvent(PointerEventType.Press, point)
                        scene.sendPointerEvent(PointerEventType.Release, point)
                    }
                    for (second in 1L..3L) scene.render(second * 1_000_000_000L)
                    val bytes = scene.render(4_000_000_000L).encodeToData()!!.bytes
                    fun texts(node: SemanticsNode): List<String> =
                        node.config.getOrNull(SemanticsProperties.Text).orEmpty().map { it.text } + node.children.flatMap { texts(it) }
                    val labels = scene.semanticsOwners.flatMap { texts(it.rootSemanticsNode) }
                    val removedLabels = setOf("一時的にすべてのユーザーに公開されます", "このデバイスからファイルを送信",
                        "Temporarily visible to everyone", "Send files from this device", "暂时对所有人可见", "从此设备发送文件")
                    assertTrue(labels.none { it in removedLabels })
                    assertTrue("Fixture phone" in labels)
                    File(output, "${width}dp-$direction.png").writeBytes(bytes)
                    val rendered = ImageIO.read(bytes.inputStream())
                    var previewPixels = 0
                    for (y in 0 until height) for (x in 0 until width) {
                        if (rendered.getRGB(x, y) and 0xFFFFFF == 0x21866A) previewPixels++
                    }
                    assertTrue(previewPixels > 500, "Decoded preview must actually render, not a fallback icon")
                } finally { scene.close() }
            }
        }
    }
}
