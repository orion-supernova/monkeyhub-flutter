// Must be imported (not fully qualified inline): inside this script the bare
// `java` identifier resolves to the Java plugin extension, not the package.
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

// Upload-key signing (android/key.properties, gitignored; keystore lives
// outside the repo at ~/keystores/monkeyhub_upload.jks). Absent file →
// release falls back to debug signing so `flutter run --release` still works
// on machines without the key. deploy.sh won't start an Android build without
// key.properties and the keystore it names, and Play rejects a debug-signed
// bundle outright, so that fallback can't reach users.
//
// THREE certificates sign this app, and Google Sign-In needs ALL THREE
// registered as SHA-1 fingerprints in Firebase console → Project settings →
// Your apps → Android. Not a style rule — Android's Credential Manager
// validates package name + signing certificate against the Android OAuth
// clients in GCP project monkeyhub-2b2c6, so a build signed by a cert that
// isn't registered cannot sign in at all:
//
//   1. Debug keystore   (~/.android/debug.keystore) — `flutter run`
//   2. Upload key       (the keystore above)        — direct APK/AAB installs
//   3. Play App Signing (Google's own re-signing key, NOT the upload key)
//      — every user on ANY Play track, internal testing included.
//      Read it from Play Console → Test and release → App integrity →
//      Play app signing. This is the one that gets forgotten, and forgetting
//      it breaks exactly the users you cannot reproduce locally.
//
// Get 1 and 2 with:
//   keytool -list -v -keystore <path> -alias <alias>
//
// iOS is immune to all of this — it authenticates on bundle id and the
// reversed-client-id URL scheme, no certificate involved. So "Google login
// works on iOS but not Android" is this list being incomplete until proven
// otherwise; it is not a Dart-side bug. `google-services.json` grows a
// `client_type: 1` block once at least one fingerprint is registered, which
// makes that file a quick way to confirm the registration landed (the sign-in
// path itself reads the client id from env.local, not from that file).
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val hasUploadKey = keystoreProperties.containsKey("storeFile")

// Google Maps key (Maps SDK for Android), NEVER committed. Looked up in order:
// Gradle property MAPS_API_KEY (-P or ~/.gradle/gradle.properties), then
// android/local.properties, then the MAPS_API_KEY env var. Empty is legal: the
// build still works, and the `available` check of monkeyhub/map_snapshot
// reports false so Dart keeps its drawn fallback.
val mapsApiKey: String = (
    providers.gradleProperty("MAPS_API_KEY").orNull
        ?: Properties().apply {
            val f = rootProject.file("local.properties")
            if (f.exists()) f.inputStream().use { load(it) }
        }.getProperty("MAPS_API_KEY")
        ?: System.getenv("MAPS_API_KEY")
        ?: ""
    ).trim()

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

