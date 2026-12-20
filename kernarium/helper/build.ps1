# SPDX-License-Identifier: GPL-2.0-or-later
# usage: build.ps1 SOURCE-DIR OUTPUT.apk KEYSTORE   (JAVA_HOME and ANDROID_HOME set)
# The keystore is the maker's own (its password in IDROID_HELPER_PASS) and is never in this repository.
param([string]$Source, [string]$Output, [string]$Keystore)
$ErrorActionPreference = 'Stop'
$tools = "$env:ANDROID_HOME\build-tools\37.0.0"
$jar = "$env:ANDROID_HOME\platforms\android-37.0\android.jar"
$work = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid())
New-Item -ItemType Directory $work | Out-Null
function Step { if ($LASTEXITCODE -ne 0) { throw "step failed" } }
$res = @()
if (Test-Path "$Source\res") { & "$tools\aapt2.exe" compile --dir "$Source\res" -o "$work\res.zip"; Step; $res = @("$work\res.zip") }
& "$tools\aapt2.exe" link -I $jar --manifest "$Source\AndroidManifest.xml" -o "$work\a.apk" --java "$work\r" @res; Step
& "$env:JAVA_HOME\bin\javac.exe" -source 17 -target 17 -nowarn -classpath $jar -d "$work\c" (Get-ChildItem "$Source\src", "$work\r" -Recurse -Filter *.java).FullName; Step
& "$env:JAVA_HOME\bin\java.exe" -cp "$tools\lib\d8.jar" com.android.tools.r8.D8 --release --min-api 34 --lib $jar --output $work (Get-ChildItem "$work\c" -Recurse -Filter *.class).FullName; Step
Push-Location $work
& "$env:JAVA_HOME\bin\jar.exe" -uf0 a.apk classes.dex; $code = $LASTEXITCODE
Pop-Location
if ($code -ne 0) { throw "jar failed" }
& "$tools\zipalign.exe" -f 4 "$work\a.apk" "$work\b.apk"; Step
& "$env:JAVA_HOME\bin\java.exe" -jar "$tools\lib\apksigner.jar" sign --ks $Keystore --ks-pass env:IDROID_HELPER_PASS --v4-signing-enabled false --out $Output "$work\b.apk"; Step
Remove-Item -Recurse -Force $work
Get-Item $Output | Select-Object FullName, Length
