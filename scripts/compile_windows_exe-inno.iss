; PulseDrop Inno Setup installer script
; Optional command-line overrides:
;   iscc /DSourceDir="..." /DOutputDir="..." /DIconFile="..." /DMyAppVersion="1.19.12" /DEnableSignTool .\scripts\compile_windows_exe-inno.iss

#ifndef MyAppName
  #define MyAppName "PulseDrop"
#endif
#ifndef MyAppVersion
  #define MyAppVersion "1.19.11"
#endif
#ifndef MyAppPublisher
  #define MyAppPublisher "PulseDrop"
#endif
#ifndef MyAppURL
  #define MyAppURL "https://github.com/MikeKen-Ken/localsend"
#endif
#ifndef MyAppExeName
  #define MyAppExeName "pulsedrop.exe"
#endif
#ifndef MyAppMsixHelper
  #define MyAppMsixHelper "pulsedrop_msix_helper.msix"
#endif
#ifndef SourceDir
  #define SourceDir "..\app\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\dist\inno"
#endif
#ifndef IconFile
  #define IconFile "..\app\assets\packaging\logo.ico"
#endif

[Setup]
; NOTE: The value of AppId uniquely identifies this application. Do not use the same AppId value in installers for other applications.
AppId={{ED53691C-D965-42EE-99A2-3B1E0209CE91}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequiredOverridesAllowed=dialog
OutputDir={#OutputDir}
OutputBaseFilename=PulseDrop-{#MyAppVersion}-windows-x86-64-setup
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma
SolidCompression=yes
WizardStyle=modern
#ifdef EnableSignTool
SignTool=MySignTool
#endif
ArchitecturesInstallIn64BitMode=x64compatible
ArchitecturesAllowed=x64compatible

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "armenian"; MessagesFile: "compiler:Languages\Armenian.isl"
Name: "brazilianportuguese"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"
Name: "bulgarian"; MessagesFile: "compiler:Languages\Bulgarian.isl"
Name: "catalan"; MessagesFile: "compiler:Languages\Catalan.isl"
Name: "corsican"; MessagesFile: "compiler:Languages\Corsican.isl"
Name: "czech"; MessagesFile: "compiler:Languages\Czech.isl"
Name: "danish"; MessagesFile: "compiler:Languages\Danish.isl"
Name: "dutch"; MessagesFile: "compiler:Languages\Dutch.isl"
Name: "finnish"; MessagesFile: "compiler:Languages\Finnish.isl"
Name: "french"; MessagesFile: "compiler:Languages\French.isl"
Name: "german"; MessagesFile: "compiler:Languages\German.isl"
Name: "hebrew"; MessagesFile: "compiler:Languages\Hebrew.isl"
Name: "hungarian"; MessagesFile: "compiler:Languages\Hungarian.isl"
Name: "icelandic"; MessagesFile: "compiler:Languages\Icelandic.isl"
Name: "italian"; MessagesFile: "compiler:Languages\Italian.isl"
Name: "japanese"; MessagesFile: "compiler:Languages\Japanese.isl"
Name: "norwegian"; MessagesFile: "compiler:Languages\Norwegian.isl"
Name: "polish"; MessagesFile: "compiler:Languages\Polish.isl"
Name: "portuguese"; MessagesFile: "compiler:Languages\Portuguese.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"
Name: "slovak"; MessagesFile: "compiler:Languages\Slovak.isl"
Name: "slovenian"; MessagesFile: "compiler:Languages\Slovenian.isl"
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "turkish"; MessagesFile: "compiler:Languages\Turkish.isl"
Name: "ukrainian"; MessagesFile: "compiler:Languages\Ukrainian.isl"
Name: "chinesesimplified"; MessagesFile: ".\Languages\ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; Remove legacy Stage 1 executable and helper artifacts when upgrading in place.
Type: files; Name: "{app}\localsend_app.exe"
Type: files; Name: "{app}\localsend_app.exe.manifest"
Type: files; Name: "{app}\localsend_msix_helper.msix"

[Files]
Source: "{#SourceDir}\{#MyAppExeName}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\{#MyAppExeName}.manifest"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#SourceDir}\{#MyAppMsixHelper}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\install_msix_helper.ps1"; DestDir: "{app}"; Flags: ignoreversion
; NOTE: Do not overwrite an existing portable settings.json when upgrading in place.

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
; Only install the MSIX helper package once signed (see docs/RELEASE_TODO.md REL-003).
#ifdef EnableMsixHelperInstall
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File "".\install_msix_helper.ps1"""; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent
#endif

[UninstallRun]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -Command ""$pkg = Get-AppxPackage -Name 'com.pulsedrop.app' -ErrorAction SilentlyContinue; if ($pkg) { Remove-AppxPackage -Package $pkg.PackageFullName }"""; WorkingDir: "{app}"; Flags: nowait

[Code]
const
  LegacyUninstallKey = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{00809252-FEC6-448E-83B4-E7F55AE7E47D}_is1';

function NormalizeDir(const Path: string): string;
begin
  Result := Lowercase(RemoveBackslashUnlessRoot(Trim(Path)));
end;

procedure CleanupLegacyUninstallKeyForSameDir(RootKey: Integer; const KeyPath, InstallDir: string);
var
  LegacyLocation: string;
  LegacyExeIcon: string;
  TargetDir: string;
  ExpectedOldExe: string;
begin
  TargetDir := NormalizeDir(InstallDir);
  if TargetDir = '' then Exit;
  ExpectedOldExe := AddBackslash(TargetDir) + 'localsend_app.exe';

  if not RegKeyExists(RootKey, KeyPath) then Exit;

  if RegQueryStringValue(RootKey, KeyPath, 'InstallLocation', LegacyLocation) then
  begin
    if NormalizeDir(LegacyLocation) = TargetDir then
    begin
      RegDeleteKeyIncludingSubkeys(RootKey, KeyPath);
      Exit;
    end;
  end;

  if RegQueryStringValue(RootKey, KeyPath, 'DisplayIcon', LegacyExeIcon) then
  begin
    if Pos(ExpectedOldExe, Lowercase(LegacyExeIcon)) = 1 then
      RegDeleteKeyIncludingSubkeys(RootKey, KeyPath);
  end;
end;

procedure MigrateLegacyRunEntries(const InstallDir, NewExePath: string);
var
  RunKey: string;
  LegacyExe: string;
  OldValue: string;
  NewValue: string;
  KeyNames: TArrayOfString;
  I: Integer;
begin
  RunKey := 'Software\Microsoft\Windows\CurrentVersion\Run';
  LegacyExe := Lowercase(AddBackslash(RemoveBackslashUnlessRoot(InstallDir)) + 'localsend_app.exe');
  if not RegGetValueNames(HKCU, RunKey, KeyNames) then Exit;

  for I := 0 to GetArrayLength(KeyNames) - 1 do
  begin
    if (CompareText(KeyNames[I], 'LocalSend') = 0) or (CompareText(KeyNames[I], 'PulseDrop') = 0) then
    begin
      if RegQueryStringValue(HKCU, RunKey, KeyNames[I], OldValue) then
      begin
        if Pos(LegacyExe, Lowercase(OldValue)) > 0 then
        begin
          NewValue := '"' + NewExePath + '"';
          if Pos('--hidden', Lowercase(OldValue)) > 0 then
            NewValue := NewValue + ' --hidden';
          RegWriteStringValue(HKCU, RunKey, 'PulseDrop', NewValue);
          if CompareText(KeyNames[I], 'LocalSend') = 0 then
            RegDeleteValue(HKCU, RunKey, 'LocalSend');
        end;
      end;
    end;
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  InstallDir: string;
  NewExePath: string;
begin
  if CurStep = ssPostInstall then
  begin
    InstallDir := ExpandConstant('{app}');
    NewExePath := ExpandConstant('{app}\{#MyAppExeName}');
    // Only remove legacy LocalSend uninstall entry when upgrading the exact same directory.
    CleanupLegacyUninstallKeyForSameDir(HKLM, LegacyUninstallKey, InstallDir);
    CleanupLegacyUninstallKeyForSameDir(HKCU, LegacyUninstallKey, InstallDir);
    if IsWin64 then
      CleanupLegacyUninstallKeyForSameDir(HKLM32, LegacyUninstallKey, InstallDir);
    MigrateLegacyRunEntries(InstallDir, NewExePath);
  end;
end;
