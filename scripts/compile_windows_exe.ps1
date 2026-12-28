$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $repoRoot

.\scripts\compile_windows_msix_helper.ps1

$appDir = Join-Path $repoRoot "app"
$releaseDir = Join-Path $appDir "build\windows\x64\runner\Release"
$stageDir = Join-Path $repoRoot "dist\inno-stage"
$outputDir = Join-Path $repoRoot "dist\inno"

Push-Location $appDir
try {
    $flutterCmd = if (Get-Command fvm -ErrorAction SilentlyContinue) { "fvm" } else { "flutter" }
    if ($flutterCmd -eq "fvm") {
        fvm flutter clean
        fvm flutter pub get
        fvm flutter build windows
    } else {
        flutter clean
        flutter pub get
        flutter build windows
    }
} finally {
    Pop-Location
}

if (Test-Path -LiteralPath $stageDir) {
    Remove-Item -LiteralPath $stageDir -Force -Recurse
}
New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
Copy-Item -Path (Join-Path $releaseDir "*") -Destination $stageDir -Recurse
Copy-Item -Path (Join-Path $repoRoot "scripts\windows\x64\*") -Destination $stageDir -Recurse

if (Test-Path -LiteralPath $outputDir) {
    Remove-Item -LiteralPath $outputDir -Force -Recurse
}
New-Item -ItemType Directory -Force -Path $outputDir | Out-Null

$pubspecPath = Join-Path $appDir "pubspec.yaml"
$versionLine = Select-String -Path $pubspecPath -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)' | Select-Object -First 1
$appVersion = if ($versionLine) { $versionLine.Matches[0].Groups[1].Value } else { "1.19.11" }
$iconFile = Join-Path $appDir "assets\packaging\logo.ico"

iscc "/DSourceDir=$stageDir" "/DOutputDir=$outputDir" "/DIconFile=$iconFile" "/DMyAppVersion=$appVersion" .\scripts\compile_windows_exe-inno.iss

Write-Output "Generated Windows exe installer in $outputDir"
