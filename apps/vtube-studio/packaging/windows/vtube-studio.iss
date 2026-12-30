; The installer of vtube-studio for Windows, built with Inno Setup by scripts/build_binary.sh:
;   ISCC /DVersion=0.1.0+a021223 /DNumber=0.1.0 /DSource=<folder> /DOutputName=<name> /O<folder>
; It installs for the current user, without administrator rights; installing again updates the application.
; Without windows: setup.exe /VERYSILENT, unins000.exe /VERYSILENT [/PURGE].

[Setup]
; The id finds the installed version, it must never change.
AppId={{6D0A5B0E-7C1B-4B59-9C43-52E1B1D2F0A7}
AppName=vtube-studio
AppVersion={#Version}
AppVerName=vtube-studio {#Version}
AppPublisher=weldnor
AppPublisherURL=https://github.com/weldnor/vtube-studio
VersionInfoVersion={#Number}
PrivilegesRequired=lowest
DefaultDirName={autopf}\vtube-studio
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
; Every process of the application holds it, see hold_mutex in vtube_launcher/bundle.py.
AppMutex=vtube-studio-running
SetupIconFile=..\icon.ico
UninstallDisplayIcon={app}\vtube-studio.exe
UninstallDisplayName=vtube-studio
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
OutputBaseFilename={#OutputName}

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[InstallDelete]
; Files of the previous version that the new one does not have.
Type: filesandordirs; Name: "{app}\_internal"

[Files]
Source: "{#Source}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
; The application hides its console by itself; Windows Terminal can only be minimized.
Name: "{autoprograms}\vtube-studio"; Filename: "{app}\vtube-studio.exe"; WorkingDir: "{app}"; Flags: runminimized
Name: "{autodesktop}\vtube-studio"; Filename: "{app}\vtube-studio.exe"; WorkingDir: "{app}"; Flags: runminimized; Tasks: desktopicon

[Run]
Filename: "{app}\vtube-studio.exe"; Description: "{cm:LaunchProgram,vtube-studio}"; Flags: nowait postinstall skipifsilent runminimized

[UninstallDelete]
Type: filesandordirs; Name: "{app}\_internal"

[Code]
function HasParameter(const Name: String): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if CompareText(ParamStr(I), Name) = 0 then
      Result := True;
end;

function WantsPurge: Boolean;
begin
  if UninstallSilent then
    Result := HasParameter('/PURGE')
  else
    Result := MsgBox('Also delete the settings, downloaded models and unsaved copies of projects?' + #13#10#13#10
      + 'Your saved projects stay where they are.', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if (CurUninstallStep = usPostUninstall) and WantsPurge then
  begin
    DelTree(ExpandConstant('{userappdata}\vtube-studio'), True, True, True);
    DelTree(ExpandConstant('{localappdata}\vtube-studio'), True, True, True);
    DelTree(ExpandConstant('{userappdata}\Godot\app_userdata\vtube-studio'), True, True, True);
  end;
end;
