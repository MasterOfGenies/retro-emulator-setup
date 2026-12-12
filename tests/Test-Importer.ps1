# Test-Importer.ps1 - self-contained tests for scripts\Emu-Common.ps1 (import, system detection, playlists).
# Builds a throwaway fake library under a temp folder (EMU_ROOT), never touches your real Emulator folder.
# Run:  pwsh -File tests\Test-Importer.ps1      (Windows PowerShell 5.1 works too; 7-Zip needed for the .7z test)
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ('emu-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $root -Force | Out-Null
$env:EMU_ROOT = $root
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts/Emu-Common.ps1')
$script:LogSink = { param($l) }   # keep test output quiet
$script:Fail = 0; $script:Pass = 0
function Check([string]$Name, [bool]$Cond, [string]$Detail = '') {
  if ($Cond) { $script:Pass++; Write-Host "  PASS  $Name" -ForegroundColor Green }
  else { $script:Fail++; Write-Host "  FAIL  $Name  $Detail" -ForegroundColor Red }
}
function New-Bytes([string]$Path, [int]$Size, [hashtable]$Patch = @{}) {
  $b = New-Object byte[] $Size
  foreach ($k in $Patch.Keys) { $v = $Patch[$k]; for ($i = 0; $i -lt $v.Length; $i++) { $b[$k + $i] = $v[$i] } }
  $d = Split-Path -Parent $Path; if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
  [IO.File]::WriteAllBytes($Path, $b)
}
function New-Zip([string]$Zip, [string]$FromDir) {
  if (Test-Path -LiteralPath $Zip) { Remove-Item -LiteralPath $Zip -Force }
  [IO.Compression.ZipFile]::CreateFromDirectory($FromDir, $Zip)
}
function Rom([string]$Sys) { Join-Path $script:RomRoot $Sys }
function Files([string]$Dir) { if (Test-Path -LiteralPath $Dir) { @(Get-ChildItem -LiteralPath $Dir -Recurse -File) } else { @() } }
$src = Join-Path $root 'src'; New-Item -ItemType Directory -Path $src -Force | Out-Null
Initialize-EmuFolders

Write-Host 'Disc header detection'
$gcMagic = @{ 0x1C = [byte[]](0xC2, 0x33, 0x9F, 0x3D) }
$wiiMagic = @{ 0x18 = [byte[]](0x5D, 0x1C, 0x9E, 0xA3) }
New-Bytes (Join-Path $src 'Mystery Disc A.iso') 4096 $gcMagic
New-Bytes (Join-Path $src 'Mystery Disc B.iso') 4096 $wiiMagic
New-Bytes (Join-Path $src 'Mystery Disc C.rvz') 4096 @{ 0 = [byte[]](0x52, 0x56, 0x5A, 0x01); 0x48 = [byte[]](0, 0, 0, 1) }
New-Bytes (Join-Path $src 'Mystery Disc D.rvz') 4096 @{ 0 = [byte[]](0x52, 0x56, 0x5A, 0x01); 0x48 = [byte[]](0, 0, 0, 2) }
Check 'GameCube ISO magic -> gc'  ((Get-DiscMagicSystem (Get-Item -LiteralPath (Join-Path $src 'Mystery Disc A.iso'))) -eq 'gc')
Check 'Wii ISO magic -> wii'      ((Get-DiscMagicSystem (Get-Item -LiteralPath (Join-Path $src 'Mystery Disc B.iso'))) -eq 'wii')
Check 'RVZ disc type 1 -> gc'     ((Get-DiscMagicSystem (Get-Item -LiteralPath (Join-Path $src 'Mystery Disc C.rvz'))) -eq 'gc')
Check 'RVZ disc type 2 -> wii'    ((Get-DiscMagicSystem (Get-Item -LiteralPath (Join-Path $src 'Mystery Disc D.rvz'))) -eq 'wii')
$r = Invoke-RomImport -Paths @((Join-Path $src 'Mystery Disc A.iso'), (Join-Path $src 'Mystery Disc B.iso'), (Join-Path $src 'Mystery Disc C.rvz'), (Join-Path $src 'Mystery Disc D.rvz'))
Check 'GC discs land in ROMs/gc'   ((Files (Rom 'gc')).Count -eq 2)
Check 'Wii discs land in ROMs/wii' ((Files (Rom 'wii')).Count -eq 2)

Write-Host 'Name hints'
Check 'hint: Sony PlayStation 2'      ((Get-NameHint 'Sony PlayStation 2 - Game (USA)') -eq 'ps2')
Check 'hint: PlayStation (PS1)'       ((Get-NameHint 'Sony - PlayStation - Game') -eq 'psx')
Check 'hint: Game Boy Advance'        ((Get-NameHint 'Nintendo - Game Boy Advance') -eq 'gba')
Check 'hint: Mega Drive'              ((Get-NameHint 'Sega Mega Drive collection') -eq 'genesis')
Check 'hint: none for plain title'    ($null -eq (Get-NameHint 'Super Cool Adventure (USA)'))
Check 'hint: "4 GB" is not Game Boy'  ($null -eq (Get-NameHint 'Windows backup 4 GB'))
Check 'hint: "SMS export" not Master System' ($null -eq (Get-NameHint 'Phone SMS export'))

Write-Host 'PS1 cue/bin archive'
$g = Join-Path $src 'psxgame/Cool Racer (USA)'; New-Item -ItemType Directory -Path $g -Force | Out-Null
New-Bytes (Join-Path $g 'Cool Racer (USA) (Track 1).bin') 2352
New-Bytes (Join-Path $g 'Cool Racer (USA) (Track 2).bin') 2352
Set-Content -LiteralPath (Join-Path $g 'Cool Racer (USA).cue') -Value @('FILE "Cool Racer (USA) (Track 1).bin" BINARY', '  TRACK 01 MODE2/2352', '    INDEX 01 00:00:00', 'FILE "Cool Racer (USA) (Track 2).bin" BINARY', '  TRACK 02 AUDIO', '    INDEX 01 00:00:00')
$z = Join-Path $src 'Sony PlayStation - Cool Racer (USA).zip'; New-Zip $z (Join-Path $src 'psxgame')
$r = Invoke-RomImport -Paths @($z)
$cue = @(Files (Rom 'psx') | Where-Object Extension -eq '.cue')
Check 'cue imported into psx'           ($cue.Count -eq 1)
Check 'both bins sit next to the cue'   ($cue.Count -eq 1 -and @(Get-ChildItem -LiteralPath $cue[0].DirectoryName -Filter *.bin).Count -eq 2)
Check 'counted as one game'             ($r.Counts['psx'] -eq 1) ("counts: $($r.Counts['psx'])")
Check 'ES-DE single-entry folder: psx\Cool Racer (USA).cue\Cool Racer (USA).cue' (Test-Path -LiteralPath (Join-Path (Rom 'psx') 'Cool Racer (USA).cue/Cool Racer (USA).cue'))

Write-Host 'Dreamcast GDI'
$g = Join-Path $src 'dc/Sky Pirates (USA)'; New-Item -ItemType Directory -Path $g -Force | Out-Null
New-Bytes (Join-Path $g 'track01.bin') 2352; New-Bytes (Join-Path $g 'track02.raw') 2352; New-Bytes (Join-Path $g 'track03.bin') 2352
Set-Content -LiteralPath (Join-Path $g 'Sky Pirates (USA).gdi') -Value @('3', '1 0 4 2352 track01.bin 0', '2 756 0 2352 track02.raw 0', '3 45000 4 2352 track03.bin 0')
$z = Join-Path $src 'Dreamcast - Sky Pirates.zip'; New-Zip $z (Join-Path $src 'dc')
$r = Invoke-RomImport -Paths @($z)
$gdi = @(Files (Rom 'dreamcast') | Where-Object Extension -eq '.gdi')
Check 'gdi imported'                    ($gdi.Count -eq 1)
Check 'all 3 tracks next to the gdi'    ($gdi.Count -eq 1 -and @(Get-ChildItem -LiteralPath $gdi[0].DirectoryName -File | Where-Object { $_.Extension -in '.bin', '.raw' }).Count -eq 3)
Check 'ES-DE single-entry folder: dreamcast\Sky Pirates (USA).gdi\Sky Pirates (USA).gdi' (Test-Path -LiteralPath (Join-Path (Rom 'dreamcast') 'Sky Pirates (USA).gdi/Sky Pirates (USA).gdi'))
Check 'no flatten.txt created (ES-DE: experimental, can corrupt gamelists)' (-not (Test-Path -LiteralPath (Join-Path (Rom 'dreamcast') 'flatten.txt')))

Write-Host 'PAL PS1 game keeps its LibCrypt .sbi file'
$g = Join-Path $src 'pal/Euro Kart (Europe)'; New-Item -ItemType Directory -Path $g -Force | Out-Null
New-Bytes (Join-Path $g 'Euro Kart (Europe).bin') 2352; New-Bytes (Join-Path $g 'Euro Kart (Europe).sbi') 64
Set-Content -LiteralPath (Join-Path $g 'Euro Kart (Europe).cue') -Value @('FILE "Euro Kart (Europe).bin" BINARY', '  TRACK 01 MODE2/2352', '    INDEX 01 00:00:00')
$z = Join-Path $src 'PSX - Euro Kart.zip'; New-Zip $z (Join-Path $src 'pal')
$null = Invoke-RomImport -Paths @($z)
Check '.sbi sits next to the cue'       (Test-Path -LiteralPath (Join-Path (Rom 'psx') 'Euro Kart (Europe).cue/Euro Kart (Europe).sbi'))

Write-Host 'NES pack: zip of zips, odd file names'
$p = Join-Path $src 'nespack'; New-Item -ItemType Directory -Path $p -Force | Out-Null
$names = @('Alpha Quest (USA) [!]', "Beta's Run (Europe) (Rev 1)", 'Gamma & Delta (Japan) {proto}', 'Ünïcode Hero (World)')
foreach ($n in $names) {
  $one = Join-Path $src ('one_' + [guid]::NewGuid().ToString('N').Substring(0, 6)); New-Item -ItemType Directory -Path $one -Force | Out-Null
  New-Bytes (Join-Path $one ($n + '.nes')) 40976 @{ 0 = [byte[]](0x4E, 0x45, 0x53, 0x1A) }
  New-Zip (Join-Path $p ($n + '.zip')) $one
}
$z = Join-Path $src 'Nintendo - NES - pack.zip'; New-Zip $z $p
$r = Invoke-RomImport -Paths @($z)
$nes = @(Files (Rom 'nes') | Where-Object Extension -eq '.nes')
Check 'all 4 NES games imported (brackets, quotes, unicode)' ($nes.Count -eq 4) ("got $($nes.Count): $(($nes | ForEach-Object Name) -join ' | ')")
Check 'no leftover zips in ROMs/nes'    (@(Files (Rom 'nes') | Where-Object Extension -eq '.zip').Count -eq 0)

Write-Host 'Re-import is a no-op (duplicates)'
$r = Invoke-RomImport -Paths @($z)
Check 'same pack again adds nothing'    ($r.Total -eq 0) ("total $($r.Total)")
Check 'still 4 NES files'               (@(Files (Rom 'nes') | Where-Object Extension -eq '.nes').Count -eq 4)

Write-Host 'Different game, same file name and size is NOT a duplicate'
$a = Join-Path $src 'dupA'; $b = Join-Path $src 'dupB'
New-Bytes (Join-Path $a 'Same Name.sfc') 1024 @{ 0 = [byte[]](1) }
New-Bytes (Join-Path $b 'Same Name.sfc') 1024 @{ 0 = [byte[]](2) }
$r1 = Invoke-RomImport -Paths @((Join-Path $a 'Same Name.sfc'))
$r2 = Invoke-RomImport -Paths @((Join-Path $b 'Same Name.sfc'))
Check 'both SNES files kept'            (@(Files (Rom 'snes')).Count -eq 2) ("got $(@(Files (Rom 'snes')).Count)")
$c = Join-Path $src 'dupC'; New-Bytes (Join-Path $c 'Same Name.sfc') 1024 @{ 0 = [byte[]](3) }
$null = Invoke-RomImport -Paths @((Join-Path $c 'Same Name.sfc')) -MoveOriginals
Check 'third different file imported, not deleted as a "duplicate"' (@(Files (Rom 'snes')).Count -eq 3)
$d2 = Join-Path $src 'dupD'; New-Bytes (Join-Path $d2 'Same Name.sfc') 1024 @{ 0 = [byte[]](3) }
$r = Invoke-RomImport -Paths @((Join-Path $d2 'Same Name.sfc'))
Check 'true duplicate (same content) is skipped' ($r.Total -eq 0 -and @(Files (Rom 'snes')).Count -eq 3)

Write-Host 'Unknown disc image goes to _unsorted, not lost'
New-Bytes (Join-Path $src 'Some Game (USA).iso') 4096
$r = Invoke-RomImport -Paths @((Join-Path $src 'Some Game (USA).iso'))
Check 'ambiguous iso -> _unsorted'      ($r.Unsorted -eq 1)
Check 'file exists in _unsorted'        (@(Files (Join-Path $script:RomRoot '_unsorted')).Count -eq 1)

Write-Host '.7z archive (needs 7-Zip)'
if (Get-SevenZip) {
  $g = Join-Path $src 'gba7z'; New-Bytes (Join-Path $g 'Pocket Tale (USA).gba') 4096
  $z7 = Join-Path $src 'Pocket Tale.7z'; & (Get-SevenZip) a -bso0 -bsp0 $z7 (Join-Path $g '*') | Out-Null
  $r = Invoke-RomImport -Paths @($z7)
  Check '.7z GBA imported'              (@(Files (Rom 'gba')).Count -eq 1)
} else { Write-Host '  SKIP  7-Zip not installed' -ForegroundColor Yellow }

Write-Host 'Multi-disc PS1 game with .m3u'
$g = Join-Path $src 'multi/Epic Saga (USA)'; New-Item -ItemType Directory -Path $g -Force | Out-Null
foreach ($d in 1, 2) {
  New-Bytes (Join-Path $g "Epic Saga (USA) (Disc $d).bin") 2352
  Set-Content -LiteralPath (Join-Path $g "Epic Saga (USA) (Disc $d).cue") -Value @("FILE `"Epic Saga (USA) (Disc $d).bin`" BINARY", '  TRACK 01 MODE2/2352', '    INDEX 01 00:00:00')
}
$z = Join-Path $src 'PS1 - Epic Saga (USA).zip'; New-Zip $z (Join-Path $src 'multi')
$r = Invoke-RomImport -Paths @($z)
$pl = Join-Path $script:RADir 'playlists/Sony - PlayStation.lpl'
$j = Get-Content -LiteralPath $pl -Raw | ConvertFrom-Json
$epic = @($j.items | Where-Object { $_.label -like 'Epic Saga*' })
Check 'multi-disc game shows once in the playlist' ($epic.Count -eq 1) ("entries: $(($epic | ForEach-Object label) -join ' | ')")
Check 'multi-disc entry points at an .m3u'         ($epic.Count -eq 1 -and $epic[0].path -like '*.m3u')
$m3u = Join-Path (Rom 'psx') 'Epic Saga (USA).m3u/Epic Saga (USA).m3u'
Check 'ES-DE single-entry folder: psx\Epic Saga (USA).m3u\Epic Saga (USA).m3u' (Test-Path -LiteralPath $m3u)
Check '.m3u lists disc 1 then disc 2'   ((Test-Path -LiteralPath $m3u) -and ((@(Get-Content -LiteralPath $m3u) -join '|') -eq 'Epic Saga (USA) (Disc 1).cue|Epic Saga (USA) (Disc 2).cue'))
Check 'multi-disc label is the game name' ($epic.Count -eq 1 -and $epic[0].label -eq 'Epic Saga (USA)')

Write-Host 'Multi-disc CHD set'
$g = Join-Path $src 'chd'; foreach ($d in 1, 2, 3) { New-Bytes (Join-Path $g "Space Odyssey (USA) (Disc $d).chd") 2048 }
$z = Join-Path $src 'PlayStation - Space Odyssey.zip'; New-Zip $z $g
$r = Invoke-RomImport -Paths @($z)
$m3u = Join-Path (Rom 'psx') 'Space Odyssey (USA).m3u/Space Odyssey (USA).m3u'
Check 'CHD discs grouped under one .m3u' ((Test-Path -LiteralPath $m3u) -and @(Get-Content -LiteralPath $m3u).Count -eq 3)
Check 'counted as one game'             ($r.Counts['psx'] -eq 1)

Write-Host 'Playlists'
$all = @(Get-ChildItem -LiteralPath (Join-Path $script:RADir 'playlists') -Filter *.lpl)
$ok = $true; foreach ($f in $all) { try { $null = Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json } catch { $ok = $false } }
Check 'every playlist is valid JSON'    ($ok -and $all.Count -gt 0)
$nesPl = Get-Content -LiteralPath (Join-Path $script:RADir 'playlists/Nintendo - Nintendo Entertainment System.lpl') -Raw | ConvertFrom-Json
Check 'NES playlist has 4 entries'      (@($nesPl.items).Count -eq 4)
Check 'unicode label survives'          (@($nesPl.items | Where-Object label -eq 'Ünïcode Hero (World)').Count -eq 1)
$c = Get-LibraryCounts
Check 'library count: psx = 4 games'    ($c['psx'] -eq 4) ("psx = $($c['psx'])")

Write-Host 'Tidy-up of a library imported by the old version'
$old = Join-Path (Rom 'saturn') 'Old Game (USA)'; New-Item -ItemType Directory -Path $old -Force | Out-Null
New-Bytes (Join-Path $old 'Old Game (USA).bin') 2352; Set-Content -LiteralPath (Join-Path $old 'Old Game (USA).cue') -Value 'FILE "Old Game (USA).bin" BINARY'
$old2 = Join-Path (Rom 'saturn') 'Big Quest (USA)'; New-Item -ItemType Directory -Path $old2 -Force | Out-Null
foreach ($d in 1, 2) { New-Bytes (Join-Path $old2 "Big Quest (USA) (Disc $d).bin") 2352; Set-Content -LiteralPath (Join-Path $old2 "Big Quest (USA) (Disc $d).cue") -Value "FILE `"Big Quest (USA) (Disc $d).bin`" BINARY" }
$odc = Join-Path (Rom 'dreamcast') 'Retro Racer'; New-Item -ItemType Directory -Path $odc -Force | Out-Null
New-Bytes (Join-Path $odc 'track01.bin') 2352; Set-Content -LiteralPath (Join-Path $odc 'disc.gdi') -Value @('1', '1 0 4 2352 track01.bin 0')
Set-Content -LiteralPath (Join-Path (Rom 'dreamcast') 'flatten.txt') -Value 'ES-DE flatten marker: shows games from per-game subfolders as one flat list.'
Update-DiscLayout
Check 'old single-disc folder renamed'  (Test-Path -LiteralPath (Join-Path (Rom 'saturn') 'Old Game (USA).cue/Old Game (USA).cue'))
Check 'old multi-disc folder -> .m3u'   (Test-Path -LiteralPath (Join-Path (Rom 'saturn') 'Big Quest (USA).m3u/Big Quest (USA).m3u'))
Check 'old "disc.gdi" named after its folder' (Test-Path -LiteralPath (Join-Path (Rom 'dreamcast') 'Retro Racer.gdi/Retro Racer.gdi'))
Check 'old flatten.txt removed'         (-not (Test-Path -LiteralPath (Join-Path (Rom 'dreamcast') 'flatten.txt')))
Update-DiscLayout
Check 'tidy-up is safe to run twice'    ((Test-Path -LiteralPath (Join-Path (Rom 'saturn') 'Old Game (USA).cue/Old Game (USA).cue')) -and @(Get-ChildItem -LiteralPath (Rom 'saturn') -Directory).Count -eq 2)

Write-Host 'Downloads scan safety (RequireRomContent)'
$dl = Join-Path $src 'Downloads'; $doc = Join-Path $src 'docs'; New-Item -ItemType Directory -Path $dl -Force | Out-Null
New-Bytes (Join-Path $doc 'disk.iso') 4096; Set-Content -LiteralPath (Join-Path $doc 'README.md') -Value 'notes'
New-Zip (Join-Path $dl 'Windows backup 4 GB.zip') $doc
New-Zip (Join-Path $dl 'project-notes.zip') $doc
foreach ($f in @(Get-ChildItem -LiteralPath $dl -File)) { $null = Import-RomItem -Path $f.FullName -MoveOriginal -RequireRomContent }
Check 'non-game zips stay in Downloads' (@(Get-ChildItem -LiteralPath $dl -File).Count -eq 2) ("left: $((Get-ChildItem -LiteralPath $dl -File | ForEach-Object Name) -join ', ')")
Check 'nothing from them imported as Game Boy' (@(Files (Rom 'gb')).Count -eq 0)

Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
Write-Host ("{0} passed, {1} failed" -f $script:Pass, $script:Fail) -ForegroundColor $(if ($script:Fail) { 'Red' } else { 'Green' })
exit $script:Fail
