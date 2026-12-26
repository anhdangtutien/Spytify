plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val minAndroidApi = 26

// Chỉ có khi build trên GitHub với khóa ký thật. Không có thì ký bằng khóa thử
// của máy build, và bản đó không cài đè lên bản ký bằng khóa khác được.
val releaseKeystore: String? = System.getenv("SPYTIFY_KEYSTORE_FILE")?.takeIf { it.isNotEmpty() }

android {
    namespace = "stream.spytify.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "stream.spytify.app"
        minSdk = minAndroidApi
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseKeystore != null) {
            create("release") {
                storeFile = file(releaseKeystore)
                storePassword = System.getenv("SPYTIFY_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("SPYTIFY_KEY_ALIAS")
                keyPassword = System.getenv("SPYTIFY_KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (releaseKeystore != null) "release" else "debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Build lõi Rust cho đúng những loại chip mà lệnh `flutter build` yêu cầu.
class RustAbi(val abi: String, val target: String, val clang: String)

val rustAbis = mapOf(
    "android-arm64" to RustAbi("arm64-v8a", "aarch64-linux-android", "aarch64-linux-android"),
    "android-arm" to RustAbi("armeabi-v7a", "armv7-linux-androideabi", "armv7a-linux-androideabi"),
    "android-x64" to RustAbi("x86_64", "x86_64-linux-android", "x86_64-linux-android"),
)
val requestedAbis = (findProperty("target-platform") as String? ?: "android-arm64")
    .split(",").mapNotNull { rustAbis[it] }
val coreDir = rootProject.file("../../core")
val rustLibs = layout.buildDirectory.dir("rustJniLibs")

val buildRustCore = tasks.register("buildRustCore")
requestedAbis.forEach { abi ->
    val build = tasks.register<Exec>("buildRustCore_${abi.abi}") {
        val hostTag = when {
            System.getProperty("os.name").startsWith("Windows") -> "windows-x86_64"
            System.getProperty("os.name").startsWith("Mac") -> "darwin-x86_64"
            else -> "linux-x86_64"
        }
        val windows = hostTag.startsWith("windows")
        val bin = androidComponents.sdkComponents.ndkDirectory.get().asFile
            .resolve("toolchains/llvm/prebuilt/$hostTag/bin")
        val clang = bin.resolve("${abi.clang}$minAndroidApi-clang${if (windows) ".cmd" else ""}").path
        val clangxx = bin.resolve("${abi.clang}$minAndroidApi-clang++${if (windows) ".cmd" else ""}").path
        val ar = bin.resolve("llvm-ar${if (windows) ".exe" else ""}").path
        val key = abi.target.replace('-', '_')

        workingDir = coreDir
        environment("CC_$key", clang)
        environment("CXX_$key", clangxx)
        environment("AR_$key", ar)
        environment("CARGO_TARGET_${key.uppercase()}_LINKER", clang)
        // Phần phát nhạc (Oboe) viết bằng C++, và Android không có sẵn thư viện C++.
        // --no-undefined báo lỗi ngay khi build thay vì lúc mở app.
        commandLine(
            "cargo", "rustc", "--locked", "--release", "--lib", "--crate-type", "cdylib", "--target", abi.target,
            "--", "-Clink-arg=-lc++_static", "-Clink-arg=-lc++abi", "-Clink-arg=-Wl,--no-undefined",
        )
        val output = rustLibs.get().dir(abi.abi).asFile
        doLast {
            output.mkdirs()
            coreDir.resolve("target/${abi.target}/release/libferrum_core.so")
                .copyTo(output.resolve("libferrum_core.so"), overwrite = true)
        }
    }
    buildRustCore.configure { dependsOn(build) }
}
android.sourceSets.getByName("main").jniLibs.srcDir(rustLibs.get().asFile)
tasks.named("preBuild") { dependsOn(buildRustCore) }
