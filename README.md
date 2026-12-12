# Retro Emulator Setup — Windows PC + NVIDIA Shield

Portable **Windows PC + NVIDIA Shield** retro gaming setup built around **ES-DE** (console-style frontend), **RetroArch** (most systems), **standalone Dolphin** (GameCube / Wii) and **standalone PCSX2** (PS2), plus a **dark-mode, asynchronous ROM Importer**.

> **No ROMs, BIOS files, artwork, saves, or emulator binaries are included.**
> This repository contains only scripts, configuration files and documentation. Supply your own legally obtained games and BIOS dumps.

## Repository layout

```
Import-Roms-GUI.ps1            Dark-mode ROM Importer window (place in the Emulator root)
Import-New-Roms.ps1            Command-line importer for the _drop_here folder (Emulator root)
scripts/
  Emu-Common.ps1               Shared import, system detection and playlist logic
  Finish-Setup.ps1             Idempotent setup/maintenance pass (installs missing pieces, rebuilds playlists)
  Launch-ImportGui.ps1         Error-catching launcher for the importer (writes Logs\gui-error.log)
configs/
  es-de/
    es_settings.xml            ES-DE settings (Iconic theme, dark-modern, 4x AA, 2 GB VRAM)
    custom_systems/
      es_systems.xml           Default emulators: standalone Dolphin (GC/Wii), standalone PCSX2 (PS2),
                               SwanStation (PS1), FinalBurn Neo (Arcade)
      es_find_rules.xml        Tells ES-DE where RetroArch, Dolphin and PCSX2 live
    dreamcast-flatten.txt      Rename to flatten.txt and put in ROMs\dreamcast so per-game folders show as one list
  retroarch/
    retroarch.cfg              Vulkan, fullscreen, controller exit combo, quit back to ES-DE
    config/<Core>/<Core>.opt   Per-core options (Flycast, Mupen64Plus-Next, SwanStation,
                               Beetle PSX HW, Genesis Plus GX, Mesen)
  dolphin/
    Dolphin.ini                Vulkan backend, fullscreen, GC/Wii game paths
    GFX.ini                    4x internal resolution, 4x MSAA, anisotropy
    GCPadNew.ini               GameCube pad pre-mapped to an SDL gamepad
  pcsx2/
    PCSX2.ini                  6x upscale (~4K), 16x AF, DualShock 2 pad pre-mapped, SettingsVersion set
shield-kit/
  SHIELD_SETUP.md              NVIDIA Shield setup guide (apps, cores, BIOS table, controllers)
  Sync-To-Shield.ps1           Copies ROMs/saves to a USB drive, SMB share, or over ADB
.gitignore                     Blocks ROMs, BIOS, archives, binaries, artwork, saves, playlists, logs, backups
```

### Path placeholders

Configs that need absolute paths use `C:\Users\YOUR_USERNAME\Desktop\Emulator`. Replace `YOUR_USERNAME` with your Windows user name (or your own folder) before copying them in. The PowerShell scripts locate everything relative to their own folder, so they work from any location (or set the `EMU_ROOT` environment variable).

## Installed folder layout (on the PC)

```
Emulator\
  Import-Roms-GUI.ps1   Import-New-Roms.ps1
  Scripts\              Emu-Common.ps1, Finish-Setup.ps1, Launch-ImportGui.ps1
  ROMs\<system>\        Your games (nes, snes, n64, dreamcast, gc, wii, genesis, psx, ps2, ...)
  RetroArch\            Portable RetroArch + cores (cores\*_libretro.dll)
  Dolphin\              Portable Dolphin (portable.txt present) - config in Dolphin\User\Config\
  PCSX2\                Portable PCSX2 (portable.ini present) - config in PCSX2\inis\
  ES-DE\                Portable ES-DE (portable.txt present) - data in ES-DE\ES-DE\
  Saves\  States\  Logs\  Shield-Kit\  _drop_here\  _archive_backup\
```

## Installing the emulators (all free / open source)

