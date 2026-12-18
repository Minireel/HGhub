plugins {
    id("com.android.application") version "8.8.2"
    id("org.jetbrains.kotlin.android") version "2.0.21"
}

val nshAar = File(System.getenv("HG_NSH_ANDROID_AAR") ?: rootProject.file("libs/nsh.aar").path)
val nativeOutput = rootProject.file(System.getenv("HG_NSH_JNI_DIR") ?: ".build/jniLibs")
val tsxOutput = rootProject.file(System.getenv("HG_ANDROID_ASSETS") ?: ".build/assets")
val allAbis = linkedSetOf("arm64-v8a", "armeabi-v7a", "x86_64")
val selectedAbis = (findProperty("hgAbis") as String?).orEmpty()
    .split(',').map { it.trim() }.filter { it.isNotEmpty() }.toSet().ifEmpty { allAbis }
require(selectedAbis.all { it in allAbis }) { "Unsupported HGhub ABI in -PhgAbis=$selectedAbis" }

android {
    namespace = "com.hghub.nsh.preview"
    compileSdk = 35
    buildToolsVersion = "35.0.0"

    defaultConfig {
        applicationId = "com.hghub.nsh.preview"
        minSdk = 26
        targetSdk = 35
        versionCode = 4
        versionName = "0.1.3-nsh-preview"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildTypes {
        getByName("release") {
            isMinifyEnabled = false
            isDebuggable = false
            // External apksigner uses an owner-private identity; no keys or
            // passwords appear in Gradle properties, build files or caches.
        }
    }
    sourceSets.getByName("main") {
        jniLibs.srcDir(nativeOutput)
        assets.srcDir(tsxOutput)
    }
    splits.abi {
        isEnable = true
        reset()
        include(*selectedAbis.toTypedArray())
        isUniversalApk = true
    }
    packaging.jniLibs.useLegacyPackaging = true
}

kotlin { jvmToolchain(21); compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) }

val checkHostInputs = tasks.register("checkHostInputs") {
    doLast {
        check(nshAar.isFile) { "Set HG_NSH_ANDROID_AAR to the official NSH v0.10.0 production nsh.aar" }
        check(File(tsxOutput, "nsh/bundle.nshc").isFile) { "Build the mobile TSX assets first" }
        check(File(tsxOutput, "nsh/capabilities.json").isFile) { "Missing mobile capability manifest" }
        for (abi in selectedAbis) {
            check(File(nativeOutput, "$abi/libhghub_nsh_android.so").isFile) {
                "Build the Rust HPP bridge for $abi before packaging"
            }
        }
    }
}
tasks.named("preBuild") { dependsOn(checkHostInputs) }

dependencies {
    implementation(files(nshAar))
    implementation("androidx.media3:media3-exoplayer:1.6.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.6.1")
    implementation("androidx.webkit:webkit:1.12.1")
}
