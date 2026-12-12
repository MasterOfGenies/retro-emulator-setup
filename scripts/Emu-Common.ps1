# Emu-Common.ps1 - shared ROM import + playlist logic (Windows PowerShell 5.1 compatible)
$ErrorActionPreference = 'Continue'
if ($env:EMU_ROOT) { $script:EmuRoot = $env:EMU_ROOT } else { $script:EmuRoot = Split-Path -Parent $PSScriptRoot }
$script:RomRoot   = Join-Path $script:EmuRoot 'ROMs'
$script:BackupDir = Join-Path $script:EmuRoot '_archive_backup'
$script:IgnoreDir = Join-Path $script:EmuRoot '_ignored_files'
$script:DropDir   = Join-Path $script:EmuRoot '_drop_here'
$script:StageRoot = Join-Path $script:EmuRoot '_staging'
$script:LogDir    = Join-Path $script:EmuRoot 'Logs'
$script:RADir     = Join-Path $script:EmuRoot 'RetroArch'
$script:LogSink   = $null
$script:LogQueue  = $null
$script:LF = [string][char]10
try { Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop } catch {}

$script:Systems = @('nes','snes','n64','dreamcast','gc','wii','genesis','psx','ps2','gb','gbc','gba','saturn','segacd','sega32x','mastersystem','gamegear','nds','psp','arcade')
$script:DiscSystems = @('dreamcast','psx','ps2','saturn','segacd','gc','wii','psp')
$script:PartialExt = @('.crdownload','.part','.partial','.tmp','.download','.opdownload','.!qb','.!ut','.torrent','.aria2')
$script:ArchiveExt = @('.zip','.7z','.rar')
$script:UniqueExt = @{
 '.nes'='nes';'.fds'='nes';'.unf'='nes';'.unif'='nes';
 '.sfc'='snes';'.smc'='snes';'.fig'='snes';'.swc'='snes';
 '.z64'='n64';'.n64'='n64';'.v64'='n64';
 '.gdi'='dreamcast';'.cdi'='dreamcast';
 '.md'='genesis';'.gen'='genesis';'.smd'='genesis';
 '.gcm'='gc';'.ciso'='gc';'.wbfs'='wii';'.wad'='wii';
 '.gb'='gb';'.gbc'='gbc';'.gba'='gba';'.nds'='nds';
 '.sms'='mastersystem';'.gg'='gamegear';'.32x'='sega32x';'.cso'='psp'
}
$script:AmbigExt = @{ '.iso'=$null;'.bin'=$null;'.cue'=$null;'.chd'=$null;'.img'=$null;'.ccd'=$null;'.sub'=$null;'.m3u'=$null;'.pbp'=$null;'.raw'=$null;'.mdf'=$null;'.mds'=$null;'.rvz'='gc';'.gcz'='gc';'.wia'='wii' }
$script:SingleImageExt = @('.chd','.cdi','.iso','.rvz','.gcz','.ciso','.gcm','.wbfs','.wia','.cso','.pbp','.wad','.m3u','.bin','.img','.raw','.mdf','.mds')

