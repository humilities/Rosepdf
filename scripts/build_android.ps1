# Build RosePDF ARM64 Release APK for OPPO Pad 5 / Android Tablets
# Cross-compiles Rust rose_core -> librose_core.so (arm64-v8a) and packages Flutter APK.
param(
    [switch]$Install
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

$AndroidHome = if ($env:ANDROID_HOME) {
    $env:ANDROID_HOME
} else {
    "$env:USERPROFILE\scoop\apps\android-clt\current"
}
$env:ANDROID_HOME = $AndroidHome
$env:PATH = "$AndroidHome\cmdline-tools\latest\bin;$AndroidHome\platform-tools;$env:USERPROFILE\scoop\apps\flutter\current\bin;$env:PATH"

# Forward active HTTP_PROXY / HTTPS_PROXY env vars to Java/Gradle Wrapper automatically.
$ProxyUrl = if ($env:HTTPS_PROXY) { $env:HTTPS_PROXY } elseif ($env:HTTP_PROXY) { $env:HTTP_PROXY } else { $null }
if ($ProxyUrl) {
    try {
        $uri = [Uri]$ProxyUrl
        $proxyOpts = "-Dhttp.proxyHost=$($uri.Host) -Dhttp.proxyPort=$($uri.Port) -Dhttps.proxyHost=$($uri.Host) -Dhttps.proxyPort=$($uri.Port)"
        $env:GRADLE_OPTS = if ($env:GRADLE_OPTS) { "$($env:GRADLE_OPTS) $proxyOpts" } else { $proxyOpts }
        Write-Host "==> Forwarding active proxy $($uri.Host):$($uri.Port) to Gradle" -ForegroundColor DarkGray
    } catch {}
}

$NdkRoot = "$AndroidHome\ndk\28.2.13676358"
if (-not (Test-Path $NdkRoot)) {
    $NdkCandidate = Get-ChildItem "$AndroidHome\ndk" -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
    if (-not $NdkCandidate) {
        throw "Android NDK not found under $AndroidHome\ndk"
    }
    $NdkRoot = $NdkCandidate.FullName
}
$NdkBin = "$NdkRoot\toolchains\llvm\prebuilt\windows-x86_64\bin"

Write-Host "==> [1/4] Verifying Prussian Blossom WCAG contrast..." -ForegroundColor Cyan
python "$RepoRoot\scripts\verify_theme.py"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "==> [2/4] Cross-compiling Rust rose_core (aarch64-linux-android)..." -ForegroundColor Cyan
$Clang = "$NdkBin\aarch64-linux-android24-clang.cmd"
$Ar = "$NdkBin\llvm-ar.exe"
$env:CC_aarch64_linux_android = $Clang
$env:AR_aarch64_linux_android = $Ar
$env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER = $Clang

Push-Location "$RepoRoot\rust\rose_core"
cargo build --release --target aarch64-linux-android
$RustExit = $LASTEXITCODE
Pop-Location
if ($RustExit -ne 0) { exit $RustExit }

$JniDir = "$RepoRoot\app\android\app\src\main\jniLibs\arm64-v8a"
New-Item -ItemType Directory -Force -Path $JniDir | Out-Null
Copy-Item -Force "$RepoRoot\rust\rose_core\target\aarch64-linux-android\release\librose_core.so" "$JniDir\librose_core.so"

Write-Host "==> [3/4] Building Flutter Android ARM64 Release APK..." -ForegroundColor Cyan
Push-Location "$RepoRoot\app"
flutter build apk --release --target-platform android-arm64
$FlutterExit = $LASTEXITCODE
Pop-Location
if ($FlutterExit -ne 0) { exit $FlutterExit }

$ApkPath = "$RepoRoot\app\build\app\outputs\flutter-apk\app-release.apk"
$SizeMB = [math]::Round((Get-Item $ApkPath).Length / 1MB, 1)
Write-Host "==> [4/4] Done! APK ($SizeMB MB): $ApkPath" -ForegroundColor Green

if ($Install) {
    Write-Host "==> Installing APK via adb..." -ForegroundColor Cyan
    adb install -r $ApkPath
}
