; Inno Setup script for Config Editor
; 1. Build the app first with build.bat, or the Nuitka command in docs\BUILDING.md (creates dist\ConfigEditor)
; 2. Compile this file with ISCC.exe, or open it in Inno Setup Compiler and press Compile (Ctrl+F9)
; 3. Output: installer\ConfigEditor-Setup-<version>.exe

#define AppName      "Config Editor"
#define AppVersion   "1.1.0"
#define AppPublisher "Config Editor"
#define AppURL       "https://discord.gg/KSdJpRMt93"
#define AppExe       "ConfigEditor.exe"

[Setup]
AppId={{7A1C2E9B-4F0D-4B6E-9C3A-2D5E8F1A6C40}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
VersionInfoVersion={#AppVersion}
VersionInfoProductVersion={#AppVersion}
VersionInfoDescription={#AppName} Setup
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}
AppUpdatesURL={#AppURL}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
UninstallDisplayIcon={app}\{#AppExe}
OutputDir=installer
OutputBaseFilename=ConfigEditor-Setup-{#AppVersion}
SetupIconFile=app_icon.ico
Compression=zip
SolidCompression=no
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequiredOverridesAllowed=dialog
PrivilegesRequired=lowest
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[InstallDelete]
; 1.0.0 kept its libraries in an _internal folder. 1.1.0 has none, so an upgrade clears it
; rather than leaving 120 MB of unused files behind.
Type: filesandordirs; Name: "{app}\_internal"

[Files]
Source: "dist\ConfigEditor\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#StringChange(AppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; app log, in the user's local app data from 1.1
Type: files; Name: "{localappdata}\ConfigEditor\apex_editor.log"
; Qt's compiled copy of the interface files
Type: filesandordirs; Name: "{localappdata}\ConfigEditor\cache"
Type: dirifempty; Name: "{localappdata}\ConfigEditor"
; where 1.0.0 wrote it, next to the exe
Type: files; Name: "{app}\_internal\apex_editor.log"