# system -> playlist db name, core dll base, core display name, playlist extensions
$script:PlaylistMap = [ordered]@{
 'nes'          = @('Nintendo - Nintendo Entertainment System','mesen','Mesen',@('.nes','.fds','.unf','.unif','.zip','.7z'))
 'snes'         = @('Nintendo - Super Nintendo Entertainment System','snes9x','Snes9x',@('.sfc','.smc','.fig','.swc','.zip','.7z'))
 'n64'          = @('Nintendo - Nintendo 64','mupen64plus_next','Mupen64Plus-Next',@('.z64','.n64','.v64','.zip','.7z'))
 'dreamcast'    = @('Sega - Dreamcast','flycast','Flycast',@('.gdi','.cdi','.chd','.m3u'))
 'genesis'      = @('Sega - Mega Drive - Genesis','genesis_plus_gx','Genesis Plus GX',@('.md','.gen','.smd','.bin','.zip','.7z'))
 'mastersystem' = @('Sega - Master System - Mark III','genesis_plus_gx','Genesis Plus GX',@('.sms','.bin','.zip','.7z'))
 'gamegear'     = @('Sega - Game Gear','genesis_plus_gx','Genesis Plus GX',@('.gg','.zip','.7z'))
 'segacd'       = @('Sega - Mega-CD - Sega CD','genesis_plus_gx','Genesis Plus GX',@('.cue','.chd','.iso','.m3u'))
 'sega32x'      = @('Sega - 32X','picodrive','PicoDrive',@('.32x','.bin','.zip','.7z'))
 'psx'          = @('Sony - PlayStation','swanstation','SwanStation',@('.cue','.chd','.pbp','.m3u','.ccd'))
 'gb'           = @('Nintendo - Game Boy','gambatte','Gambatte',@('.gb','.zip','.7z'))
 'gbc'          = @('Nintendo - Game Boy Color','gambatte','Gambatte',@('.gbc','.zip','.7z'))
 'gba'          = @('Nintendo - Game Boy Advance','mgba','mGBA',@('.gba','.zip','.7z'))
 'saturn'       = @('Sega - Saturn','mednafen_saturn','Beetle Saturn',@('.cue','.chd','.ccd','.m3u'))
 'psp'          = @('Sony - PlayStation Portable','ppsspp','PPSSPP',@('.iso','.cso','.pbp','.chd'))
 'nds'          = @('Nintendo - Nintendo DS','melonds','melonDS',@('.nds','.zip','.7z'))
 'arcade'       = @('FBNeo - Arcade Games','fbneo','FinalBurn Neo',@('.zip','.7z'))
}
$script:CountExt = @{ 'gc'=@('.iso','.rvz','.gcz','.ciso','.gcm','.wia'); 'wii'=@('.iso','.rvz','.wbfs','.wia','.wad','.gcz'); 'ps2'=@('.iso','.chd','.cso','.bin') }
$script:Pretty = [ordered]@{ nes='NES';snes='SNES';n64='N64';dreamcast='Dreamcast';gc='GameCube';wii='Wii';genesis='Genesis';psx='PS1';ps2='PS2';gb='Game Boy';gbc='GB Color';gba='GBA';saturn='Saturn';segacd='Sega CD';sega32x='32X';mastersystem='Master System';gamegear='Game Gear';nds='DS';psp='PSP';arcade='Arcade' }

