# Sync-To-Shield.ps1 - copy your ROM library (and saves) to the NVIDIA Shield
# Examples:
#   .\Sync-To-Shield.ps1 -Target E:\                         (USB drive you will plug into the Shield)
#   .\Sync-To-Shield.ps1 -Target \\SHIELD\internal           (Shield network share - enable "Transfer files over local network")
#   .\Sync-To-Shield.ps1 -Adb -ShieldIp 192.168.1.50         (ADB over network - enable Network debugging on the Shield)
#   .\Sync-To-Shield.ps1 -Target E:\ -Systems nes,snes,n64,dreamcast
param([string]$Target, [switch]$Adb, [string]$ShieldIp, [string]$AdbDest = '/sdcard/ROMs', [string[]]$Systems, [switch]$IncludeSaves)
$Emu = Split-Path -Parent $PSScriptRoot
$Rom = Join-Path $Emu 'ROMs'
$all = @(Get-ChildItem -LiteralPath $Rom -Directory | Where-Object { $_.Name -notlike '_*' -and @(Get-ChildItem -LiteralPath $_.FullName -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1).Count -gt 0 } | ForEach-Object { $_.Name })
if ($Systems) { $all = @($all | Where-Object { $Systems -contains $_ }) }
if ($all.Count -eq 0) { Write-Host 'No systems with games to sync.' -ForegroundColor Yellow; return }
Write-Host ('Systems to sync: ' + ($all -join ', ')) -ForegroundColor Cyan

if ($Adb) {
  Write-Host 'Tip: ADB push copies one file at a time, which is very slow for thousands of small ROMs (the NES set). A USB drive or the Shield network share (SMB) is much faster - use -Adb for a few files only.' -ForegroundColor Yellow
  $adbExe = Join-Path $PSScriptRoot 'platform-tools\adb.exe'
  if (-not (Test-Path $adbExe)) { $c = Get-Command adb -ErrorAction SilentlyContinue; if ($c) { $adbExe = $c.Source } else { Write-Host 'adb.exe not found (expected Shield-Kit\platform-tools).' -ForegroundColor Red; return } }
  if ($ShieldIp) { & $adbExe connect ("{0}:5555" -f $ShieldIp) }
  $dev = @(& $adbExe devices | Select-Object -Skip 1 | Where-Object { $_ -match '\tdevice$' })
  if ($dev.Count -eq 0) { Write-Host 'No ADB device. On the Shield: Settings > Device Preferences > Developer options > Network debugging ON, then accept the prompt.' -ForegroundColor Red; return }
  & $adbExe shell mkdir -p $AdbDest
  $i = 0
  foreach ($s in $all) { $i++; Write-Host ("[{0}/{1}] {2}" -f $i, $all.Count, $s); & $adbExe push --sync (Join-Path $Rom $s) ($AdbDest + '/') }
  if ($IncludeSaves) { & $adbExe push --sync (Join-Path $Emu 'Saves') '/sdcard/RetroArch/saves/' }
  Write-Host 'ADB sync done.' -ForegroundColor Green; return
}

if (-not $Target) {
  $drives = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=2' -ErrorAction SilentlyContinue | ForEach-Object { $_.DeviceID + '\' })
  Write-Host ('Removable drives found: ' + ($drives -join ', '))
  $Target = Read-Host 'Enter target (e.g. E:\ or \\SHIELD\internal)'
  if (-not $Target) { return }
}
if (-not (Test-Path $Target)) { Write-Host "Target not reachable: $Target" -ForegroundColor Red; return }
$dest = Join-Path $Target 'ROMs'
$i = 0
foreach ($s in $all) {
  $i++; Write-Host ("[{0}/{1}] {2} -> {3}" -f $i, $all.Count, $s, (Join-Path $dest $s))
  robocopy (Join-Path $Rom $s) (Join-Path $dest $s) /E /XO /R:1 /W:2 /MT:8 /NFL /NDL /NP /NJH | Out-Host
  if ($LASTEXITCODE -ge 8) { Write-Host ('  robocopy reported errors (exit code ' + $LASTEXITCODE + ') while copying ' + $s) -ForegroundColor Red }
}
# Saves keep the PC layout Saves\<Core name>\game.srm - turn on 'Sort Saves into Folders by Core Name' in Shield RetroArch (Settings > Saving) so it finds them.
if ($IncludeSaves) { robocopy (Join-Path $Emu 'Saves') (Join-Path $Target 'RetroArch\saves') /E /XO /R:1 /W:2 /NFL /NDL /NP /NJH | Out-Host }
Write-Host 'Sync done. On the Shield: RetroArch > Import Content > Scan Directory > ROMs.' -ForegroundColor Green
