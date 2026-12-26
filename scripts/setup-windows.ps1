# Run this script in PowerShell (Run as Administrator)
# 1. Opens Windows Firewall for LAN API (TCP 58420) & UDP Auto-Discovery (UDP 58421)
# 2. Registers Task Scheduler auto-start at logon with Highest Privileges (no UAC popup)

$ErrorActionPreference = "Stop"

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Error "Jalankan script ini pakai PowerShell (Run as Administrator)!"
    exit 1
}

$projectRoot = Split-Path -Parent $PSScriptRoot
$exePath = Join-Path $projectRoot "windows-agent\bin\Release\net8.0-windows\WattMonitor.Agent.exe"
if (-not (Test-Path $exePath)) {
    $exePath = Join-Path $projectRoot "windows-agent\bin\Debug\net8.0-windows\WattMonitor.Agent.exe"
}
if (-not (Test-Path $exePath)) {
    Write-Error "WattMonitor.Agent.exe tidak ditemukan. Build project dulu ya!"
    exit 1
}

Write-Host "1) Menambahkan Windows Firewall rules (TCP 58420 & UDP 58421)..."
New-NetFirewallRule -DisplayName "WattMonitor LAN API (TCP 58420)" `
    -Direction Inbound -Protocol TCP -LocalPort 58420 -Action Allow -Profile Private `
    -ErrorAction SilentlyContinue | Out-Null

New-NetFirewallRule -DisplayName "WattMonitor LAN Discovery (UDP 58421)" `
    -Direction Inbound -Protocol UDP -LocalPort 58421 -Action Allow -Profile Private `
    -ErrorAction SilentlyContinue | Out-Null

Write-Host "2) Mendaftarkan Auto-Start Task Scheduler (Highest Privileges)..."
$action = New-ScheduledTaskAction -Execute $exePath
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Seconds 0)
$taskPrincipal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest

Register-ScheduledTask -TaskName "WattMonitorAgent" `
    -Action $action -Trigger $trigger -Settings $settings -Principal $taskPrincipal -Force | Out-Null

Write-Host "Selesai! WattMonitorAgent akan otomatis jalan di System Tray dengan hak Admin saat login."
Write-Host "Executable: $exePath"