function Write-EmuLog([string]$Msg) {
  $line = ('[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Msg)
  try { if (-not (Test-Path $script:LogDir)) { New-Item -ItemType Directory -Path $script:LogDir -Force | Out-Null }; Add-Content -LiteralPath (Join-Path $script:LogDir 'import.log') -Value $line -ErrorAction SilentlyContinue } catch {}
  if ($script:LogQueue) { $script:LogQueue.Enqueue($line) } elseif ($script:LogSink) { & $script:LogSink $line } else { Write-Host $line }
}

# Lets a background runspace stream its log lines to the GUI (a System.Collections.Concurrent.ConcurrentQueue[string]).
function Set-EmuLogQueue($Queue) { $script:LogQueue = $Queue }

function Initialize-EmuFolders {
  foreach ($d in @($script:RomRoot,$script:BackupDir,$script:IgnoreDir,$script:DropDir,$script:StageRoot,$script:LogDir)) { if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null } }
  foreach ($s in $script:Systems) { $p = Join-Path $script:RomRoot $s; if (-not (Test-Path $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null } }
  # ES-DE flatten.txt: lists every game found in per-game subfolders directly in the system list (no folders to click into).
  $flat = Join-Path (Join-Path $script:RomRoot 'dreamcast') 'flatten.txt'
  if (-not (Test-Path -LiteralPath $flat)) { Set-Content -LiteralPath $flat -Value 'ES-DE flatten marker: shows games from per-game subfolders as one flat list.' -Encoding ASCII }
}

function Get-SevenZip {
  $pf86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
  foreach ($p in @((Join-Path $env:ProgramFiles '7-Zip\7z.exe'), (Join-Path ([string]$pf86) '7-Zip\7z.exe'), (Join-Path $script:EmuRoot 'Tools\7-Zip\7z.exe'))) { if ($p -and (Test-Path $p)) { return $p } }
  $c = Get-Command 7z.exe -ErrorAction SilentlyContinue; if ($c) { return $c.Source }
  return $null
}

function Get-NameHint([string]$Text) {
  if (-not $Text) { return $null }
  $t = ' ' + (($Text.ToLower()) -replace '[_\.\-\[\]\(\)\\/,+]', ' ') + ' '
  $rules = @(
    @('dreamcast','dreamcast'), @('game ?cube|\bngc\b|\bgc\b|\bgcn\b','gc'), @('\bwii\b','wii'),
    @('playstation ?2|\bps2\b','ps2'), @('playstation portable|\bpsp\b','psp'), @('playstation|\bpsx\b|\bps1\b|\bpsone\b','psx'),
    @('saturn','saturn'), @('sega ?cd|mega ?cd|\bsegacd\b','segacd'), @('32x','sega32x'), @('genesis|mega ?drive|megadrive','genesis'),
    @('super nintendo|\bsnes\b|super famicom|\bsfc\b','snes'), @('\bn64\b|nintendo 64','n64'),
    @('game ?boy advance|\bgba\b','gba'), @('game ?boy colou?r|\bgbc\b','gbc'), @('game ?boy|\bgb\b','gb'),
    @('nintendo ds|\bnds\b','nds'), @('\bnes\b|famicom|nintendo entertainment','nes'),
    @('master ?system|mastersystem|\bsms\b','mastersystem'), @('game ?gear|gamegear','gamegear'),
    @('arcade|\bmame\b|fbneo|final ?burn|neo ?geo','arcade')
  )
  foreach ($r in $rules) { if ($t -match $r[0]) { return $r[1] } }
  return $null
}

function Get-UniquePath([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return $Path }
  $dir = Split-Path -Parent $Path; $base = [IO.Path]::GetFileNameWithoutExtension($Path); $ext = [IO.Path]::GetExtension($Path)
  $i = 2; while (Test-Path -LiteralPath (Join-Path $dir ("{0} ({1}){2}" -f $base,$i,$ext))) { $i++ }
  return (Join-Path $dir ("{0} ({1}){2}" -f $base,$i,$ext))
}

function Test-FileReady([string]$Path) {
  $ext = [IO.Path]::GetExtension($Path).ToLower()
  if ($script:PartialExt -contains $ext) { return $false }
  try { $fs = [IO.File]::Open($Path,'Open','Read','None'); $fs.Close() } catch { return $false }
  return $true
}

function Expand-Any([string]$Archive, [string]$Dest) {
  Write-EmuLog ('  extracting ' + (Split-Path -Leaf $Archive) + ' ...')
  if (-not (Test-Path $Dest)) { New-Item -ItemType Directory -Path $Dest -Force | Out-Null }
  if ([IO.Path]::GetExtension($Archive).ToLower() -eq '.zip') {
    try { [IO.Compression.ZipFile]::ExtractToDirectory($Archive, $Dest); return $true } catch { }
  }
  $7z = Get-SevenZip
  if (-not $7z) { Write-EmuLog "  ! 7-Zip not found - cannot open $(Split-Path -Leaf $Archive)"; return $false }
  & $7z x -y -aou -bso0 -bsp0 "-o$Dest" "$Archive" | Out-Null
  return ($LASTEXITCODE -le 1)
}

function Expand-ZipSmart([string]$ZipPath) {
  $dir = Split-Path -Parent $ZipPath
  if ([IO.Path]::GetExtension($ZipPath).ToLower() -eq '.zip') {
    $za = $null
    try {
      $za = [IO.Compression.ZipFile]::OpenRead($ZipPath)
      $entries = @($za.Entries | Where-Object { $_.Name -ne '' })
      if ($entries.Count -eq 1) {
        $dest = Get-UniquePath (Join-Path $dir $entries[0].Name)
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entries[0], $dest, $false)
        return $true
      }
    } catch { } finally { if ($za) { $za.Dispose() } }
  }
  $sub = Get-UniquePath (Join-Path $dir ([IO.Path]::GetFileNameWithoutExtension($ZipPath)))
  return (Expand-Any $ZipPath $sub)
}

