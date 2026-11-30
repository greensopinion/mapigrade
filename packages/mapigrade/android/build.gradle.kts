// The Android part of the plugin (design D57): the Kotlin plugin class, and
// libmapigrade.so, built with CMake from src/core/ and
// src/main/cpp/, linked against the MapLibre Native FFI library
// libmaplibre-native-c.so.
//
// The FFI comes from one of three places (design D100 and D103 of the
// publish-readiness change, D272 of the hosted-ffi-builds change):
//
// - Local mode, when the Gradle property mapigrade.ffiDir names an existing
//   directory: the output of scripts/build_maplibre_ffi.sh in that directory,
//   for the ABIs of the Android presets it installed. The plugin packages the
//   library itself. The example and the test harness set the property in their
//   android/gradle.properties.
// - Release mode, when ../maplibre_ffi.lock has a release pin: the runtime AAR
//   of the FFI release, from Maven Central. The AAR gives the APK the library
//   for arm64-v8a, armeabi-v7a and x86_64. CMake finds the library and its
//   headers through the AAR's Prefab module maplibre-native-c.
// - Hosted mode, when the lock has a hosted pin: the Android archive of each
//   preset of the hosted build, downloaded from the lock's URL while Gradle
//   configures the project, checked against the lock's SHA-256, and unpacked
//   into <Gradle user home>/caches/mapigrade-ffi/<sha256>/, which later builds
//   reuse without a download. The build then uses the archives as local mode
//   uses a local build.
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.security.MessageDigest

group = "com.greensopinion.mapigrade"
version = "1.0-SNAPSHOT"

buildscript {
    val kotlinVersion = "2.4.0"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.1.0")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

val ffiLock = projectDir.resolve("../maplibre_ffi.lock").readLines()
fun ffiLockValue(key: String) =
    ffiLock.first { it.startsWith("$key=") }.substringAfter("=").trim('"')
val ffiPin = ffiLockValue("MAPLIBRE_FFI_PIN")
val ffiVersion = ffiLockValue("MAPLIBRE_FFI_VERSION")
val ffiRuntime =
    "org.maplibre.nativeffi:maplibre-native-ffi-runtime-opengl-android:$ffiVersion"

// The FFI's Android presets and the ABI each one builds.
val ffiPresetAbis = mapOf(
    "android-arm64" to "arm64-v8a",
    "android-arm" to "armeabi-v7a",
    "android-x86" to "x86",
    "android-x64" to "x86_64",
)
val releaseAbis = listOf("arm64-v8a", "armeabi-v7a", "x86_64")

// A relative mapigrade.ffiDir is relative to the application's android/
// directory, which holds its gradle.properties.
val localFfiDir: File? =
    (findProperty("mapigrade.ffiDir") as String?)
        ?.let { rootProject.projectDir.resolve(it).canonicalFile }
        ?.takeIf { it.isDirectory }

// Downloads the Android archive at url into the cache, checks its SHA-256, and
// unpacks it, unless an earlier build did. Returns the directory that holds the
// archive's top-level directory.
fun hostedArchive(url: String, sha256: String): File {
    val dir = gradle.gradleUserHomeDir.resolve("caches/mapigrade-ffi/$sha256")
    val complete = dir.resolve(".complete")
    if (complete.isFile) return dir
    dir.deleteRecursively()
    dir.mkdirs()
    val archive = dir.resolve("archive.tar.gz")
    val client = HttpClient.newBuilder()
        .followRedirects(HttpClient.Redirect.NORMAL)
        .build()
    val response = client.send(
        HttpRequest.newBuilder(URI(url)).build(),
        HttpResponse.BodyHandlers.ofFile(archive.toPath()))
    check(response.statusCode() == 200) {
        "mapigrade: can't download the MapLibre Native FFI archive $url (HTTP ${response.statusCode()})"
    }
    val digest = MessageDigest.getInstance("SHA-256")
    archive.inputStream().use { input ->
        val buffer = ByteArray(1 shl 16)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            digest.update(buffer, 0, count)
        }
    }
    val actual = digest.digest().joinToString("") { "%02x".format(it) }
    if (actual != sha256) {
        dir.deleteRecursively()
        throw GradleException(
            "mapigrade: the MapLibre Native FFI archive $url has the SHA-256 $actual, " +
                "but maplibre_ffi.lock expects $sha256")
    }
    copy {
        from(tarTree(resources.gzip(archive)))
        into(dir)
    }
    archive.delete()
    complete.writeText(url + "\n")
    return dir
}

