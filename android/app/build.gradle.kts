plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.hghub.hghub"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.hghub.flutter.preview"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.webkit:webkit:1.12.1")
}

flutter {
    source = "../.."
}

val hpp = rootProject.file("../packages/hpp_flutter/rust")
val androidTargets = mapOf(
    "android-arm" to Triple("armeabi-v7a", "armv7-linux-androideabi", "armv7a-linux-androideabi"),
    "android-arm64" to Triple("arm64-v8a", "aarch64-linux-android", "aarch64-linux-android"),
    "android-x64" to Triple("x86_64", "x86_64-linux-android", "x86_64-linux-android"),
)
val hppTargets = providers.gradleProperty("target-platform").orNull
    ?.split(",") ?: androidTargets.keys.toList()
val hostOs = System.getProperty("os.name")
val ndkHost = when {
    hostOs.startsWith("Windows") -> "windows-x86_64"
    hostOs.startsWith("Mac") -> "darwin-x86_64"
    else -> "linux-x86_64"
}
val executableSuffix = if (ndkHost.startsWith("windows")) ".exe" else ""
val ndk = androidComponents.sdkComponents.ndkDirectory
val hppOutput = layout.buildDirectory.dir("generated/hpp/jniLibs").get().asFile
val hppBuilds = hppTargets.map { platform ->
    val (abi, rustTarget, clangTarget) = androidTargets.getValue(platform)
    val library = hpp.resolve("target/$rustTarget/release/libhpp_flutter.so")
    val buildHpp = tasks.register<Exec>("buildHpp${abi.replace("-", "_")}") {
        workingDir(hpp)
        commandLine("cargo", "build", "--locked", "--release", "--target", rustTarget)
        val targetKey = rustTarget.replace("-", "_")
        val cargoKey = "CARGO_TARGET_${targetKey.uppercase()}"
        doFirst {
            val ndkRoot = ndk.get().asFile
            val bin = ndkRoot.resolve("toolchains/llvm/prebuilt/$ndkHost/bin")
            val clang = bin.resolve("clang$executableSuffix")
            val versionedTarget = "--target=$clangTarget${flutter.minSdkVersion}"
            environment("ANDROID_NDK_HOME", ndkRoot)
            environment("NDK_HOME", ndkRoot)
            environment("CC_$targetKey", clang)
            environment("CFLAGS_$targetKey", versionedTarget)
            environment("AR_$targetKey", bin.resolve("llvm-ar$executableSuffix"))
            environment("${cargoKey}_LINKER", clang)
            environment("${cargoKey}_RUSTFLAGS", "-C link-arg=$versionedTarget")
        }
    }
    Triple(abi, buildHpp, library)
}
val hppLibraries = tasks.register<Sync>("packageHppLibraries") {
    into(hppOutput)
    for ((abi, buildHpp, library) in hppBuilds) {
        dependsOn(buildHpp)
        into(abi) { from(library) }
    }
}
android.sourceSets.getByName("main").jniLibs.srcDir(hppOutput)
tasks.named("preBuild") { dependsOn(hppLibraries) }
