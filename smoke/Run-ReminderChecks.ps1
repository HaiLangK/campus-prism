# Run only on a dedicated, offline AVD containing synthetic data.
# Install the target APK first. The test APK must use the same signing certificate.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^emulator-[0-9]+$')][string]$Serial,
    [string[]]$Stage = @(),
    [ValidateSet('ranges96','health94','safety94','audit92','thread92','forward92','change92','inbox94r2','plans90','auto90')][string]$Fixture = 'health94',
    [switch]$SkipBuild
)
$ErrorActionPreference = 'Stop'
$adb = Join-Path $env:ANDROID_HOME 'platform-tools/adb.exe'
$tools = Join-Path $env:ANDROID_HOME 'build-tools/35.0.1'
$android = Join-Path $env:ANDROID_HOME 'platforms/android-35/android.jar'
function Invoke-PrismTestAdb {
    $value = & $adb -s $Serial @args
    if ($LASTEXITCODE) { throw "ADB command failed for $Serial" }
    $value
}
if ((Invoke-PrismTestAdb shell getprop ro.kernel.qemu).Trim() -ne '1' -or
    (Invoke-PrismTestAdb shell settings get global airplane_mode_on).Trim() -ne '1') {
    throw 'Select an offline emulator with airplane mode enabled.'
}
$build = Join-Path $PSScriptRoot "../build/smoke94/$Fixture"
if (!$SkipBuild) {
    New-Item -ItemType Directory -Force -Path $build | Out-Null
    Push-Location $build
    try {
        New-Item -ItemType Directory -Force -Path classes,dex | Out-Null
        & javac -encoding UTF-8 --release 8 -classpath $android -d classes "$PSScriptRoot/fixtures/$Fixture/InboxTest.java"
        if ($LASTEXITCODE) { throw 'javac failed' }
        & "$tools/d8.bat" --lib $android --min-api 26 --output dex @(Get-ChildItem classes/com/campus/previewtest/InboxTest*.class -File | ForEach-Object FullName)
        if ($LASTEXITCODE) { throw 'd8 failed' }
        & "$tools/aapt.exe" package -f -M "$PSScriptRoot/AndroidManifest.xml" -I $android -F instrument.apk
        if ($LASTEXITCODE) { throw 'aapt failed' }
        & jar uf instrument.apk -C dex classes.dex
        if ($LASTEXITCODE) { throw 'jar failed' }
        & "$tools/apksigner.bat" sign --ks "$env:USERPROFILE/.android/debug.keystore" --ks-pass pass:android instrument.apk
        if ($LASTEXITCODE) { throw 'test APK signing failed' }
        Invoke-PrismTestAdb install -r -t instrument.apk
    } finally { Pop-Location }
}
foreach ($item in $Stage) {
    if ($item -notmatch '^[a-zA-Z0-9]+$') { throw 'Invalid test name' }
    $log = Invoke-PrismTestAdb shell am instrument -w -e stage $item com.campus.previewtest/.InboxTest
    $log
    if (($log -join ' ') -notmatch 'INSTRUMENTATION_CODE: -1') { throw "Failed $item" }
}