function Expand-Nested([string]$Dir) {
  for ($pass = 0; $pass -lt 3; $pass++) {
    $arcs = @(Get-ChildItem -LiteralPath $Dir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $script:ArchiveExt -contains $_.Extension.ToLower() })
    if ($arcs.Count -eq 0) { break }
    Write-EmuLog ("  unpacking {0} inner archive(s)..." -f $arcs.Count)
    $n = 0
    foreach ($a in $arcs) {
      $n++; if (($n % 500) -eq 0) { Write-EmuLog ("    ...{0}/{1}" -f $n, $arcs.Count) }
      if (Expand-ZipSmart $a.FullName) { Remove-Item -LiteralPath $a.FullName -Force -ErrorAction SilentlyContinue }
    }
  }
}

function Get-RefFiles([IO.FileInfo]$Desc) {
  $refs = New-Object System.Collections.Generic.List[string]
  $ext = $Desc.Extension.ToLower(); $dir = $Desc.DirectoryName
  try {
    if ($ext -eq '.cue') { foreach ($l in (Get-Content -LiteralPath $Desc.FullName -ErrorAction Stop)) { if ($l -match '^\s*FILE\s+"?(.+?)"?\s+\S+\s*$') { $refs.Add((Join-Path $dir $Matches[1])) } } }
    elseif ($ext -eq '.gdi') { foreach ($l in (Get-Content -LiteralPath $Desc.FullName -ErrorAction Stop | Select-Object -Skip 1)) { if ($l -match '^\s*\d+\s+\d+\s+\d+\s+\d+\s+(?:"([^"]+)"|(\S+))') { $f = $Matches[1]; if (-not $f) { $f = $Matches[2] }; $refs.Add((Join-Path $dir $f)) } } }
    elseif ($ext -eq '.ccd') { foreach ($e in @('.img','.sub')) { $refs.Add((Join-Path $dir ($Desc.BaseName + $e))) } }
  } catch {}
  return @($refs | Where-Object { Test-Path -LiteralPath $_ })
}

function Move-RomFile([string]$Src, [string]$DestDir) {
  if (-not (Test-Path -LiteralPath $DestDir)) { New-Item -ItemType Directory -Path $DestDir -Force | Out-Null }
  $name = Split-Path -Leaf $Src; $dest = Join-Path $DestDir $name
  if (Test-Path -LiteralPath $dest) {
    if ((Get-Item -LiteralPath $dest).Length -eq (Get-Item -LiteralPath $Src).Length) { Remove-Item -LiteralPath $Src -Force; return 'dup' }
    $dest = Get-UniquePath $dest
  }
  [IO.File]::Move($Src, $dest); return 'ok'
}

# Looks inside GameCube / Wii disc images: ISO/GCM magic words, or the disc type stored in RVZ/WIA headers.
function Get-DiscMagicSystem([IO.FileInfo]$F) {
  $ext = $F.Extension.ToLower()
  try {
    $fs = [IO.File]::Open($F.FullName, 'Open', 'Read', 'ReadWrite')
    try {
      $buf = New-Object byte[] 128
      $n = $fs.Read($buf, 0, 128)
      if ($n -lt 80) { return $null }
      if ($ext -eq '.rvz' -or $ext -eq '.wia') {
        $magic = [Text.Encoding]::ASCII.GetString($buf, 0, 3)
        if ($magic -ne 'RVZ' -and $magic -ne 'WIA') { return $null }
        $t = ([int]$buf[0x48] -shl 24) -bor ([int]$buf[0x49] -shl 16) -bor ([int]$buf[0x4A] -shl 8) -bor [int]$buf[0x4B]
        if ($t -eq 1) { return 'gc' }
        if ($t -eq 2) { return 'wii' }
        return $null
      }
      if ($ext -eq '.iso' -or $ext -eq '.gcm') {
        if ($buf[0x18] -eq 0x5D -and $buf[0x19] -eq 0x1C -and $buf[0x1A] -eq 0x9E -and $buf[0x1B] -eq 0xA3) { return 'wii' }
        if ($buf[0x1C] -eq 0xC2 -and $buf[0x1D] -eq 0x33 -and $buf[0x1E] -eq 0x9F -and $buf[0x1F] -eq 0x3D) { return 'gc' }
      }
    } finally { $fs.Close() }
  } catch {}
  return $null
}

