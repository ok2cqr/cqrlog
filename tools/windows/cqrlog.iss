; Inno Setup script for the Windows installer of CQRLOG.
;
; Input is the tree made by tools/windows/stage.sh. Build with
;   ISCC.exe /DStageDir=<stage dir> /DOutputDir=<output dir> cqrlog.iss
;
; The user's logs and settings live in %LOCALAPPDATA%\cqrlog; the installer
; neither creates nor removes them, so uninstalling keeps the logs.

#ifndef StageDir
  #define StageDir "stage"
#endif
#ifndef OutputDir
  #define OutputDir "."
#endif

; version.txt is written by stage.sh from src/uVersion.pas
#define VersionFile FileOpen(AddBackslash(StageDir) + "version.txt")
#define AppVersion Trim(FileRead(VersionFile))
#expr FileClose(VersionFile)

[Setup]
; never change the AppId: Windows uses it to find the installation to upgrade
AppId={{71AA12F7-0AA0-4597-9881-E3E0E132899B}
AppName=CQRLOG
AppVersion={#AppVersion}
AppVerName=CQRLOG {#AppVersion}
AppPublisher=Petr Hlozek, OK2CQR
AppPublisherURL=https://cqrlog.ok2cqr.com
AppSupportURL=https://cqrlog.ok2cqr.com
DefaultDirName={autopf}\CQRLOG
DefaultGroupName=CQRLOG
DisableProgramGroupPage=yes
LicenseFile={#StageDir}\COPYING.txt
SetupIconFile={#StageDir}\cqrlog.ico
UninstallDisplayIcon={app}\bin\cqrlog.exe
OutputDir={#OutputDir}
OutputBaseFilename=cqrlog-{#AppVersion}-win64-setup
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
; for all users by default; the dialog offers "only for me" without admin rights
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog
; a running cqrlog.exe (or rigctld.exe) is closed before files are replaced
CloseApplications=yes
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "czech"; MessagesFile: "compiler:Languages\Czech.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; data files dropped from a newer version must not linger after an upgrade
Type: filesandordirs; Name: "{app}\share\cqrlog"

[Files]
Source: "{#StageDir}\bin\*"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "{#StageDir}\share\*"; DestDir: "{app}\share"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\lib\*"; DestDir: "{app}\lib"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\licenses\*"; DestDir: "{app}\licenses"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\COPYING.txt"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\CQRLOG"; Filename: "{app}\bin\cqrlog.exe"; WorkingDir: "{app}\bin"
Name: "{autodesktop}\CQRLOG"; Filename: "{app}\bin\cqrlog.exe"; WorkingDir: "{app}\bin"; Tasks: desktopicon

[Run]
Filename: "{app}\bin\cqrlog.exe"; Description: "{cm:LaunchProgram,CQRLOG}"; Flags: nowait postinstall skipifsilent
