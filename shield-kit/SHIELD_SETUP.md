# NVIDIA Shield Setup (RetroArch + Dolphin)

Everything here is official and free. No ROMs or BIOS files are included.

## Files in this folder
| File | What it is |
|---|---|
| `RetroArch_aarch64.apk` | Official 64-bit RetroArch for Android (libretro buildbot, stable - same release line as the PC build) |
| `APKs\dolphin-2609b.apk` | Official Dolphin 2609b for Android (dolphin-emu.org) for GameCube / Wii |
| `platform-tools\` | Google's official ADB tools (optional, only needed for installing over Wi-Fi) |
| `Sync-To-Shield.ps1` | Copies your `ROMs` library to a USB drive, the Shield's network share, or over ADB |

Official download pages if you ever need fresh copies:
- RetroArch: https://buildbot.libretro.com/stable/ (pick the newest version > android > RetroArch_aarch64.apk) or Google Play "RetroArch Plus"
- Dolphin: https://dolphin-emu.org/download/ (Android .apk) or Google Play "Dolphin Emulator"
- ES-DE for Android (optional all-in-one frontend) is a paid official release: https://es-de.org/

## 1. Install the apps
**Easiest:** Install RetroArch Plus and Dolphin Emulator from the Google Play Store on the Shield.

**Sideload instead (APKs in this kit):**
1. Shield: Settings > Device Preferences > About > click *Build* 7 times (developer mode).
2. Settings > Device Preferences > Developer options > turn on **Network debugging**. Note the IP shown.
3. On the PC, in this folder: `platform-tools\adb.exe connect <SHIELD-IP>:5555` (accept the prompt on the TV), then
   `platform-tools\adb.exe install RetroArch_aarch64.apk` and `platform-tools\adb.exe install APKs\dolphin-2609b.apk`.
   (Or copy the APKs to a USB stick and open them with a file manager app on the Shield.)

## 2. Copy your games - USB drive or network share (SMB) first
**Recommended: USB drive or the Shield's network share (SMB).** ADB copies one file at a time, which is painfully slow for big sets (the NES library is thousands of small files). Use ADB only for a handful of files.

Run **Sync-To-Shield.ps1** (shortcut: `Emulator\Shortcuts\Sync to Shield.lnk`):
- USB drive (best): `.\Sync-To-Shield.ps1 -Target E:\` then plug the drive into the Shield.
- Network share (SMB): Shield Settings > Device Preferences > Storage > *Transfer files over local network* ON, then `.\Sync-To-Shield.ps1 -Target \\SHIELD\internal`
- ADB over Wi-Fi (small jobs only): `.\Sync-To-Shield.ps1 -Adb -ShieldIp 192.168.x.x` (copies to /sdcard/ROMs)
- Only some systems: add `-Systems nes,snes,n64,dreamcast`. Add `-IncludeSaves` to carry PC save files over.

### Carrying saves over
The PC build keeps saves in one folder per core (`Saves\Flycast\game.srm`). To let Shield RetroArch find them, turn on **Settings > Saving > Sort Saves into Folders by Core Name** (and *Sort Save States into Folders by Core Name* for states) before copying with `-IncludeSaves`.

## 3. Set up RetroArch on the Shield
1. Main Menu > Online Updater > **Core Downloader**: install Mesen (NES), Snes9x (SNES), Mupen64Plus-Next (N64), Flycast (Dreamcast), Genesis Plus GX (Genesis/Master System/Game Gear/Sega CD), PicoDrive (32X), SwanStation (PS1), Gambatte (GB/GBC), mGBA (GBA), melonDS (DS), PPSSPP (PSP), FinalBurn Neo (Arcade).
2. Online Updater > Update Assets, Controller Profiles, Core Info Files, Databases.
3. Import Content > Scan Directory > pick the `ROMs` folder (USB or /storage/emulated/0/ROMs) > *Scan This Directory*. Playlists appear per system. (Dreamcast games sit in one folder per game; the scan finds each .gdi file.)
4. Settings > Video > Output > Driver: **vulkan** (falls back to gl if a core needs it). Settings > Input > Hotkeys > Menu Toggle Controller Combo: **L3 + R3** (same as the PC).

## 4. Dolphin on the Shield
Open Dolphin > *Add Folder* > pick `ROMs/gc` (and `ROMs/wii`). GameCube controller layout is mapped to the Shield controller automatically. Use Settings > Graphics > Vulkan for best speed on the Shield's Tegra X1.

## 5. PlayStation 2 on the Shield (not included)
RetroArch's PS2 cores are not practical on a Tegra X1, and Dolphin does not play PS2. The usual option is **NetherSX2** (a community build of AetherSX2). It is not on Google Play and not part of this kit - download it yourself from its own project page and sideload it. It needs a **PS2 BIOS dumped from your own console** (put it in the BIOS folder NetherSX2 asks for on first start). Expect only light PS2 games to be playable on a Shield (Tegra X1); the PC (PCSX2) is the place for PS2.

## 6. Controllers
- **Bluetooth (Xbox, PlayStation, 8BitDo, Shield controller):** Shield Settings > Remotes & Accessories > Add accessory, then put the pad in pairing mode. RetroArch auto-configures it.
- **USB pads:** plug straight into the Shield's USB port.
- In-game menu: **L3 + R3** (press both sticks).

## BIOS files you must supply yourself (dump them from your own consoles)
| System | Needed? | Files (exact names) | Put them in |
|---|---|---|---|
| PlayStation 1 (SwanStation / Beetle PSX) | **Required** | `scph5501.bin` (USA), `scph5500.bin` (Japan), `scph5502.bin` (Europe) - one that matches your games | RetroArch `system` folder |
| PlayStation 2 (NetherSX2 on Shield, PCSX2 on PC) | **Required** | one PS2 BIOS dump (`SCPH-xxxxx` .bin, e.g. a SCPH-70012 or SCPH-77001 set) | NetherSX2 BIOS folder (Shield) / `PCSX2\bios` (PC) |
| Sega Saturn (Beetle Saturn) | **Required** | `sega_101.bin` (Japan) and `mpr-17933.bin` (USA/Europe) | RetroArch `system` folder |
| Sega CD (Genesis Plus GX) | **Required** for Sega CD games | `bios_CD_U.bin` / `bios_CD_E.bin` / `bios_CD_J.bin` | RetroArch `system` folder |
| Dreamcast (Flycast) | Optional | `dc_boot.bin` and `dc_flash.bin` - without them Flycast uses its built-in replacement BIOS, which runs many games but with lower compatibility | RetroArch `system/dc` folder |
| NES, SNES, N64, Genesis, GB/GBC, GBA, GameCube, Wii, PSP, Arcade (FBNeo) | Not needed for normal games | - | - |

## Notes
- Performance on Shield: NES/SNES/Genesis/GB/GBA/PS1/Dreamcast/N64 run great; GameCube runs well on many titles; Wii and PS2 are hit-and-miss on Tegra X1.