function Get-FileSystem([IO.FileInfo]$F, [string]$StageDir, [string]$ArchSys, [string]$NameHint) {
  $ext = $F.Extension.ToLower()
  if ($ext -eq '.md' -and $F.Length -lt 65536) { return $null }
  if (@('.iso','.gcm','.rvz','.wia') -contains $ext) { $m = Get-DiscMagicSystem $F; if ($m) { return $m } }
  if (@('.rvz','.wia','.gcz') -contains $ext) { $fh = Get-NameHint $F.BaseName; if ($fh -eq 'wii' -or $fh -eq 'gc') { return $fh } }
  if ($script:UniqueExt.ContainsKey($ext)) { return $script:UniqueExt[$ext] }
  if ($script:AmbigExt.ContainsKey($ext)) {
    $rel = $F.DirectoryName.Substring([Math]::Min($StageDir.Length, $F.DirectoryName.Length))
    $h = Get-NameHint $rel; if ($h) { return $h }
    if ($ArchSys) { return $ArchSys }
    if ($NameHint) { return $NameHint }
    return $script:AmbigExt[$ext]
  }
  return $null
}

function Import-StagedFolder([string]$StageDir, [string]$GameName, [string]$NameHint, [string]$ForceSystem) {
  $result = @{}; $dups = 0; $unsorted = 0; $unsortedList = New-Object System.Collections.Generic.List[string]
  $files = @(Get-ChildItem -LiteralPath $StageDir -Recurse -File -ErrorAction SilentlyContinue)
  $archSys = $ForceSystem
  if (-not $archSys) {
    $vote = $files | ForEach-Object { $e = $_.Extension.ToLower(); if ($script:UniqueExt.ContainsKey($e) -and -not ($e -eq '.md' -and $_.Length -lt 65536)) { $script:UniqueExt[$e] } } | Group-Object | Sort-Object Count -Descending | Select-Object -First 1
    if ($vote) { $archSys = $vote.Name } elseif ($NameHint) { $archSys = $NameHint }
  }
  if ($archSys -eq 'arcade') {
    foreach ($f in ($files | Where-Object { $script:ArchiveExt -contains $_.Extension.ToLower() })) { $r = Move-RomFile $f.FullName (Join-Path $script:RomRoot 'arcade'); if ($r -eq 'ok') { $result['arcade'] = 1 + [int]$result['arcade'] } else { $dups++ } }
    return @{ Counts = $result; Dups = $dups; Unsorted = 0 }
  }
  $map = @{}
  foreach ($f in $files) { $map[$f.FullName] = Get-FileSystem $f $StageDir $archSys $NameHint }
  $moved = @{}
  $descs = @($files | Where-Object { (@('.gdi','.cue','.ccd') -contains $_.Extension.ToLower()) -and $map[$_.FullName] -and ($script:DiscSystems -contains $map[$_.FullName]) })
  foreach ($d in $descs) {
    if ($moved.ContainsKey($d.FullName)) { continue }
    $sys = $map[$d.FullName]
    $sameDir = @($descs | Where-Object { $_.DirectoryName -eq $d.DirectoryName })
    $atRoot = ($d.DirectoryName.TrimEnd('\','/') -eq $StageDir.TrimEnd('\','/'))
    if ($sameDir.Count -eq 1 -and -not $atRoot) { $name = Split-Path -Leaf $d.DirectoryName } elseif ($sameDir.Count -eq 1 -and $GameName) { $name = $GameName } else { $name = $d.BaseName }
    $name = ($name -replace '[<>:"/\\|?*]', '_').Trim()
    $members = @($d.FullName) + @(Get-RefFiles $d)
    $target = Join-Path (Join-Path $script:RomRoot $sys) $name
    $existing = Join-Path $target $d.Name
    if ((Test-Path -LiteralPath $existing) -and ((Get-Item -LiteralPath $existing).Length -eq $d.Length)) { $dups++; foreach ($m in $members) { $moved[$m] = 1 }; continue }
    if (Test-Path -LiteralPath $target) { $target = Get-UniquePath $target }
    foreach ($m in $members) { if (-not $moved.ContainsKey($m) -and (Test-Path -LiteralPath $m)) { Move-RomFile $m $target | Out-Null; $moved[$m] = 1 } }
    $result[$sys] = 1 + [int]$result[$sys]
  }
  foreach ($f in $files) {
    if ($moved.ContainsKey($f.FullName) -or -not (Test-Path -LiteralPath $f.FullName)) { continue }
    $sys = $map[$f.FullName]; $ext = $f.Extension.ToLower()
    if (-not $sys) {
      if ($script:AmbigExt.ContainsKey($ext)) { $ud = Join-Path (Join-Path $script:RomRoot '_unsorted') ($GameName -replace '[<>:"/\\|?*]', '_'); Move-RomFile $f.FullName $ud | Out-Null; $unsorted++; $unsortedList.Add($f.Name) }
      continue
    }
    if (($script:DiscSystems -contains $sys) -and -not ($script:SingleImageExt -contains $ext) -and -not $script:UniqueExt.ContainsKey($ext)) { continue }
    $r = Move-RomFile $f.FullName (Join-Path $script:RomRoot $sys)
    if ($r -eq 'ok') { if (@('.bin','.img','.sub','.raw') -notcontains $ext -or @('genesis','sega32x','mastersystem','ps2') -contains $sys) { $result[$sys] = 1 + [int]$result[$sys] } } else { $dups++ }
  }
  return @{ Counts = $result; Dups = $dups; Unsorted = $unsorted; UnsortedNames = @($unsortedList) }
}

function Import-RomItem([string]$Path, [switch]$MoveOriginal, [string]$ForceSystem, [string]$ExtraHint, [switch]$RequireRomContent) {
  $item = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
  if (-not $item -or $item.PSIsContainer) { return $null }
  $ext = $item.Extension.ToLower()
  if ($ext -eq '.torrent') { Write-EmuLog "  skip (torrent, untouched): $($item.Name)"; return $null }
  if ($script:PartialExt -contains $ext) { Write-EmuLog "  still downloading: $($item.Name)"; return @{ Pending = $item.Name } }
  $isArchive = $script:ArchiveExt -contains $ext
  if (-not $isArchive -and -not $script:UniqueExt.ContainsKey($ext) -and -not $script:AmbigExt.ContainsKey($ext)) { return $null }
  if (-not (Test-FileReady $item.FullName)) { Write-EmuLog "  skip (still downloading / in use): $($item.Name)"; return @{ Pending = $item.Name } }
  $hint = Get-NameHint ($item.BaseName + ' ' + $ExtraHint)
  if ($RequireRomContent -and $isArchive -and -not $hint -and -not $ForceSystem) {
    $looks = $false
    try {
      if ($ext -eq '.zip') { $za = [IO.Compression.ZipFile]::OpenRead($item.FullName); $looks = [bool]($za.Entries | Where-Object { $script:UniqueExt.ContainsKey([IO.Path]::GetExtension($_.Name).ToLower()) } | Select-Object -First 1); $za.Dispose() }
      else { $7z = Get-SevenZip; if ($7z) { $lst = & $7z l -ba "$($item.FullName)" 2>$null; $looks = [bool]($lst | Where-Object { $script:UniqueExt.ContainsKey([IO.Path]::GetExtension(($_ -replace '\s+$','')).ToLower()) } | Select-Object -First 1) } }
    } catch {}
    if (-not $looks) { Write-EmuLog "  skip (no ROMs detected inside): $($item.Name)"; return $null }
  }
  Write-EmuLog ("Importing {0} ({1:N0} MB)..." -f $item.Name, ($item.Length / 1MB))
  $stage = Join-Path $script:StageRoot ([guid]::NewGuid().ToString('N').Substring(0,10))
  New-Item -ItemType Directory -Path $stage -Force | Out-Null
  try {
    if ($isArchive) {
      if (-not (Expand-Any $item.FullName $stage)) { Write-EmuLog "  ! could not extract $($item.Name)"; return $null }
      if ($hint -ne 'arcade' -and $ForceSystem -ne 'arcade') { Expand-Nested $stage }
    } else {
      Copy-Item -LiteralPath $item.FullName -Destination $stage -Force
    }
    $res = Import-StagedFolder $stage $item.BaseName $hint $ForceSystem
    $total = 0; foreach ($k in $res.Counts.Keys) { $total += $res.Counts[$k]; Write-EmuLog ("  -> {0}: +{1}" -f $k, $res.Counts[$k]) }
    if ($res.Dups) { Write-EmuLog ("  ({0} already in library, skipped)" -f $res.Dups) }
    if ($res.Unsorted) { Write-EmuLog ('  WARNING: {0} file(s) could not be matched to a console and were moved to ROMs\_unsorted\{1}\ (ES-DE ignores that folder): {2}' -f $res.Unsorted, ($item.BaseName -replace '[<>:"/\\|?*]', '_'), (@($res.UnsortedNames) -join ', ')) }
    if ($MoveOriginal -and ($total + $res.Dups) -gt 0) {
      $bdir = $script:BackupDir; $sk = @($res.Counts.Keys); if ($sk.Count -eq 1) { $bdir = Join-Path $script:BackupDir $sk[0] } elseif ($ForceSystem) { $bdir = Join-Path $script:BackupDir $ForceSystem }
      if (-not (Test-Path $bdir)) { New-Item -ItemType Directory -Path $bdir -Force | Out-Null }
      if ($isArchive) { Move-Item -LiteralPath $item.FullName -Destination (Get-UniquePath (Join-Path $bdir $item.Name)) -Force } else { Remove-Item -LiteralPath $item.FullName -Force }
    }
    return @{ Counts = $res.Counts; Total = $total; Dups = $res.Dups; Name = $item.Name; Unsorted = [int]$res.Unsorted; UnsortedNames = @($res.UnsortedNames); UnsortedDir = (Join-Path (Join-Path $script:RomRoot '_unsorted') ($item.BaseName -replace '[<>:"/\\|?*]', '_')) }
  } finally { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
}

function Get-SystemGames([string]$Sys) {
  $dir = Join-Path $script:RomRoot $Sys
  if (-not (Test-Path -LiteralPath $dir)) { return @() }
  if ($script:PlaylistMap.Contains($Sys)) { $exts = $script:PlaylistMap[$Sys][3] } elseif ($script:CountExt.ContainsKey($Sys)) { $exts = $script:CountExt[$Sys] } else { return @() }
  $all = @(Get-ChildItem -LiteralPath $dir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $exts -contains $_.Extension.ToLower() })
  $descDirs = @{}; foreach ($f in $all) { if (@('.cue','.gdi','.ccd','.m3u') -contains $f.Extension.ToLower()) { $descDirs[$f.DirectoryName] = 1 } }
  return @($all | Where-Object { -not (($_.Extension.ToLower() -eq '.bin') -and $descDirs.ContainsKey($_.DirectoryName)) })
}

function Get-LibraryCounts {
  $o = [ordered]@{}; foreach ($s in $script:Systems) { $o[$s] = @(Get-SystemGames $s).Count }; return $o
}

function ConvertTo-JsonString([string]$s) {
  $s = $s.Replace('\','\\').Replace('"','\"').Replace([string][char]13,'\r').Replace([string][char]10,'\n').Replace([string][char]9,'\t')
  return '"' + $s + '"'
}

function Update-RetroArchPlaylists {
  $pl = Join-Path $script:RADir 'playlists'
  if (-not (Test-Path $pl)) { New-Item -ItemType Directory -Path $pl -Force | Out-Null }
  $summary = [ordered]@{}; $LF = $script:LF
  foreach ($sys in $script:PlaylistMap.Keys) {
    $m = $script:PlaylistMap[$sys]; $db = $m[0] + '.lpl'; $core = Join-Path $script:RADir ('cores\' + $m[1] + '_libretro.dll')
    $file = Join-Path $pl $db
    $games = @(Get-SystemGames $sys | Sort-Object FullName)
    if ($games.Count -eq 0) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force }; continue }
    $sysDir = (Join-Path $script:RomRoot $sys).TrimEnd('\')
    $descCount = @{}; foreach ($g in $games) { $descCount[$g.DirectoryName] = 1 + [int]$descCount[$g.DirectoryName] }
    $items = New-Object System.Collections.Generic.List[string]
    foreach ($g in $games) {
      $label = [IO.Path]::GetFileNameWithoutExtension($g.Name)
      if ($g.DirectoryName.TrimEnd('\') -ne $sysDir -and $descCount[$g.DirectoryName] -eq 1) { $label = Split-Path -Leaf $g.DirectoryName }
      $items.Add(('    {{"path": {0}, "label": {1}, "core_path": {2}, "core_name": {3}, "crc32": "DETECT", "db_name": {4}}}' -f (ConvertTo-JsonString $g.FullName), (ConvertTo-JsonString $label), (ConvertTo-JsonString $core), (ConvertTo-JsonString $m[2]), (ConvertTo-JsonString $db)))
    }
    $json = '{' + $LF + '  "version": "1.5",' + $LF + ('  "default_core_path": {0},' -f (ConvertTo-JsonString $core)) + $LF + ('  "default_core_name": {0},' -f (ConvertTo-JsonString $m[2])) + $LF + '  "label_display_mode": 0,' + $LF + '  "right_thumbnail_mode": 0,' + $LF + '  "left_thumbnail_mode": 0,' + $LF + '  "sort_mode": 0,' + $LF + '  "items": [' + $LF + ($items -join (',' + $LF)) + $LF + '  ]' + $LF + '}' + $LF
    [IO.File]::WriteAllText($file, $json, (New-Object System.Text.UTF8Encoding($false)))
    $summary[$db] = $games.Count
  }
  Write-EmuLog ("RetroArch playlists refreshed: {0} playlist(s)" -f $summary.Count)
  return $summary
}

function Invoke-RomImport([string[]]$Paths, [switch]$MoveOriginals, [switch]$RequireRomContent) {
  Initialize-EmuFolders
  $tot = @{}; $pending = @(); $n = 0; $unsorted = 0; $unsortedNames = @(); $unsortedDirs = @()
  foreach ($p in $Paths) {
    if (-not (Test-Path -LiteralPath $p)) { continue }
    if ((Get-Item -LiteralPath $p).PSIsContainer) { $targets = @(Get-ChildItem -LiteralPath $p -File | ForEach-Object { $_.FullName }) } else { $targets = @($p) }
    foreach ($t in $targets) {
      $r = Import-RomItem -Path $t -MoveOriginal:$MoveOriginals -RequireRomContent:$RequireRomContent
      if ($r -and $r.Pending) { $pending += $r.Pending; continue }
      if ($r -and $r.Counts) { foreach ($k in $r.Counts.Keys) { $tot[$k] = [int]$tot[$k] + $r.Counts[$k]; $n += $r.Counts[$k] } }
      if ($r -and $r.Unsorted) { $unsorted += [int]$r.Unsorted; $unsortedNames += @($r.UnsortedNames); $unsortedDirs += $r.UnsortedDir }
    }
  }
  $pls = Update-RetroArchPlaylists
  return @{ Counts = $tot; Total = $n; Pending = $pending; Playlists = $pls; Unsorted = $unsorted; UnsortedNames = $unsortedNames; UnsortedDirs = $unsortedDirs }
}
