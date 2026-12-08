# AutoFisch Xperimental

**A free, open-source community derivative of OpenMacro XTernal for Roblox Fisch**

---

## Upstream Attribution & Credits

This project is a non-commercial derivative work based on **OpenMacro XTernal**.

- **Original Project:** OpenMacro XTernal
- **Original Developer & Designer:** misery ([@anorexc](https://github.com/anorexc))
- **Original Maintainer:** shinkting ([@Invermatic1](https://github.com/Invermatic1))
- **Original Community:** [Join the OpenMacro Discord](https://discord.gg/openmacro)
- **Project Repository:** [hamiaski/Xperimental](https://github.com/hamiaski/Xperimental) (maintained by Hakki)

All original copyright notices, [`LICENSE`](LICENSE), and [`NOTICE`](NOTICE) are preserved in full, and this derivative is released under the same **GNU Affero General Public License v3.0 only (`AGPL-3.0-only`)**.

---

## What is AutoFisch Xperimental?

AutoFisch Xperimental builds on OpenMacro XTernal's external memory-based architecture (reading Roblox's internal memory directly instead of relying on fragile pixel/screen capture) and adds custom rod minigames, real-time catch tracking, stalling controls, event/hunt monitors, a refreshed multi-tab UI + Mini HUD, and dual-source auto-updating.

---

## Key Additions Over Stock XTernal (`v0.2.63`)

- **12 Custom Rod Controllers (`custom/CustomRods.ahk`):**
  - `Halibut Harpoon` (Perfect-Catch-First tuning, prioritizes fish retention before chasing warning marks)
  - `Empyrean Duskwire`, `Fallen Rod`, `Oppressor` (parry bar), `Noiseform`
  - `Black Fairy` (Soul Judgement), `Dred` (glitched fish), `Soulseamed Felina` (broken stitches)
  - `Xorcist` (static ability), `Record Breaker` (record disc), `Eidolon` (inverted control)
  - `Masterline` (dynamic multi-passive composition across supported rod controllers + runtime invert auto-detection)
- **Real-Time Current Catch Tracker (`custom/CatchTracker.ahk`):**
  - Live detection of fish species, traits (`Possessed`, `Glitched`, `Alpha`, `Shiny`, `Sparkling`), mutations, weight, and rarity using official Fischipedia catalogs (388 mutations & 1,761 species)
  - Dual-line tracking for `Bellona's Waraxe` (`L` / `R`)
  - Bobber-mouth attachment matching & other-player bobber exclusion to prevent swapping with nearby players' fish
  - Live fishing / reeling / stalling duration timer (`m:ss` / `h:mm:ss`) on Dashboard & Mini HUD
- **Lullaby Dashboard Mode & Stalling Mode:**
  - Lullaby mode selector (`Prismatic`, `Serene`, `Quickening`, `Strengthening`, `Resistant`, `Fortuitous`) directly in the Dashboard Rod card (shown automatically when Lullaby is equipped)
  - Toggleable Stalling Mode (`F8` / Dashboard button), including right-edge touch-and-release stalling (`25% <-> 50%`) for low-control Lullaby setups (such as Fractured Tryhard) with automatic fallback to normal Lullaby clicks when Stall is OFF or bar control is high
- **Terminus Hunts, Event Notifier & Snapshot Inspector:**
  - 25-wave Terminus boss & hazard tracking (`custom/HuntGimmicks.ahk`)
  - Fisch Event Notifier tab (Season, Boss Hunt, Global Hunt countdowns + live server world state) and Active Server Hunts tab (`custom/FischEvents.ahk`)
  - Memory/GUI Snapshot Inspector (`F6`, `custom/Inspector.ahk`) and Hunt Capture toggle (`F7`)
- **Modern Multi-Tab UI & Wider Mini HUD (`ui/Gui.ahk`):**
  - Sidebar navigation with theme customization and real-time rod swap detection (`500ms` watch interval + actively equipped Character Tool priority)
  - Wider `420px` Mini HUD with clear spacing, auto-sizing `LIVE`/`Last` catch lines, Rod + Lullaby mode display, live Fishing Timer / Terminus Wave indicator, and full hotkey bar (`Mode | Stall | Capture`)
- **Dual-Source Auto-Update (`custom/ModUpdater.ahk` + `custom/ApplyUpdateMerge.ps1`):**
  - On startup (for non-git end-user installs), checks `hamiaski/Xperimental` first for tested releases, then checks upstream OpenMacro XTernal releases and automatically applies custom mods via 3-way merge + syntax validation

---

## Requirements & Usage

1. **Windows 10 / 11 (64-bit)** and **[AutoHotkey v2](https://www.autohotkey.com/)** (`AutoHotkey64.exe`).
2. Download the repository as a **ZIP archive** from [hamiaski/Xperimental](https://github.com/hamiaski/Xperimental) (`Code -> Download ZIP`) and extract it to a normal folder.
   - Note: End-user startup auto-update runs automatically in extracted ZIP folders (without `.git`). Cloned `.git` working trees are intentionally protected so local development changes are not overwritten.
3. Run `Main.ahk` with AutoHotkey v2.

### Default Hotkeys

| Hotkey | Action |
| --- | --- |
| `F1` / Configured | Start / Stop macro |
| `F3` / Configured | Fix / Re-attach Roblox |
| `F5` | Toggle `AUTO` / `MANUAL` (Minigame-Only) mode |
| `F6` | Capture GUI & memory debug snapshot |
| `F7` | Toggle Hunt Capture logging |
| `F8` | Toggle Stalling Mode (`ON` / `OFF`) |

---

## FAQ

**Q: Is this project free and open-source?**  
A: Yes. Both OpenMacro XTernal and AutoFisch Xperimental are completely free, non-commercial, and open-source under `AGPL-3.0-only`.

**Q: How does auto-update work?**  
A: When launched from a standard (non-`.git`) folder with Automatic Updates enabled:
1. It checks `custom/mod_manifest.json` on `hamiaski/Xperimental` (`main` branch). If a newer `mod_version` is published, it downloads, validates syntax, preserves local learned catch databases and `settings/`/`captures/`, and restarts.
2. If your version is already up to date, it checks upstream OpenMacro XTernal for newer base releases and auto-patches custom mods on top using 3-way merge.

**Q: Where can I get support for the original OpenMacro XTernal?**  
A: Visit the official [OpenMacro Discord](https://discord.gg/openmacro).

---

## License, Copyright & NOTICE

Original OpenMacro XTernal: Copyright (c) 2026 (@anorexc).  
AutoFisch Xperimental derivative modifications: Copyright (c) 2026 Hakki ([hamiaski/Xperimental](https://github.com/hamiaski/Xperimental)).

This software is licensed under the **GNU Affero General Public License, version 3.0 only (`AGPL-3.0-only`)**. See [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE) in the repository root for full terms.

Summary of license terms:
- **You may** use, study, modify, and redistribute this software, **provided** your version is also licensed under `AGPL-3.0-only` with complete Corresponding Source made available.
- **AGPL Section 13:** If you run a modified version that users interact with over a network, you must make that version's complete Corresponding Source available to them under `AGPL-3.0-only`.
- **Attribution (`NOTICE`):** Any redistribution or derivative work must retain [`LICENSE`](LICENSE), [`NOTICE`](NOTICE), and all copyright/license/authorship notices in source files and documentation/About credits.
- **No closed-source reuse:** You may NOT incorporate this code into closed-source or proprietary software, or strip copyright, license, or attribution notices.
- **Third-party components:** Files inside `library/` are third-party works owned by their respective authors under their own licenses.

Original OpenMacro upstream contribution guidelines are retained in [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`CLA.md`](CLA.md).
