# Finish-Setup.ps1 - one-pass, idempotent PC + Shield emulator setup
param([switch]$SkipDownloads)
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
. (Join-Path $PSScriptRoot 'Emu-Common.ps1')
$E = $script:EmuRoot; $LF = $script:LF
$Inst = Join-Path $E '_installers'; $Kit = Join-Path $E 'Shield-Kit'
$UA = @{ 'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124 Safari/537.36' }
$Report = New-Object System.Collections.Generic.List[string]
function Step($m) { Write-EmuLog ('=== ' + $m) }
function Get-Web([string]$Url) { try { return (Invoke-WebRequest -Uri $Url -Headers $UA -UseBasicParsing -TimeoutSec 60).Content } catch { Write-EmuLog "  ! fetch failed: $Url ($($_.Exception.Message))"; return '' } }
function Save-Web([string]$Url, [string]$Out) {
  for ($i = 1; $i -le 2; $i++) {
    try { Invoke-WebRequest -Uri $Url -Headers $UA -UseBasicParsing -OutFile $Out -TimeoutSec 900; if ((Test-Path $Out) -and (Get-Item $Out).Length -gt 1000) { return $true } } catch { Write-EmuLog "  ! download attempt $i failed: $Url ($($_.Exception.Message))" }
  }
  return $false
}
function Expand-Flat([string]$Archive, [string]$Dest, [string]$ExeName) {
  $tmp = Join-Path $Inst ('x_' + [guid]::NewGuid().ToString('N').Substring(0,8))
  if (-not (Expand-Any $Archive $tmp)) { return $false }
  $exe = Get-ChildItem -LiteralPath $tmp -Recurse -Filter $ExeName -File | Select-Object -First 1
  if (-not $exe) { Write-EmuLog "  ! $ExeName not found in archive"; return $false }
  if (-not (Test-Path $Dest)) { New-Item -ItemType Directory -Path $Dest -Force | Out-Null }
  Get-ChildItem -LiteralPath $exe.DirectoryName -Force | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $Dest -Recurse -Force }
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  return $true
}
function Set-CfgKeys([string]$Path, [hashtable]$Keys) {
  $lines = New-Object System.Collections.Generic.List[string]
  if (Test-Path $Path) { foreach ($l in [IO.File]::ReadAllLines($Path)) { $lines.Add($l) } }
  foreach ($k in $Keys.Keys) {
    $new = ('{0} = "{1}"' -f $k, $Keys[$k]); $found = $false
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match ('^\s*' + [regex]::Escape($k) + '\s*=')) { $lines[$i] = $new; $found = $true } }
    if (-not $found) { $lines.Add($new) }
  }
  [IO.File]::WriteAllLines($Path, $lines.ToArray(), (New-Object System.Text.UTF8Encoding($false)))
}
function New-Shortcut([string]$Lnk, [string]$Target, [string]$Args2, [string]$WorkDir, [string]$Icon) {
  try {
    $ws = New-Object -ComObject WScript.Shell; $s = $ws.CreateShortcut($Lnk)
    $s.TargetPath = $Target; if ($Args2) { $s.Arguments = $Args2 }; if ($WorkDir) { $s.WorkingDirectory = $WorkDir }; if ($Icon) { $s.IconLocation = $Icon }
    $s.Save(); return $true
  } catch { Write-EmuLog "  ! shortcut failed: $Lnk"; return $false }
}

$t0 = Get-Date
Step "Emulator setup started on $env:COMPUTERNAME"
Initialize-EmuFolders
foreach ($d in @($Inst,$Kit,(Join-Path $E 'Saves'),(Join-Path $E 'States'),(Join-Path $E 'Shortcuts'))) { if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null } }

