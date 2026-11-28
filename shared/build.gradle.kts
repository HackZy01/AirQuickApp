plugins {
    kotlin("multiplatform")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.compose")
}

kotlin {
    jvm()
    listOf(iosArm64(), iosSimulatorArm64()).forEach { target ->
        target.binaries.framework {
            baseName = "Shared"
            isStatic = true
        }
    }
    sourceSets {
        commonMain.dependencies {
            implementation("org.jetbrains.compose.runtime:runtime:1.12.2")
            implementation("org.jetbrains.compose.foundation:foundation:1.12.2")
            implementation("org.jetbrains.compose.ui:ui:1.12.2")
            implementation("org.jetbrains.compose.components:components-resources:1.12.2")
            implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.10.0")
            implementation("org.jetbrains.compose.material3:material3:1.12.0-alpha03")
        }
        commonTest.dependencies { implementation(kotlin("test")) }
        jvmTest.dependencies {
            if (System.getProperty("os.name") == "Mac OS X" && System.getProperty("os.arch") == "aarch64") {
                runtimeOnly("org.jetbrains.skiko:skiko-awt-runtime-macos-arm64:0.150.2")
            }
        }
    }
}

compose.resources {
    publicResClass = true
    packageOfResClass = "com.yyyywaiwai.airquick.resources"
    generateResClass = always
}
