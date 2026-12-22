import java.util.Properties
import java.util.zip.GZIPInputStream

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

// 署名鍵: signing/keystore.properties（Git管理外）か環境変数。無ければデバッグ鍵で署名する
val signing = Properties().apply {
    val f = rootProject.file("../signing/keystore.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val storePath: String? = System.getenv("MK_KEYSTORE") ?: signing.getProperty("storeFile")?.let { rootProject.file("../signing/$it").path }

android {
    namespace = "com.medikeypad"
    compileSdk { version = release(37) { minorApiLevel = 2 } }
    ndkVersion = "29.0.14206865"
    defaultConfig {
        applicationId = "com.medikeypad"
        minSdk = 26
        targetSdk = 36
        versionCode = (System.getenv("MK_VERSION_CODE") ?: "1").toInt()
        versionName = System.getenv("MK_VERSION_NAME") ?: "1.0.0"
        ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a", "x86_64") }
        externalNativeBuild { cmake { arguments += listOf("-DANDROID_STL=c++_static", "-DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON") } }
    }
    externalNativeBuild { cmake { path = file("src/main/cpp/CMakeLists.txt"); version = "4.4.5" } }
    signingConfigs {
        if (storePath != null) create("release") {
            storeFile = file(storePath)
            storePassword = System.getenv("MK_KEYSTORE_PASSWORD") ?: signing.getProperty("storePassword")
            keyAlias = System.getenv("MK_KEY_ALIAS") ?: signing.getProperty("keyAlias")
            keyPassword = System.getenv("MK_KEYSTORE_PASSWORD") ?: signing.getProperty("storePassword")
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    buildFeatures { compose = true; buildConfig = true }
    androidResources { noCompress += "dic" }  // 辞書は圧縮せず APK から直接 mmap する
    lint { abortOnError = true; checkReleaseBuilds = false }
}

// 共有データをアセットへ
abstract class SharedAssets : DefaultTask() {
    @get:InputDirectory abstract val data: DirectoryProperty
    @get:InputFile abstract val dict: RegularFileProperty
    @get:InputFile abstract val notices: RegularFileProperty
    @get:OutputDirectory abstract val out: DirectoryProperty
    @TaskAction fun run() {
        val o = out.get().asFile.apply { deleteRecursively(); mkdirs() }
        data.get().asFile.listFiles()!!.filter { it.extension == "json" }.forEach { it.copyTo(o.resolve(it.name)) }
        notices.get().asFile.copyTo(o.resolve("notices.txt"))
        GZIPInputStream(dict.get().asFile.inputStream()).use { i -> o.resolve("medikeypad.dic").outputStream().use { i.copyTo(it) } }
    }
}
val sharedAssets = tasks.register<SharedAssets>("sharedAssets") {
    data.set(rootProject.layout.projectDirectory.dir("../shared/data"))
    dict.set(rootProject.layout.projectDirectory.file("../shared/dict/medikeypad.dic.gz"))
    notices.set(rootProject.layout.projectDirectory.file("../THIRD_PARTY_NOTICES.md"))
}
androidComponents { onVariants { v -> v.sources.assets?.addGeneratedSourceDirectory(sharedAssets, SharedAssets::out) } }

dependencies {
    implementation(platform("androidx.compose:compose-bom:2026.12.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.customview:customview:1.2.0")
    implementation("androidx.activity:activity-compose:1.13.1")
}