# ---------- 1. torrents -> _ignored_files (moved untouched) ----------
Step 'Moving .torrent files to _ignored_files (untouched)'
$tor = @(Get-ChildItem -LiteralPath $script:RomRoot -Recurse -File -Filter *.torrent -ErrorAction SilentlyContinue)
foreach ($t in $tor) { Move-Item -LiteralPath $t.FullName -Destination (Get-UniquePath (Join-Path $script:IgnoreDir $t.Name)) -Force }
Write-EmuLog ("  moved {0}; now in _ignored_files: {1}" -f $tor.Count, @(Get-ChildItem $script:IgnoreDir -Filter *.torrent -File).Count)

# ---------- 2. 7-Zip ----------
Step '7-Zip'
if (-not (Get-SevenZip) -and -not $SkipDownloads) {
  $wg = Get-Command winget -ErrorAction SilentlyContinue
  if ($wg) { $p = Start-Process winget -ArgumentList 'install --id 7zip.7zip -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity' -Wait -PassThru -WindowStyle Hidden }
  if (-not (Get-SevenZip)) {
    $html = Get-Web 'https://www.7-zip.org/download.html'
    $m = [regex]::Match($html, 'a/7z\d+-x64\.exe')
    if ($m.Success) { $f = Join-Path $Inst '7zip-x64.exe'; if (Save-Web ('https://www.7-zip.org/' + $m.Value) $f) { Start-Process $f -ArgumentList '/S' -Wait } }
  }
}
Write-EmuLog ("  7-Zip: {0}" -f (Get-SevenZip))