android {
    // Note: Android applicationId disallows '-' in package segments,
    // so we drop the hyphen from v02's iOS bundle id (com.walhallaa.chatTest-20241220)
    // while keeping the same vendor namespace.
    namespace = "com.walhallaa.chattest20241220"
    // flutter_webrtc transitively pulls androidx.camera 1.5.x + androidx.core
    // 1.18.x, both of which need compileSdk >= 36.
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }


    defaultConfig {
        applicationId = "com.walhallaa.chattest20241220"
        // google_mobile_ads needs 24.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        // Play rejects the release outright below 35 ("Target SDK of artifact
        // is too low"). 36 rather than 35 because the API 36 deadline is
        // 2026-08-31 — a month out — and both levels enforce edge-to-edge
        // anyway, so 35 would buy nothing but a second forced bump.
        targetSdk = 36
        // pubspec pins the build suffix at +1 (project convention: the patch
        // IS the user-facing build number), but Play/side-load upgrades need
        // a strictly increasing versionCode — derive it from the version name
        // instead: 1.3.22 → 10322.
        manifestPlaceholders["mapsApiKey"] = mapsApiKey
        versionName = flutter.versionName
        versionCode = flutter.versionName.split(".").let { p ->
            p[0].toInt() * 10000 + p[1].toInt() * 100 + p[2].substringBefore("+").toInt()
        }
    }

    signingConfigs {
        if (hasUploadKey) {
            create("upload") {
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasUploadKey) {
                signingConfigs.getByName("upload")
            } else {
                // No key.properties on this machine — keep `flutter run
                // --release` working. Not shippable (deploy.sh enforces).
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}

// Release builds leave dev-dependency plugins (integration_test) out of the
// compile, so the plugin registrant must not name them. `flutter build` writes
// a release registrant, but VS Code's Dart extension re-runs `pub get` when
// deploy.sh bumps pubspec.yaml or `flutter clean` drops .dart_tool, and that
// rewrites the registrant in debug form mid-build: "package
// dev.flutter.plugins.integration_test does not exist", hours into a bundle.
// Drop any dev-dependency plugin's block right before the release compile.
val stripDevPluginsFromRegistrant by tasks.registering {
    doLast {
        val registrant = file("src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java")
        val deps = file("../../.flutter-plugins-dependencies")
        if (!registrant.exists() || !deps.exists()) return@doLast
        @Suppress("UNCHECKED_CAST")
        val plugins = (groovy.json.JsonSlurper().parse(deps) as Map<String, Any?>)["plugins"]
            as Map<String, List<Map<String, Any?>>>
        val devNames = plugins["android"].orEmpty()
            .filter { it["dev_dependency"] == true }
            .map { it["name"] as String }
        val before = registrant.readText()
        val after = devNames.fold(before) { text, name ->
            text.replace(
                Regex("    try \\{\\n[^\\n]*\\n    \\} catch \\(Exception e\\) \\{\\n" +
                    "[^\\n]*plugin ${Regex.escape(name)}, [^\\n]*\\n    \\}\\n"),
                "",
            )
        }
        if (after != before) registrant.writeText(after)
    }
}
tasks.matching {
    it.name == "compileReleaseJavaWithJavac" || it.name == "compileReleaseKotlin"
}.configureEach { dependsOn(stripDevPluginsFromRegistrant) }

dependencies {
    // ContinueCredentialBridge — "Continue as @name" via Google Password
    // Manager. Same version google_sign_in_android pins, declared because this
    // module compiles against it directly.
    implementation("androidx.credentials:credentials:1.6.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.6.0")

    // FCM. Every push this app receives arrives through CallFcmService — call
    // wake-ups and ordinary notifications alike — as a data-only message we
    // render ourselves (ChatNotifications). There is no push SDK.
    implementation(platform("com.google.firebase:firebase-bom:33.7.0"))
    implementation("com.google.firebase:firebase-messaging")

    // VideoPlayerActivity — the OS video player a tapped video message opens.
    //
    // media3-exoplayer already arrives transitively via video_player_android,
    // but it is declared here anyway: this module compiles against it directly,
    // and a plugin's transitive graph is not a dependency contract — dropping
    // or upgrading video_player would break an unrelated Kotlin file with no
    // hint as to why. media3-ui (PlayerView, the transport controls) does NOT
    // come from anywhere else; video_player renders to a texture and ships no
    // UI at all.
    //
    // Keep this version in step with video_player_android's `exoplayerVersion`
    // (its android/build.gradle.kts pins it). Gradle resolves the two to the
    // highest of the pair, so a drift makes -ui and -exoplayer straddle a
    // release, which is exactly how you get a NoSuchMethodError at runtime
    // instead of a compile error here.
    // ShortcutManagerCompat / ShortcutInfoCompat / Person / IconCompat — the
    // Sharing Shortcuts API behind ShareShortcuts, which is what puts this
    // app's chats in the TOP ROW of the system share sheet rather than leaving
    // it as one more icon in the app row.
    //
    // Declared rather than inherited, for the same reason media3 is below: the
    // Flutter embedding pulls androidx.core in transitively, but a plugin's
    // transitive graph is not a dependency contract — and the symptom of losing
    // it is a Kotlin file that stops compiling with no hint as to why.
    //
    // A FLOOR, not a pin. flutter_webrtc already drags androidx.core 1.18.x in
    // (see the compileSdk note above) and Gradle resolves to the highest of the
    // pair, so this number is what the module is guaranteed to compile against
    // if that ever goes away — 1.13 is the line that ships `pushDynamicShortcut`
    // and the `FLAG_MATCH_PINNED` query ShareShortcuts.clear uses on sign-out.
    implementation("androidx.core:core-ktx:1.13.1")

    // ExifInterface — read the orientation tag BitmapFactory ignores, so a
    // notification's avatar is drawn the way up it was taken. See
    // ChatNotifications.uprightBitmap. Not transitively available: the
    // embedding pulls androidx.core, never this.
    implementation("androidx.exifinterface:exifinterface:1.3.7")

    // VideoGalleryActivity — the swipeable native gallery a video opens into
    // when it has a chat's media around it. ViewPager2 brings RecyclerView
    // with it; both are declared-by-use here, not inherited.
    implementation("androidx.viewpager2:viewpager2:1.1.0")
    implementation("androidx.recyclerview:recyclerview:1.3.2")

    val media3Version = "1.9.2"
    implementation("androidx.media3:media3-exoplayer:${media3Version}")
    implementation("androidx.media3:media3-ui:${media3Version}")
    // Transformer re-encodes a video over the upload cap (VideoShrink.kt);
    // effect brings Presentation, the resize it does on the way.
    implementation("androidx.media3:media3-transformer:${media3Version}")
    implementation("androidx.media3:media3-effect:${media3Version}")

    // Google Maps for chat location bubbles (MapSnapshotBridge, a lite-mode
    // snapshot) and the fullscreen map (MapViewFactory). play-services-base
    // arrives with it.
    implementation("com.google.android.gms:play-services-maps:19.2.0")
}
