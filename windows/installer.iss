#define Version GetEnv("RELEASE_VERSION")
#define Bundle "build\windows\x64\runner\Release"

[Setup]
AppId=com.hghub.flutter
AppName=HGhub Flutter
AppVersion={#Version}
AppPublisher=HGhub
AppPublisherURL=https://github.com/Minireel/HGhub
DefaultDirName={localappdata}\Programs\HGhub Flutter
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\hghub.exe
OutputDir=..\artifacts
OutputBaseFilename=HGhub_flutter-{#Version}_windows-x64-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Files]
Source: "..\{#Bundle}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Icons]
Name: "{autoprograms}\HGhub Flutter"; Filename: "{app}\hghub.exe"
Name: "{autodesktop}\HGhub Flutter"; Filename: "{app}\hghub.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\hghub.exe"; Description: "{cm:LaunchProgram,HGhub Flutter}"; Flags: nowait postinstall skipifsilent