# ---------- 3. RetroArch ----------
Step 'RetroArch'
$RA = $script:RADir; $raExe = Join-Path $RA 'retroarch.exe'
$stable = ''
if (-not $SkipDownloads) {
  $idx = Get-Web 'https://buildbot.libretro.com/stable/'
  $vers = @([regex]::Matches($idx, 'href="/stable/(\d+\.\d+\.\d+)/"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object { [version]$_ } -Unique)
  if ($vers.Count) { $stable = $vers[-1] }
}
if (-not (Test-Path $raExe) -and $stable) {
  $f = Join-Path $Inst "RetroArch-$stable.7z"
  Write-EmuLog "  downloading RetroArch $stable (x64)..."
  if (Save-Web "https://buildbot.libretro.com/stable/$stable/windows/x86_64/RetroArch.7z" $f) { Expand-Flat $f $RA 'retroarch.exe' | Out-Null }
}
Write-EmuLog ("  retroarch.exe present: {0}" -f (Test-Path $raExe))
$coreDir = Join-Path $RA 'cores'; if (-not (Test-Path $coreDir)) { New-Item -ItemType Directory -Path $coreDir -Force | Out-Null }
$cores = @('mesen','fceumm','snes9x','bsnes','mupen64plus_next','flycast','genesis_plus_gx','picodrive','swanstation','mednafen_psx_hw','gambatte','mgba','mednafen_saturn','ppsspp','fbneo','melonds')
if (-not $SkipDownloads) {
  foreach ($c in $cores) {
    $dll = Join-Path $coreDir ($c + '_libretro.dll')
    if (Test-Path $dll) { continue }
    Write-EmuLog "  core: $c"
    $z = Join-Path $Inst ($c + '_libretro.dll.zip')
    if (Save-Web ("https://buildbot.libretro.com/nightly/windows/x86_64/latest/{0}_libretro.dll.zip" -f $c) $z) { Expand-Any $z $coreDir | Out-Null; Remove-Item $z -Force -ErrorAction SilentlyContinue }
  }
  foreach ($pk in @(@('assets',100),@('autoconfig',50),@('info',50))) {
    $dir = Join-Path $RA $pk[0]
    $cnt = 0; if (Test-Path $dir) { $cnt = @(Get-ChildItem -LiteralPath $dir -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First $pk[1]).Count }
    if ($cnt -lt $pk[1]) {
      Write-EmuLog ("  downloading {0}.zip..." -f $pk[0])
      $z = Join-Path $Inst ($pk[0] + '.zip')
      if (Save-Web ("https://buildbot.libretro.com/assets/frontend/{0}.zip" -f $pk[0]) $z) { if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }; & (Get-SevenZip) x -y -aoa -bso0 -bsp0 "-o$dir" "$z" | Out-Null; Remove-Item $z -Force -ErrorAction SilentlyContinue }
    }
  }
}
foreach ($d in @('system','playlists','thumbnails')) { $p = Join-Path $RA $d; if (-not (Test-Path $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null } }
Step 'retroarch.cfg'
Set-CfgKeys (Join-Path $RA 'retroarch.cfg') @{
  'video_driver'='vulkan'; 'input_joypad_driver'='sdl2'; 'input_autodetect_enable'='true'; 'menu_driver'='ozone';
  'video_fullscreen'='true'; 'video_windowed_fullscreen'='true'; 'video_vsync'='true';
  'savefile_directory'=(Join-Path $E 'Saves'); 'savestate_directory'=(Join-Path $E 'States');
  'savestate_auto_save'='false'; 'savestate_thumbnail_enable'='true';
  'rgui_browser_directory'=$script:RomRoot; 'playlist_directory'=(Join-Path $RA 'playlists');
  'libretro_directory'=$coreDir; 'libretro_info_path'=(Join-Path $RA 'info'); 'joypad_autoconfig_dir'=(Join-Path $RA 'autoconfig');
  'assets_directory'=(Join-Path $RA 'assets'); 'system_directory'=(Join-Path $RA 'system'); 'thumbnails_directory'=(Join-Path $RA 'thumbnails');
  'input_menu_toggle_gamepad_combo'='2'; 'input_quit_gamepad_combo'='3'; 'quit_on_close_content'='1'; 'menu_swap_ok_cancel_buttons'='false';
  'pause_nonactive'='false'; 'config_save_on_exit'='true'; 'network_cmd_enable'='false'
}

# ---------- 4. Dolphin ----------
Step 'Dolphin (GameCube / Wii)'
$DolDir = Join-Path $E 'Dolphin'; $dolExe = Join-Path $DolDir 'Dolphin.exe'
$dolHtml = ''
if (-not $SkipDownloads) { $dolHtml = Get-Web 'https://dolphin-emu.org/download/' }
if (-not (Test-Path $dolExe) -and $dolHtml) {
  $m = [regex]::Match($dolHtml, 'https://dl\.dolphin-emu\.org/releases/[^"'' ]+?-x64\.7z')
  if (-not $m.Success) { $m = [regex]::Match($dolHtml, 'https://dl\.dolphin-emu\.org/builds/[^"'' ]+?-x64\.7z') }
  if ($m.Success) { $f = Join-Path $Inst (Split-Path -Leaf $m.Value); Write-EmuLog "  downloading $($m.Value)"; if (Save-Web $m.Value $f) { Expand-Flat $f $DolDir 'Dolphin.exe' | Out-Null } }
}
if (Test-Path $dolExe) {
  $pt = Join-Path $DolDir 'portable.txt'; if (-not (Test-Path $pt)) { Set-Content -Path $pt -Value '' }
  $cfgDir = Join-Path $DolDir 'User\Config'; if (-not (Test-Path $cfgDir)) { New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null }
  $ini = Join-Path $cfgDir 'Dolphin.ini'
  if (-not (Test-Path $ini)) {
    $txt = '[General]' + $LF + 'ISOPaths = 2' + $LF + ('ISOPath0 = ' + (Join-Path $script:RomRoot 'gc')) + $LF + ('ISOPath1 = ' + (Join-Path $script:RomRoot 'wii')) + $LF + 'RecursiveISOPaths = True' + $LF + '[Interface]' + $LF + 'ConfirmStop = False' + $LF + 'UsePanicHandlers = False' + $LF + '[Display]' + $LF + 'Fullscreen = True' + $LF + 'RenderToMain = False' + $LF + '[Core]' + $LF + 'GFXBackend = Vulkan' + $LF + 'SIDevice0 = 6' + $LF
    [IO.File]::WriteAllText($ini, $txt)
  }
  $pad = Join-Path $cfgDir 'GCPadNew.ini'
  if (-not (Test-Path $pad)) {
    $q = [string][char]96
    $map = [ordered]@{ 'Device'='XInput/0/Gamepad'; 'Buttons/A'='Button A'; 'Buttons/B'='Button B'; 'Buttons/X'='Button X'; 'Buttons/Y'='Button Y'; 'Buttons/Z'='Shoulder R'; 'Buttons/Start'='Start';
      'Main Stick/Up'='Left Y+'; 'Main Stick/Down'='Left Y-'; 'Main Stick/Left'='Left X-'; 'Main Stick/Right'='Left X+';
      'C-Stick/Up'='Right Y+'; 'C-Stick/Down'='Right Y-'; 'C-Stick/Left'='Right X-'; 'C-Stick/Right'='Right X+';
      'Triggers/L'='Trigger L'; 'Triggers/R'='Trigger R'; 'Triggers/L-Analog'='Trigger L'; 'Triggers/R-Analog'='Trigger R';
      'D-Pad/Up'='Pad N'; 'D-Pad/Down'='Pad S'; 'D-Pad/Left'='Pad W'; 'D-Pad/Right'='Pad E' }
    $sb = '[GCPad1]' + $LF
    foreach ($k in $map.Keys) { if ($k -eq 'Device') { $sb += ('Device = ' + $map[$k] + $LF) } else { $sb += ($k + ' = ' + $q + $map[$k] + $q + $LF) } }
    [IO.File]::WriteAllText($pad, $sb)
  }
}
Write-EmuLog ("  Dolphin.exe present: {0}" -f (Test-Path $dolExe))

# ---------- 5. ES-DE ----------
Step 'ES-DE (EmulationStation Desktop Edition)'
$EsDir = Join-Path $E 'ES-DE'; $esExe = Join-Path $EsDir 'ES-DE.exe'
if (-not (Test-Path $esExe) -and -not $SkipDownloads) {
  $h = Get-Web 'https://es-de.org/'
  $m = [regex]::Match($h, 'https://[^"'' ]+?_Portable\.zip')
  if ($m.Success) { $f = Join-Path $Inst (Split-Path -Leaf $m.Value); Write-EmuLog "  downloading $($m.Value)"; if (Save-Web $m.Value $f) { Expand-Flat $f $EsDir 'ES-DE.exe' | Out-Null } }
  else { Write-EmuLog '  ! could not find ES-DE portable link on es-de.org' }
}
if (Test-Path $esExe) {
  if (-not (Test-Path (Join-Path $EsDir 'portable.txt'))) { Set-Content -Path (Join-Path $EsDir 'portable.txt') -Value '' }
  $esData = Join-Path $EsDir 'ES-DE'
  foreach ($d in @('settings','custom_systems','gamelists\arcade')) { $p = Join-Path $esData $d; if (-not (Test-Path $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null } }
  $set = Join-Path $esData 'settings\es_settings.xml'
  $want = [ordered]@{ 'ROMDirectory'=@('string',$script:RomRoot); 'MediaDirectory'=@('string',(Join-Path $EsDir 'ES-DE\downloaded_media')); 'ThemeSet'=@('string','iconic-es-de'); 'Theme'=@('string','iconic-es-de'); 'ThemeVariant'=@('string','textlist'); 'ThemeColorScheme'=@('string','dark-modern'); 'ThemeFontSize'=@('string','large'); 'ThemeAspectRatio'=@('string','automatic'); 'ThemeTransitions'=@('string','automatic'); 'AntiAliasing'=@('int','4'); 'MaxVRAM'=@('int','2048'); 'MenuColorScheme'=@('string','dark'); 'SystemsSorting'=@('string','default'); 'ShowHiddenGames'=@('bool','false'); 'ScreensaverControls'=@('bool','true'); 'RunInBackground'=@('bool','false'); 'MenuGroupUnthemedSystems'=@('bool','false') }
  # --- ES-DE console-grade theme (Iconic) : install if missing and keep configured ---
  $themeDir = Join-Path $esData 'themes\iconic-es-de'
  if (-not (Test-Path (Join-Path $themeDir 'theme.xml')) -and -not $SkipDownloads) {
    Write-EmuLog '  installing ES-DE theme iconic-es-de (official Siddy212/iconic-es-de)'
    $tz = Join-Path $Inst 'iconic-es-de.zip'
    if (Save-Web 'https://github.com/Siddy212/iconic-es-de/archive/HEAD.zip' $tz) {
      $tx = Join-Path $Inst 'iconic-es-de_x'; if (Test-Path $tx) { Remove-Item $tx -Recurse -Force }
      Expand-Archive -Path $tz -DestinationPath $tx -Force
      $inner = Get-ChildItem $tx -Directory | Select-Object -First 1
      if ($inner) { New-Item -ItemType Directory -Path (Join-Path $esData 'themes') -Force | Out-Null; Move-Item $inner.FullName $themeDir -Force }
      Remove-Item $tx -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item $tz -Force -ErrorAction SilentlyContinue
    }
  }
  if (Test-Path $set) { $xml = [IO.File]::ReadAllText($set) } else { $xml = '<?xml version="1.0"?>' + $LF }
  foreach ($k in $want.Keys) {
    $line = ('<{0} name="{1}" value="{2}" />' -f $want[$k][0], $k, [Security.SecurityElement]::Escape($want[$k][1]))
    $rx = '<(string|bool|int|float) name="' + $k + '" value="[^"]*" />'
    if ($xml -match $rx) { $xml = [regex]::Replace($xml, $rx, [System.Text.RegularExpressions.MatchEvaluator]{ param($mm) $line }) } else { $xml += $line + $LF }
  }
  [IO.File]::WriteAllText($set, $xml, (New-Object System.Text.UTF8Encoding($false)))
  $rules = '<?xml version="1.0"?>' + $LF + '<!-- Custom find rules: point ES-DE at this folder''s RetroArch and Dolphin -->' + $LF + '<ruleList>' + $LF +
    '    <emulator name="RETROARCH">' + $LF + '        <rule type="staticpath">' + $LF + ('            <entry>' + $raExe + '</entry>') + $LF + '        </rule>' + $LF + '    </emulator>' + $LF +
    '    <emulator name="DOLPHIN">' + $LF + '        <rule type="staticpath">' + $LF + ('            <entry>' + $dolExe + '</entry>') + $LF + '        </rule>' + $LF + '    </emulator>' + $LF + '    <emulator name="PCSX2">' + $LF + '        <rule type="staticpath">' + $LF + ('            <entry>' + (Join-Path $E 'PCSX2\pcsx2-qt.exe') + '</entry>') + $LF + '        </rule>' + $LF + '    </emulator>' + $LF + '</ruleList>' + $LF
  [IO.File]::WriteAllText((Join-Path $esData 'custom_systems\es_find_rules.xml'), $rules, (New-Object System.Text.UTF8Encoding($false)))
  $gl = Join-Path $esData 'gamelists\arcade\gamelist.xml'
  if (-not (Test-Path $gl)) { [IO.File]::WriteAllText($gl, '<?xml version="1.0"?>' + $LF + '<alternativeEmulator>' + $LF + '	<label>FinalBurn Neo</label>' + $LF + '</alternativeEmulator>' + $LF + '<gameList />' + $LF) }
}
Write-EmuLog ("  ES-DE.exe present: {0}" -f (Test-Path $esExe))

# ---------- 6. ROM library ----------
Step 'Organizing ROM library'
$sysSet = @{}; foreach ($s in $script:Systems) { $sysSet[$s] = 1 }
# a) loose files in ROMs root
$loose = @(Get-ChildItem -LiteralPath $script:RomRoot -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -ne '.torrent' })
Write-EmuLog ("  loose files in ROMs root: {0}" -f $loose.Count)
foreach ($f in $loose) { Import-RomItem -Path $f.FullName -MoveOriginal | Out-Null }
# b) non-system folders in ROMs root (e.g. 'Sega Genesis', 'Dreamcast Games')
foreach ($dir in @(Get-ChildItem -LiteralPath $script:RomRoot -Directory | Where-Object { -not $sysSet.ContainsKey($_.Name.ToLower()) -and $_.Name -notlike '_*' })) {
  $h = Get-NameHint $dir.Name
  Write-EmuLog ("  folder '{0}' (hint: {1})" -f $dir.Name, $h)
  $subArcs = @(Get-ChildItem -LiteralPath $dir.FullName -Recurse -File | Where-Object { $_.Extension -ne '.torrent' -and ($script:ArchiveExt -contains $_.Extension.ToLower()) })
  foreach ($a in $subArcs) { Import-RomItem -Path $a.FullName -MoveOriginal -ExtraHint $dir.Name -ForceSystem $h | Out-Null }
  $stage = Join-Path $script:StageRoot ('dir_' + [guid]::NewGuid().ToString('N').Substring(0,8))
  Move-Item -LiteralPath $dir.FullName -Destination $stage
  $res = Import-StagedFolder $stage $dir.Name $h $null
  foreach ($k in $res.Counts.Keys) { Write-EmuLog ("    -> {0}: +{1}" -f $k, $res.Counts[$k]) }
  $left = @(Get-ChildItem -LiteralPath $stage -Recurse -File -ErrorAction SilentlyContinue)
  if ($left.Count) { Move-Item -LiteralPath $stage -Destination (Get-UniquePath (Join-Path $script:BackupDir ('leftover - ' + $dir.Name))) } else { Remove-Item -LiteralPath $stage -Recurse -Force }
}
# c) archives sitting inside system folders -> extract in place (arcade stays zipped)
foreach ($s in $script:Systems) {
  if ($s -eq 'arcade') { continue }
  $sd = Join-Path $script:RomRoot $s
  $arcs = @(Get-ChildItem -LiteralPath $sd -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $script:ArchiveExt -contains $_.Extension.ToLower() })
  if ($arcs.Count -eq 0) { continue }
  Write-EmuLog ("  {0}: extracting {1} archive(s) in place" -f $s, $arcs.Count)
  $i = 0
  foreach ($a in $arcs) {
    $i++; if (($i % 250) -eq 0) { Write-EmuLog ("    ...{0}/{1}" -f $i, $arcs.Count) }
    $quiet = $script:LogSink; $script:LogSink = { param($l) }
    Import-RomItem -Path $a.FullName -MoveOriginal -ForceSystem $s | Out-Null
    $script:LogSink = $quiet
  }
}
# d) disc games imported by older versions: one ES-DE entry per game, .m3u for multi-disc, no flatten.txt
Update-DiscLayout
# e) Downloads + drop folder: newly finished ROM archives (Downloads: only archives that clearly contain games)
Step 'Checking Downloads and _drop_here for new ROM archives'
$dl = Join-Path $env:USERPROFILE 'Downloads'
$pendingDl = @()
if (Test-Path $dl) {
  $pendingDl = @(Get-ChildItem -LiteralPath $dl -File -ErrorAction SilentlyContinue | Where-Object { @('.crdownload','.part','.partial','.download','.opdownload','.tmp') -contains $_.Extension.ToLower() } | ForEach-Object { $_.Name })
  $cands = @(Get-ChildItem -LiteralPath $dl -File -ErrorAction SilentlyContinue | Where-Object { @('.zip','.7z') -contains $_.Extension.ToLower() })
  Write-EmuLog ("  Downloads: {0} zip/7z candidate(s), {1} still downloading" -f $cands.Count, $pendingDl.Count)
  foreach ($c in $cands) { $r = Import-RomItem -Path $c.FullName -MoveOriginal -RequireRomContent; if ($r -and $r.Pending) { $pendingDl += $r.Pending } }
}
Invoke-RomImport -Paths @($script:DropDir) -MoveOriginals | Out-Null
$pls = Update-RetroArchPlaylists
Remove-Item -LiteralPath $script:StageRoot -Recurse -Force -ErrorAction SilentlyContinue

# ---------- 7. Shortcuts ----------
Step 'Shortcuts'
$desk = [Environment]::GetFolderPath('Desktop')
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$gui = Join-Path $E 'Import-Roms-GUI.ps1'
foreach ($old in @('Play Retro Games (ES-DE).lnk','RetroArch.lnk','Dolphin (GameCube).lnk','Dolphin.lnk','ES-DE.lnk')) { $p = Join-Path $desk $old; if (Test-Path $p) { Remove-Item $p -Force } }
$sc = Join-Path $E 'Shortcuts'
if (Test-Path $esExe) { New-Shortcut (Join-Path $desk 'Play Retro Games.lnk') $esExe '' $EsDir ($esExe + ',0') | Out-Null }
New-Shortcut (Join-Path $desk 'Import ROMs.lnk') $psExe ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $gui + '"') $E 'shell32.dll,45' | Out-Null
if (Test-Path $raExe) { New-Shortcut (Join-Path $sc 'RetroArch.lnk') $raExe '' $RA ($raExe + ',0') | Out-Null }
if (Test-Path $dolExe) { New-Shortcut (Join-Path $sc 'Dolphin (GameCube-Wii).lnk') $dolExe '' $DolDir ($dolExe + ',0') | Out-Null }
New-Shortcut (Join-Path $sc 'Sync to Shield.lnk') $psExe ('-NoProfile -ExecutionPolicy Bypass -NoExit -File "' + (Join-Path $Kit 'Sync-To-Shield.ps1') + '"') $Kit 'shell32.dll,8' | Out-Null
New-Shortcut (Join-Path $sc 'Import New ROMs (drop folder).lnk') $psExe ('-NoProfile -ExecutionPolicy Bypass -NoExit -File "' + (Join-Path $E 'Import-New-Roms.ps1') + '"') $E 'shell32.dll,45' | Out-Null