// The Android presets of the local build or of the hosted build, by ABI.
val localPresets: Map<String, File> =
    if (localFfiDir != null) {
        ffiPresetAbis
            .map { (preset, abi) -> abi to localFfiDir.resolve(preset) }
            .filter { (_, dir) -> dir.resolve("lib/libmaplibre-native-c.so").isFile }
            .toMap()
    } else if (ffiPin == "hosted") {
        val assetsUrl = ffiLockValue("MAPLIBRE_FFI_ASSETS_URL")
        ffiLockValue("MAPLIBRE_FFI_ANDROID_CHECKSUMS")
            .split(" ")
            .filter { it.isNotEmpty() }
            .associate { entry ->
                val (preset, sha256) = entry.split(":", limit = 2)
                val abi = checkNotNull(ffiPresetAbis[preset]) {
                    "maplibre_ffi.lock names the Android preset $preset, which has no ABI"
                }
                val name = "maplibre-native-c-$preset"
                abi to hostedArchive("$assetsUrl/$name.tar.gz", sha256).resolve(name)
            }
    } else {
        emptyMap()
    }
// Whether the plugin packages the FFI library itself, from localPresets, as
// opposed to taking it from the release's AAR.
val packagesFfiLibrary = localFfiDir != null || ffiPin == "hosted"
if (localFfiDir != null) {
    check(localPresets.isNotEmpty()) {
        "mapigrade.ffiDir ($localFfiDir) has no Android preset; run scripts/build_maplibre_ffi.sh android-arm64"
    }
    logger.lifecycle(
        "mapigrade: MapLibre Native FFI local build in $localFfiDir, ABIs ${localPresets.keys.joinToString()}")
} else if (ffiPin == "hosted") {
    check(localPresets.isNotEmpty()) {
        "maplibre_ffi.lock pins a hosted build without Android archives, so mapigrade doesn't support Android; build the FFI with scripts/build_maplibre_ffi.sh and set the Gradle property mapigrade.ffiDir"
    }
    logger.lifecycle(
        "mapigrade: MapLibre Native FFI hosted build ${ffiLockValue("MAPLIBRE_FFI_HOSTED_TAG")}, ABIs ${localPresets.keys.joinToString()}")
} else {
    check(ffiPin == "release" && ffiVersion.isNotEmpty()) {
        "maplibre_ffi.lock has neither a release pin nor a hosted pin; run scripts/pin_ffi.sh"
    }
    logger.lifecycle("mapigrade: MapLibre Native FFI $ffiVersion from Maven Central")
}
val abis = if (packagesFfiLibrary) localPresets.keys.toList() else releaseAbis

repositories {
    google()
    mavenCentral()
}

plugins {
    id("com.android.library")
}

// In local mode, the directory that holds <abi>/libmaplibre-native-c.so, which
// CMake links against and the plugin packages through jniLibs.
val ffiLibraryDir = layout.buildDirectory.dir("ffi-lib")

android {
    namespace = "com.greensopinion.mapigrade"

    compileSdk = 36
    ndkVersion = "30.0.16248370"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
    }

    // Release mode: CMake finds the FFI through the runtime AAR's Prefab module.
    buildFeatures {
        prefab = !packagesFfiLibrary
    }

    defaultConfig {
        minSdk = 24
        consumerProguardFiles("consumer-rules.pro")
        ndk {
            abiFilters += abis
        }
        externalNativeBuild {
            cmake {
                arguments += "-DANDROID_STL=c++_static"
                localPresets.values.firstOrNull()?.let { preset ->
                    arguments += listOf(
                        "-DMLN_FFI_LIBRARY_DIR=${ffiLibraryDir.get().asFile.absolutePath}",
                        "-DMLN_FFI_INCLUDE_DIR=${preset.resolve("include").absolutePath}",
                    )
                }
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

// Copies libmaplibre-native-c.so of each local or hosted preset into
// outputDirectory/<abi>/, the layout that jniLibs and CMake expect.
abstract class CopyFfiLibrary : DefaultTask() {
    @get:Input
    abstract val abis: ListProperty<String>

    // The libraries, in the order of abis.
    @get:InputFiles
    abstract val libraries: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @TaskAction
    fun copy() {
        val output = outputDirectory.get().asFile
        output.deleteRecursively()
        abis.get().zip(libraries.files.toList()).forEach { (abi, library) ->
            library.copyTo(output.resolve(abi).resolve(library.name))
        }
    }
}

if (packagesFfiLibrary) {
    val copyFfiLibrary = tasks.register<CopyFfiLibrary>("copyMapLibreNativeFfi") {
        abis.set(localPresets.keys.toList())
        libraries.from(localPresets.values.map { it.resolve("lib/libmaplibre-native-c.so") })
        outputDirectory.set(ffiLibraryDir)
    }

    // CMake links against the library, so it must be in place before any
    // CMake task of any variant and ABI.
    tasks.configureEach {
        if (name.startsWith("configureCMake") || name.startsWith("buildCMake")) {
            dependsOn(copyFfiLibrary)
        }
    }

    androidComponents {
        onVariants { variant ->
            variant.sources.jniLibs?.addGeneratedSourceDirectory(
                copyFfiLibrary, CopyFfiLibrary::outputDirectory)
        }
    }
}

dependencies {
    if (!packagesFfiLibrary) {
        implementation(ffiRuntime)
    }
}
