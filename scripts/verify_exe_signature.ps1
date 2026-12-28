$kitsRoot = Join-Path ${env:ProgramFiles(x86)} "Windows Kits\10\bin"
$signtool = Get-Command signtool.exe -ErrorAction SilentlyContinue
if ($signtool) {
    $signtoolPath = $signtool.Source
} else {
    $found = Get-ChildItem -Path $kitsRoot -Recurse -Filter "signtool.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\x64\\' } |
        Sort-Object FullName -Descending |
        Select-Object -First 1
    if (-not $found) {
        throw "signtool.exe not found. Install the Windows 10/11 SDK."
    }
    $signtoolPath = $found.FullName
}

$exePath = "app\build\windows\x64\runner\Release\pulsedrop.exe"
if (-not (Test-Path -LiteralPath $exePath)) {
    $exePath = "build\windows\x64\runner\Release\pulsedrop.exe"
}
& $signtoolPath verify /pa $exePath