1. Create `%USERPROFILE%\Desktop\Emulator`.
2. **ES-DE** — download the Windows portable build from https://es-de.org/ and extract it to `Emulator\ES-DE`. Keep `portable.txt`.
3. **RetroArch** — download the Windows 64-bit build from https://www.retroarch.com/ (or https://buildbot.libretro.com/stable/) and extract it to `Emulator\RetroArch`. Install cores with *Online Updater > Core Downloader*: Mesen (NES), Snes9x (SNES), Mupen64Plus-Next (N64), Flycast (Dreamcast), Genesis Plus GX (Genesis / Master System / Game Gear / Sega CD), PicoDrive (32X), SwanStation and Beetle PSX HW (PS1), Gambatte (GB/GBC), mGBA (GBA), Beetle Saturn, PPSSPP (PSP), melonDS (DS), FinalBurn Neo (Arcade).
4. **Dolphin** — download the Windows build from https://dolphin-emu.org/download/ and extract it to `Emulator\Dolphin`. Create an empty `portable.txt` next to `Dolphin.exe`.
5. **PCSX2** — download the Windows build from https://pcsx2.net/ and extract it to `Emulator\PCSX2`. Create an empty `portable.ini` next to `pcsx2-qt.exe`.
6. **7-Zip** (used to unpack archives) — https://www.7-zip.org/.
7. Copy the files from this repo:
   | From repo | To |
   |---|---|
   | `Import-Roms-GUI.ps1`, `Import-New-Roms.ps1` | `Emulator\` |
   | `scripts\*` | `Emulator\Scripts\` |
   | `configs/es-de/es_settings.xml` | `Emulator\ES-DE\ES-DE\settings\` |
   | `configs/es-de/custom_systems/*` | `Emulator\ES-DE\ES-DE\custom_systems\` |
   | `configs/es-de/dreamcast-flatten.txt` | `Emulator\ROMs\dreamcast\flatten.txt` |
   | `configs/retroarch/retroarch.cfg` | `Emulator\RetroArch\` |
   | `configs/retroarch/config/*` | `Emulator\RetroArch\config\` |
   | `configs/dolphin/*` | `Emulator\Dolphin\User\Config\` |
   | `configs/pcsx2/PCSX2.ini` | `Emulator\PCSX2\inis\` |
   | `shield-kit/*` | `Emulator\Shield-Kit\` |
8. Optional: `Scripts\Finish-Setup.ps1` downloads any missing emulators/cores, applies defaults, rebuilds playlists and creates the desktop shortcuts **Play Retro Games** and **Import ROMs**.

### Theme

The frontend uses the **Iconic** theme (`iconic-es-de`), *dark-modern* color scheme, *textlist* view. Themes are not included; install Iconic from ES-DE's theme downloader (Main Menu > UI Settings > Theme Downloader).

## ROM Importer (dark mode)

Open `Import-Roms-GUI.ps1` (or the **Import ROMs** desktop shortcut, which runs `Scripts\Launch-ImportGui.ps1`). Drag `.zip` / `.7z` archives or ROM files onto the window, or use *Select ZIP / 7z File(s)...*. The import runs in the background so the window stays responsive even with multi-GB archives. It inspects archive contents (including nested archives), detects the system — including header-based Wii vs. GameCube detection for `.iso`, `.gcm`, `.rvz`, `.wia` — unpacks into `ROMs\<system>\`, moves originals to `_archive_backup\`, rebuilds RetroArch playlists and shows per-system counts. Anything it cannot classify goes to `ROMs\_unsorted\` and the importer shows a warning with that folder's location.

Command-line alternative: put archives in `_drop_here\` and run `.\Import-New-Roms.ps1`.

## RTX 4080 SUPER graphics presets

2D systems are left at native resolution for crisp pixels; 3D systems are upscaled:

| System | Emulator / core | Preset |
|---|---|---|
| Dreamcast | Flycast | Internal resolution 2560x1920, 16x anisotropic filtering |
| N64 | Mupen64Plus-Next | 2560x1440 (16:9) / 1920x1440 (4:3), 4x MSAA |
| PS1 | SwanStation | 8x resolution scale, 4x MSAA, PGXP, true color |
| PS1 (alt) | Beetle PSX HW | 8x internal resolution, PGXP (memory only), 32bpp |
| GameCube / Wii | Dolphin | 4x internal resolution, 4x MSAA, Vulkan |
| PS2 | PCSX2 | 6x upscale (~4K), 16x anisotropic filtering, Vulkan |

RetroArch runs with the Vulkan video driver in fullscreen.

## Controllers

Xbox / PlayStation / 8BitDo / generic pads are auto-configured. In RetroArch, **L1 + R1 + Start + Select** exits the game (`input_quit_gamepad_combo = 4`) and `quit_on_close_content` returns straight to ES-DE. Dolphin and PCSX2 have pre-mapped SDL gamepad profiles; if Dolphin lists your pad under its model name, pick it once in Dolphin's controller settings.

## NVIDIA Shield

See [`shield-kit/SHIELD_SETUP.md`](shield-kit/SHIELD_SETUP.md). `shield-kit/Sync-To-Shield.ps1` copies the library to a USB drive, the Shield's SMB share, or over ADB. APKs and ADB platform-tools are not included; download them from the official sources listed in the guide.

## BIOS

No BIOS files are included. PS1, PS2, Saturn and Sega CD need BIOS files dumped from hardware you own; Dreamcast is optional. Exact file names and folders are in `shield-kit/SHIELD_SETUP.md`.
