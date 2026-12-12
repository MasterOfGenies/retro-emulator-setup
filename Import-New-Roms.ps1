# Import-New-Roms.ps1 - import finished .zip/.7z ROM archives (or ROM files) and refresh RetroArch playlists
# Usage:  .\Import-New-Roms.ps1                 (imports everything in _drop_here, moves originals to _archive_backup)
#         .\Import-New-Roms.ps1 -Path "C:\Users\YOUR_USERNAME\Downloads\SNES.zip" -KeepOriginals
param([string[]]$Path, [switch]$KeepOriginals)
. (Join-Path $PSScriptRoot 'Scripts\Emu-Common.ps1')
if (-not $Path -or $Path.Count -eq 0) { $Path = @($script:DropDir) }
$r = Invoke-RomImport -Paths $Path -MoveOriginals:(-not $KeepOriginals)
Write-Host ''
Write-Host ("Imported {0} game(s)." -f $r.Total) -ForegroundColor Green
foreach ($k in $r.Counts.Keys) { Write-Host ("  {0}: +{1}" -f $k, $r.Counts[$k]) }
if ($r.Pending.Count) { Write-Host ("Still downloading / in use (skipped): " + ($r.Pending -join ', ')) -ForegroundColor Yellow }
Write-Host 'Library:'; $c = Get-LibraryCounts; foreach ($k in $c.Keys) { if ($c[$k] -gt 0) { Write-Host ("  {0,-13} {1}" -f $k, $c[$k]) } }
