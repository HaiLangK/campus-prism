$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
flutter.bat pub get
if($LASTEXITCODE){throw 'pub get failed'}
flutter.bat assemble --no-version-check --output=out "-dTargetFile=lib/main.dart" "-dTargetPlatform=android" "-dBuildMode=release" "-dAndroidArchs=android-arm64 android-x64 android-arm" "-dMinSdkVersion=26" android_aot_bundle_release_android-arm64 android_aot_bundle_release_android-x64 android_aot_bundle_release_android-arm
if($LASTEXITCODE){throw 'Flutter assemble failed'}
python stage.py
if($LASTEXITCODE){throw 'Engine staging failed'}
gradle.bat -p pack assembleRelease
if($LASTEXITCODE){throw 'Android packaging failed'}
