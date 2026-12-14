; LegacyChat Windows installer (Inno Setup 6). Per-user, no admin.
; Build: ISCC /DAppVersion=2026.12.2 /DSourceDir=<Release dir> /DOutputDir=<dir> legacychat.iss
; Logins and chats live in %APPDATA%\io.github.ljlongwing\LegacyChat and are never touched.

#ifndef AppVersion
  #error Pass /DAppVersion=YYYY.M.N
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "."
#endif

[Setup]
; Never change AppId: it is how Windows knows a new version replaces the old one.
AppId={{C0F9022D-BCEB-40FB-A05B-5974D8F2CC95}
AppName=LegacyChat
AppVersion={#AppVersion}
AppVerName=LegacyChat {#AppVersion}
AppPublisher=LegacyChat
AppPublisherURL=https://github.com/ljlongwing/legacychat
AppUpdatesURL=https://github.com/ljlongwing/legacychat/releases
VersionInfoVersion={#AppVersion}
; Same folder the zip/script installs used, so existing installs are upgraded in place.
DefaultDirName={localappdata}\Programs\LegacyChat
DisableDirPage=auto
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=LegacyChat-Setup-{#AppVersion}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\LegacyChat.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; LegacyChat hides to the tray, so it must be closed for the update.
CloseApplications=force
RestartApplications=no

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked

[InstallDelete]
; Old app assets from a previous version (user data is elsewhere).
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
; AppUserModelID must match the app's taskbar ID so the taskbar shows LegacyChat's icon.
Name: "{userprograms}\LegacyChat"; Filename: "{app}\LegacyChat.exe"; AppUserModelID: "io.github.ljlongwing.legacychat"
Name: "{userdesktop}\LegacyChat"; Filename: "{app}\LegacyChat.exe"; AppUserModelID: "io.github.ljlongwing.legacychat"; Tasks: desktopicon

[Run]
Filename: "{app}\LegacyChat.exe"; Description: "Start LegacyChat"; Flags: nowait postinstall

[UninstallDelete]
; Files left by older zip installs. Only the program folder, never chats/logins.
Type: filesandordirs; Name: "{app}"

[Code]
// Tray apps don't always answer Restart Manager; make sure it's closed.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var Code: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM LegacyChat.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Result := '';
end;
