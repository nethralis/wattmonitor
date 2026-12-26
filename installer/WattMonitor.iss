#define MyAppName "WattMonitor"
#define MyAppVersion "1.3.0"
#define MyAppPublisher "WattMonitor"
#define MyAppExeName "WattMonitor.Agent.exe"

[Setup]
AppId={{7D5E4C9A-2F63-4B2A-9D81-1F8B0C2E4A11}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
PrivilegesRequired=admin
OutputDir=..\dist
OutputBaseFilename=WattMonitor-Setup
SetupIconFile=..\assets\wattmonitor.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Buat shortcut di Desktop"; GroupDescription: "Shortcut:"; Flags: unchecked
Name: "installpawnio"; Description: "Install driver PawnIO (opsional — pembacaan sensor CPU 100% asli, resmi Microsoft-signed)"; GroupDescription: "Akurasi Sensor:"; Flags: unchecked

[Files]
Source: "..\dist\WattMonitor-Windows-x64\*"; DestDir: "{app}"; Excludes: "1-Install-AutoStart.bat,BACA-DULU.txt"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -Command ""try {{ $r = Invoke-RestMethod 'https://api.github.com/repos/namazso/PawnIO.Setup/releases/latest' -Headers @{{'User-Agent'='WattMonitor'}}; $a = $r.assets | Where-Object {{ $_.name -like '*.exe' }} | Select-Object -First 1; if ($a) {{ $p = Join-Path $env:TEMP 'PawnIO_setup.exe'; Invoke-WebRequest -Uri $a.browser_download_url -OutFile $p; Start-Process -FilePath $p -ArgumentList '-install -silent' -Wait; Remove-Item $p -Force -ErrorAction SilentlyContinue }} }} catch {{}}"""; Tasks: installpawnio; StatusMsg: "Menginstall driver PawnIO (Microsoft-signed)..."; Flags: runhidden waituntilterminated
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -Command ""New-NetFirewallRule -DisplayName 'WattMonitor LAN API (TCP 58420)' -Direction Inbound -Protocol TCP -LocalPort 58420 -Action Allow -Profile Private -ErrorAction SilentlyContinue | Out-Null; New-NetFirewallRule -DisplayName 'WattMonitor LAN Discovery (UDP 58421)' -Direction Inbound -Protocol UDP -LocalPort 58421 -Action Allow -Profile Private -ErrorAction SilentlyContinue | Out-Null"""; Flags: runhidden waituntilterminated
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -Command ""$a=New-ScheduledTaskAction -Execute '{app}\{#MyAppExeName}'; $t=New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME; $s=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Seconds 0); $p=New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest; Register-ScheduledTask -TaskName 'WattMonitorAgent' -Action $a -Trigger $t -Settings $s -Principal $p -Force | Out-Null"""; Flags: runhidden waituntilterminated
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -Command ""Start-ScheduledTask -TaskName 'WattMonitorAgent'"""; Description: "Jalankan WattMonitor sekarang (System Tray)"; Flags: runhidden postinstall nowait

[UninstallRun]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -Command ""Stop-Process -Name 'WattMonitor.Agent' -Force -ErrorAction SilentlyContinue; Unregister-ScheduledTask -TaskName 'WattMonitorAgent' -Confirm:$false -ErrorAction SilentlyContinue; Remove-NetFirewallRule -DisplayName 'WattMonitor LAN API (TCP 58420)' -ErrorAction SilentlyContinue; Remove-NetFirewallRule -DisplayName 'WattMonitor LAN Discovery (UDP 58421)' -ErrorAction SilentlyContinue"""; RunOnceId: "CleanupWattMonitor"; Flags: runhidden waituntilterminated

[Code]
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  // Automatically stop any running WattMonitor.Agent.exe before overwriting files during upgrade
  Exec('taskkill.exe', '/F /IM WattMonitor.Agent.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Sleep(500);
  Result := '';
end;
