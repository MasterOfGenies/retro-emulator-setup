# Launch-ImportGui.ps1 - starts the ROM importer window. If anything fails to start, a dialog explains why (instead of failing silently).
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$gui = Join-Path $root 'Import-Roms-GUI.ps1'
$logDir = Join-Path $root 'Logs'
try {
  if (-not (Test-Path -LiteralPath $gui)) { throw ('Missing file: ' + $gui) }
  & $gui
} catch {
  $msg = ($_ | Out-String).Trim()
  try { New-Item -ItemType Directory -Path $logDir -Force | Out-Null; Add-Content -LiteralPath (Join-Path $logDir 'gui-error.log') -Value ('[{0}] launcher: {1}' -f (Get-Date -Format 's'), $msg) } catch {}
  try {
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show(("The ROM importer hit an error and could not continue:" + [Environment]::NewLine + [Environment]::NewLine + $msg + [Environment]::NewLine + [Environment]::NewLine + 'Details were saved to ' + (Join-Path $logDir 'gui-error.log')), 'Import ROMs - error', 'OK', 'Error')
  } catch {}
  exit 1
}
