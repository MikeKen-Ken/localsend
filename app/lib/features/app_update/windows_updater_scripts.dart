/// Windows self-update scripts. Keep ASCII so PowerShell 5.1 can parse them.
const windowsUpdaterScript = '''
param(
  [Parameter(Mandatory = \$true)][string]\$InstallDir,
  [Parameter(Mandatory = \$true)][string]\$SourceDir,
  [Parameter(Mandatory = \$true)][string]\$ExePath,
  [Parameter(Mandatory = \$true)][int]\$TargetPid,
  [string]\$OldExePath = '',
  [string]\$LogPath = '',
  [string]\$ReceiptPath = '',
  [switch]\$SkipLaunch
)
\$ErrorActionPreference = 'Stop'
\$log = if ([string]::IsNullOrWhiteSpace(\$LogPath)) {
  Join-Path \$env:TEMP ("pulsedrop_updater_" + \$TargetPid + ".log")
} else {
  \$LogPath
}
function Write-Log([string]\$msg) {
  \$logParent = Split-Path -Parent \$log
  if (-not [string]::IsNullOrWhiteSpace(\$logParent) -and -not (Test-Path -LiteralPath \$logParent)) {
    New-Item -ItemType Directory -Path \$logParent -Force | Out-Null
  }
  \$line = ("[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), \$msg)
  Add-Content -LiteralPath \$log -Value \$line -Encoding UTF8
}
function Get-CanonicalPath([string]\$Path) {
  return (Get-Item -LiteralPath \$Path).FullName.TrimEnd('\\')
}
function Get-RelativePathFrom([string]\$Root, [string]\$FullPath) {
  \$rootUri = New-Object System.Uri ((\$Root.TrimEnd('\\') + '\\'))
  \$fileUri = New-Object System.Uri \$FullPath
  if (-not \$rootUri.IsBaseOf(\$fileUri)) {
    throw "File not under source dir: \$FullPath"
  }
  return [Uri]::UnescapeDataString(\$rootUri.MakeRelativeUri(\$fileUri).ToString()).Replace('/', '\\')
}
function Copy-FileWithRetry([string]\$From, [string]\$To) {
  \$attempt = 0
  while (\$true) {
    try {
      Copy-Item -LiteralPath \$From -Destination \$To -Force
      return
    } catch {
      \$attempt++
      if (\$attempt -ge 10) { throw }
      Start-Sleep -Milliseconds 500
    }
  }
}
\$failed = \$false
try {
  Write-Log "Waiting for process exit PID=\$TargetPid"
  \$deadline = (Get-Date).AddSeconds(90)
  while ((Get-Date) -lt \$deadline) {
    if (-not (Get-Process -Id \$TargetPid -ErrorAction SilentlyContinue)) { break }
    Start-Sleep -Milliseconds 400
  }
  Start-Sleep -Seconds 2
  \$InstallDir = Get-CanonicalPath \$InstallDir
  \$SourceDir = Get-CanonicalPath \$SourceDir
  \$ExePath = [System.IO.Path]::GetFullPath(\$ExePath)
  Write-Log "InstallDir=\$InstallDir"
  Write-Log "SourceDir=\$SourceDir"
  \$n = 0
  Get-ChildItem -LiteralPath \$SourceDir -Recurse -File | ForEach-Object {
    \$rel = Get-RelativePathFrom \$SourceDir \$_.FullName
    if ([string]::IsNullOrWhiteSpace(\$rel)) { return }
    \$dest = Join-Path \$InstallDir \$rel
    if (\$rel -ieq 'settings.json' -and (Test-Path -LiteralPath \$dest)) {
      Write-Log "Preserving existing settings.json"
      return
    }
    \$destParent = Split-Path -Parent \$dest
    if (-not (Test-Path -LiteralPath \$destParent)) {
      New-Item -ItemType Directory -Path \$destParent -Force | Out-Null
    }
    Copy-FileWithRetry \$_.FullName \$dest
    \$n++
  }
  if (\$n -le 0) { throw "No files copied from source dir" }
  if (-not (Test-Path -LiteralPath \$ExePath)) { throw "Exe missing after copy: \$ExePath" }
  if (-not [string]::IsNullOrWhiteSpace(\$OldExePath)) {
    \$oldFull = [System.IO.Path]::GetFullPath(\$OldExePath)
    \$installPrefix = \$InstallDir.TrimEnd('\\') + '\\'
    if (-not \$oldFull.Equals(\$ExePath, [StringComparison]::OrdinalIgnoreCase) -and \$oldFull.StartsWith(\$installPrefix, [StringComparison]::OrdinalIgnoreCase)) {
      Write-Log "Cleaning legacy exe: \$oldFull"
      Remove-Item -LiteralPath \$oldFull -Force -ErrorAction SilentlyContinue
      Remove-Item -LiteralPath (\$oldFull + '.manifest') -Force -ErrorAction SilentlyContinue
      Remove-Item -LiteralPath (Join-Path \$InstallDir 'localsend_msix_helper.msix') -Force -ErrorAction SilentlyContinue
      try {
        \$runPath = 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run'
        if (Test-Path -LiteralPath \$runPath) {
          \$props = Get-ItemProperty -LiteralPath \$runPath -ErrorAction SilentlyContinue
          foreach (\$keyName in @('LocalSend', 'PulseDrop')) {
            \$val = \$null
            if (\$props -and \$props.PSObject.Properties[\$keyName]) {
              \$val = [string]\$props.PSObject.Properties[\$keyName].Value
            }
            if (-not [string]::IsNullOrWhiteSpace(\$val) -and \$val.IndexOf(\$oldFull, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
              \$suffix = ''
              if (\$val -match '--hidden') { \$suffix = ' --hidden' }
              Set-ItemProperty -LiteralPath \$runPath -Name 'PulseDrop' -Value ('"' + \$ExePath + '"' + \$suffix) -ErrorAction SilentlyContinue
              if (\$keyName -eq 'LocalSend') {
                Remove-ItemProperty -LiteralPath \$runPath -Name 'LocalSend' -ErrorAction SilentlyContinue
              }
            }
          }
        }
      } catch {
        Write-Log ("Run key migration warning: " + \$_.Exception.Message)
      }
      try {
        if (-not [string]::IsNullOrWhiteSpace(\$env:APPDATA)) {
          \$sendToDir = Join-Path \$env:APPDATA 'Microsoft\\Windows\\SendTo'
          if (Test-Path -LiteralPath \$sendToDir) {
            \$wsh = New-Object -ComObject WScript.Shell
            \$legacyLnk = Join-Path \$sendToDir 'LocalSend.lnk'
            \$pulseLnk = Join-Path \$sendToDir 'PulseDrop.lnk'
            \$matchesOld = {
              param([string]\$lnkFile)
              if (-not (Test-Path -LiteralPath \$lnkFile)) { return \$false }
              \$sc = \$wsh.CreateShortcut(\$lnkFile)
              \$tp = [string]\$sc.TargetPath
              if ([string]::IsNullOrWhiteSpace(\$tp)) { return \$false }
              try {
                return [System.IO.Path]::GetFullPath(\$tp).Equals(\$oldFull, [StringComparison]::OrdinalIgnoreCase)
              } catch {
                return \$false
              }
            }
            \$pulseMatched = & \$matchesOld \$pulseLnk
            \$legacyMatched = & \$matchesOld \$legacyLnk
            if (\$pulseMatched -or \$legacyMatched) {
              \$pulseSc = \$wsh.CreateShortcut(\$pulseLnk)
              \$pulseSc.TargetPath = \$ExePath
              \$pulseSc.Save()
              if (\$legacyMatched) {
                Remove-Item -LiteralPath \$legacyLnk -Force -ErrorAction SilentlyContinue
              }
            }
          }
        }
      } catch {
        Write-Log ("SendTo migration warning: " + \$_.Exception.Message)
      }
    }
  }
  Write-Log "Copied \$n files"
  if (-not [string]::IsNullOrWhiteSpace(\$ReceiptPath)) {
    \$receiptParent = Split-Path -Parent \$ReceiptPath
    if (-not [string]::IsNullOrWhiteSpace(\$receiptParent) -and -not (Test-Path -LiteralPath \$receiptParent)) {
      New-Item -ItemType Directory -Path \$receiptParent -Force | Out-Null
    }
    Set-Content -LiteralPath \$ReceiptPath -Value 'ok' -Encoding UTF8
  }
  if (\$SkipLaunch) { Write-Log "SkipLaunch" }
  Remove-Item -LiteralPath \$SourceDir -Recurse -Force -ErrorAction SilentlyContinue
} catch {
  Write-Log ("Update failed: " + \$_.Exception.Message)
  \$failed = \$true
} finally {
  Remove-Item -LiteralPath \$PSCommandPath -Force -ErrorAction SilentlyContinue
}
if (\$failed) { exit 1 }
''';