# ---------- 8. Shield kit ----------
Step 'Shield-Kit downloads'
if (-not $SkipDownloads) {
  $apk = Join-Path $Kit 'RetroArch_aarch64.apk'
  if (-not (Test-Path $apk) -and $stable) { Save-Web "https://buildbot.libretro.com/stable/$stable/android/RetroArch_aarch64.apk" $apk | Out-Null }
  if (-not @(Get-ChildItem $Kit -Filter 'dolphin*.apk' -ErrorAction SilentlyContinue).Count -and $dolHtml) {
    $m = [regex]::Match($dolHtml, 'https://dl\.dolphin-emu\.org/releases/[^"'' ]+?\.apk')
    if ($m.Success) { Save-Web $m.Value (Join-Path $Kit (Split-Path -Leaf $m.Value)) | Out-Null }
  }
  $ptDir = Join-Path $Kit 'platform-tools'
  if (-not (Test-Path (Join-Path $ptDir 'adb.exe'))) { $z = Join-Path $Inst 'platform-tools.zip'; if (Save-Web 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' $z) { Expand-Any $z $Kit | Out-Null } }
}

# ---------- 9. Report ----------
Step 'Verification report'
function VerOf($p) { if (Test-Path $p) { $v = (Get-Item $p).VersionInfo; return ('{0} {1}' -f $v.ProductVersion, $v.FileVersion).Trim() } else { return 'MISSING' } }
$Report.Add('EMULATOR SETUP REPORT  ' + (Get-Date -Format 'yyyy-MM-dd HH:mm') + ' (local time)')
$Report.Add('RetroArch : ' + $raExe + ' | version ' + (VerOf $raExe) + ' | buildbot stable ' + $stable)
$Report.Add('Dolphin   : ' + $dolExe + ' | version ' + (VerOf $dolExe))
$Report.Add('ES-DE     : ' + $esExe + ' | version ' + (VerOf $esExe))
$Report.Add('7-Zip     : ' + (Get-SevenZip))
$Report.Add('Cores     : ' + ((@($cores + 'kronos') | Where-Object { Test-Path (Join-Path $coreDir ($_ + '_libretro.dll')) }) -join ', '))
$Report.Add('Missing cores: ' + ((@($cores) | Where-Object { -not (Test-Path (Join-Path $coreDir ($_ + '_libretro.dll'))) }) -join ', '))
foreach ($pk in @('assets','autoconfig','info')) { $Report.Add(('{0} files: {1}' -f $pk, @(Get-ChildItem -LiteralPath (Join-Path $RA $pk) -Recurse -File -ErrorAction SilentlyContinue).Count)) }
$Report.Add('--- Games per system (playable entries) ---')
$counts = Get-LibraryCounts
foreach ($k in $counts.Keys) { $Report.Add(('{0,-13} {1,6}' -f $k, $counts[$k])) }
$uns = Join-Path $script:RomRoot '_unsorted'; if (Test-Path $uns) { $Report.Add('_unsorted files: ' + @(Get-ChildItem $uns -Recurse -File).Count) }
$Report.Add('--- RetroArch playlists ---')
foreach ($f in @(Get-ChildItem (Join-Path $RA 'playlists') -Filter *.lpl -ErrorAction SilentlyContinue)) { try { $j = Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json; $Report.Add(('{0}: {1} items (valid JSON)' -f $f.Name, @($j.items).Count)) } catch { $Report.Add($f.Name + ': INVALID JSON') } }
$Report.Add('--- Shortcuts ---')
foreach ($p in @((Join-Path $desk 'Play Retro Games.lnk'),(Join-Path $desk 'Import ROMs.lnk')) + @(Get-ChildItem $sc -Filter *.lnk | ForEach-Object { $_.FullName })) { $Report.Add(('{0} : {1}' -f $p, (Test-Path $p))) }
$Report.Add('--- Shield-Kit ---')
foreach ($f in @(Get-ChildItem $Kit -ErrorAction SilentlyContinue)) { if ($f.PSIsContainer) { $Report.Add('  [dir] ' + $f.Name) } else { $Report.Add(('  {0} ({1:N1} MB)' -f $f.Name, ($f.Length/1MB))) } }
$Report.Add('--- Other ---')
$Report.Add('_ignored_files: ' + ((@(Get-ChildItem $script:IgnoreDir -File) | ForEach-Object { $_.Name }) -join '; '))
$Report.Add('_archive_backup files: ' + @(Get-ChildItem $script:BackupDir -Recurse -File).Count + ' | top: ' + ((@(Get-ChildItem $script:BackupDir) | ForEach-Object { $_.Name }) -join '; '))
$Report.Add('Downloads still in progress: ' + ($pendingDl -join '; '))
$Report.Add('Desktop .lnk: ' + ((@(Get-ChildItem $desk -Filter *.lnk) | ForEach-Object { $_.Name }) -join '; '))
$Report.Add(('Elapsed: {0:N1} min' -f ((Get-Date) - $t0).TotalMinutes))
$Report.Add('SETUP COMPLETE')
[IO.File]::WriteAllLines((Join-Path $script:LogDir 'SETUP_REPORT.txt'), $Report.ToArray())
Write-EmuLog 'SETUP COMPLETE'
