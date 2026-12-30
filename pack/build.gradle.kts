plugins { id("com.android.application") version "8.7.3"; id("org.jetbrains.kotlin.android") version "2.0.21" }
android {
 compileOptions {sourceCompatibility=JavaVersion.VERSION_17;targetCompatibility=JavaVersion.VERSION_17}
 kotlinOptions {jvmTarget="17"}
 namespace="com.campus.campus_prism"
 compileSdk=35
 defaultConfig {
   minSdk=26
   targetSdk=35
   versionCode=29
   versionName="1.0.0-RC2"
   manifestPlaceholders["applicationName"]="android.app.Application"
 }
 sourceSets["main"].apply {
    java.setSrcDirs(listOf("../android/app/src/main/kotlin"))
    manifest.srcFile("../android/app/src/main/AndroidManifest.xml")
    res.srcDir("../android/app/src/main/res")
    assets.srcDir("stage/assets")
    providers.gradleProperty("privateAssets").orNull?.let { assets.srcDir(it) }
    jniLibs.srcDir("stage/lib")
 }
 packaging.jniLibs.keepDebugSymbols.add("**/*.so")
 buildTypes["release"].apply {
    signingConfig=signingConfigs.getByName("debug")
    isMinifyEnabled=false
 }
}
dependencies {
 implementation(files("stage/engine.jar"))
 implementation(fileTree("stage/deps") { include("*.jar","*.aar") })
}

// Only generated Flutter outputs. Preserve offline dependencies in stage/deps.
tasks.named<Delete>("clean") {
    delete("stage/assets", "stage/lib", "stage/engine.jar", "stage/full.so", "../out")
}
