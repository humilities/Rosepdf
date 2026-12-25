# Build RosePDF for Windows (Rust rose_core DLL + Flutter Desktop)
param(
    [ValidateSet("debug", "release")]
    [string]$Mode = "release"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

Write-Host "==> [1/4] Verifying Prussian Blossom WCAG contrast..." -ForegroundColor Cyan
python "$RepoRoot\scripts\verify_theme.py"

Write-Host "==> [2/4] Building Rust rose_core ($Mode)..." -ForegroundColor Cyan
Push-Location "$RepoRoot\rust\rose_core"
if ($Mode -eq "release") {
    cargo build --release
    $DllSrc = "$RepoRoot\rust\rose_core\target\release\rose_core.dll"
} else {
    cargo build
    $DllSrc = "$RepoRoot\rust\rose_core\target\debug\rose_core.dll"
}
Pop-Location

Write-Host "==> [3/4] Building Flutter Windows app ($Mode)..." -ForegroundColor Cyan
Push-Location "$RepoRoot\app"
if ($Mode -eq "release") {
    flutter build windows --release
    $RunnerDir = "$RepoRoot\app\build\windows\x64\runner\Release"
} else {
    flutter build windows --debug
    $RunnerDir = "$RepoRoot\app\build\windows\x64\runner\Debug"
}
Pop-Location

Write-Host "==> [4/4] Bundling rose_core.dll into $RunnerDir..." -ForegroundColor Cyan
Copy-Item -Force $DllSrc "$RunnerDir\rose_core.dll"

Write-Host "Done! Launch: $RunnerDir\rosepdf.exe" -ForegroundColor Green