const windowsRelaunchScript = '''
param(
  [Parameter(Mandatory = \$true)][string]\$InstallDir,
  [Parameter(Mandatory = \$true)][string]\$ExePath,
  [Parameter(Mandatory = \$true)][int]\$TargetPid,
  [string]\$LogPath = '',
  [string]\$UpdaterLogPath = ''
)
\$ErrorActionPreference = 'Stop'
\$log = if ([string]::IsNullOrWhiteSpace(\$LogPath)) {
  Join-Path \$env:TEMP ("pulsedrop_relaunch_" + \$TargetPid + ".log")
} else {
  \$LogPath
}
\$updLog = if ([string]::IsNullOrWhiteSpace(\$UpdaterLogPath)) {
  Join-Path \$env:TEMP ("pulsedrop_updater_" + \$TargetPid + ".log")
} else {
  \$UpdaterLogPath
}
function Write-Log([string]\$msg) {
  \$logParent = Split-Path -Parent \$log
  if (-not [string]::IsNullOrWhiteSpace(\$logParent) -and -not (Test-Path -LiteralPath \$logParent)) {
    New-Item -ItemType Directory -Path \$logParent -Force | Out-Null
  }
  \$line = ("[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), \$msg)
  Add-Content -LiteralPath \$log -Value \$line -Encoding UTF8
}
function Start-PulseDropApp([string]\$Exe, [string]\$Dir) {
  if (-not (Test-Path -LiteralPath \$Exe)) { return }
  \$running = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
    \$_.Path -and \$_.Path.Equals(\$Exe, [StringComparison]::OrdinalIgnoreCase)
  })
  if (\$running.Count -gt 0) {
    Write-Log "Already running"
    return
  }
  Write-Log "Launch \$Exe cwd=\$Dir"
  \$d = \$Dir.TrimEnd('\\')
  Start-Process -FilePath \$Exe -WorkingDirectory \$d
}
try {
  Write-Log "Waiting for process exit PID=\$TargetPid"
  \$deadline = (Get-Date).AddSeconds(90)
  while ((Get-Date) -lt \$deadline) {
    if (-not (Get-Process -Id \$TargetPid -ErrorAction SilentlyContinue)) { break }
    Start-Sleep -Milliseconds 400
  }
  \$deadline = (Get-Date).AddSeconds(180)
  while ((Get-Date) -lt \$deadline) {
    if (Test-Path -LiteralPath \$updLog) {
      \$text = Get-Content -LiteralPath \$updLog -Raw -ErrorAction SilentlyContinue
      if (\$text -and (\$text -match 'Copied \\d+ files' -or \$text -match 'Update failed' -or \$text -match 'SkipLaunch')) {
        break
      }
    }
    Start-Sleep -Milliseconds 400
  }
  Start-Sleep -Seconds 1
  Start-PulseDropApp \$ExePath \$InstallDir
  Write-Log "Done"
} catch {
  Write-Log ("Relaunch failed: " + \$_.Exception.Message)
  try { Start-PulseDropApp \$ExePath \$InstallDir } catch { }
} finally {
  Remove-Item -LiteralPath \$PSCommandPath -Force -ErrorAction SilentlyContinue
}
''';
