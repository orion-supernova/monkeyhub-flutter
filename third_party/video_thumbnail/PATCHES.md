# video_thumbnail 0.5.6, vendored

V1 `android/build.gradle`: no `jcenter()` (removed in Gradle 9), no own AGP
classpath, `compileSdk`/`minSdk`/`lint` spelled for AGP 9. No source change; the
example app is left out. Drop this copy when upstream builds on Gradle 9.
