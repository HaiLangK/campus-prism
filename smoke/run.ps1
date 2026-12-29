Push-Location $PSScriptRoot
try {
New-Item -ItemType Directory -Force -Path classes,dex | Out-Null
$bt="$env:ANDROID_HOME/build-tools/35.0.1"
$android="$env:ANDROID_HOME/platforms/android-35/android.jar"
$classDir=Join-Path $PSScriptRoot 'classes/com/campus/previewtest'
if(Test-Path $classDir){Get-ChildItem -LiteralPath $classDir -Filter 'InboxTest*.class' -File | Remove-Item}
javac -encoding UTF-8 -source 8 -target 8 -classpath $android -d classes InboxTest.java
if($LASTEXITCODE){throw 'Instrumentation command failed'}
$fixtureClasses=(Get-ChildItem -LiteralPath $classDir -Filter 'InboxTest*.class' -File).FullName
& "$bt/d8.bat" --lib $android --min-api 26 --output dex $fixtureClasses
if($LASTEXITCODE){throw 'Instrumentation command failed'}
& "$bt/aapt.exe" package -f -M AndroidManifest.xml -I $android -F instrument.apk
if($LASTEXITCODE){throw 'Instrumentation command failed'}
jar uf instrument.apk -C dex classes.dex
if($LASTEXITCODE){throw 'Instrumentation command failed'}
& "$bt/apksigner.bat" sign --ks "$env:USERPROFILE/.android/debug.keystore" --ks-pass pass:android instrument.apk
if($LASTEXITCODE){throw 'Instrumentation command failed'}
adb -s emulator-5584 install -r -t instrument.apk
if($LASTEXITCODE){throw 'Instrumentation command failed'}
adb -s emulator-5584 shell am instrument -w com.campus.previewtest/.InboxTest
if($LASTEXITCODE){throw 'Instrumentation command failed'}
} finally { Pop-Location }
