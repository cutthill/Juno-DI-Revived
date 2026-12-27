# Juno DI Revived

**Version:** `0.1.0` (Early Preview)  
**Platform:** **macOS only** (Apple Silicon / SwiftUI / CoreMIDI, macOS 14.0+). *Windows and Linux are not supported.*

A native macOS Patch Editor and Librarian for the **Roland JUNO-Di** synthesizer, built to keep the JUNO-Di working cleanly on modern macOS (through macOS 28+) with zero proprietary kernel extensions or third-party dependencies.

## Download (macOS Pre-Built App)

1. Go to the **Releases** page and download `JUNO-Di-Editor-v0.1.0-macOS.zip` (**macOS only**).
2. Unzip it to get `JUNO-Di Editor.app`.
3. Because this preview build is ad-hoc signed, right-click `JUNO-Di Editor.app` → **Open** the first time you launch it (or allow it in **System Settings → Privacy & Security**).

## Hardware Setup (`GENERIC` Class-Compliant USB Mode)

Because Roland discontinued its proprietary `VENDOR` USB driver for modern macOS, configure your JUNO-Di once to use Apple's built-in class-compliant CoreMIDI driver:

1. Unplug the USB cable from the JUNO-Di.
2. Press **[MENU]** → **SYSTEM** → **[ENTER]**.
3. Navigate to the **MIDI** tab → **USB Driver** → set to **`GENERIC`**.
4. Press **[EXIT]**, power the JUNO-Di **OFF and back ON**, and plug in the USB cable.

## Building & Running from Source

### Option 1: Build Native `.app` Bundle
```zsh
./bundle_app.sh
open "JUNO-Di Editor.app"
```

### Option 2: Open in Xcode
Open `Package.swift` directly in Xcode and press **Run (`⌘R`)**.

### Option 3: Command Line
```zsh
swift test
swift run JunoDiEditor
```

## Architecture

- **`Sources/JunoCore/JunoSysEx.swift`** — Roland `00H 00H 3AH` SysEx framing (`RQ1` / `DT1`), 28-bit 7-bit MIDI address math, Roland checksums, 2-byte/4-byte `#` nibbled parameter codecs, and `.syx` import/export.
- **`Sources/JunoCore/JunoMIDIManager.swift`** — CoreMIDI hot-plug discovery for `Roland JUNO Series`, Active Sensing (`0xFE`) filtering, 22 ms bulk packet pacing, real-time parameter coalescing, and live MIDI/SysEx monitor.
- **`Sources/JunoCore/JunoPatchModel.swift`** — Byte-preserving 9-block JUNO-Di Patch model (`Common`, `MFX`, `Chorus`, `Reverb`, `TMT`, `Tone 1–4`).
- **`Sources/JunoCore/JunoCatalogs.swift`** — Official Roland JUNO-Di categories (`0–38`), all 80 MFX types (`00–79`), 110 Matrix Control sources, 34 Matrix destinations, and bank tables.
- **`Sources/JunoDiEditor/`** — Unified SwiftUI Librarian (`User 001–128`, all `1,082 Factory Presets + GM2`, `Mac Local Library`, `.syx` / JSON bank backup) and 8-tab Patch Editor (`Common & Structure`, `WG / Pitch`, `TVF`, `TVA`, `LFO & 16-Step LFO`, `Matrix Ctrl`, `Effects`, and `4-Tone Grid`).

## Documentation Reference

Roland's official **JUNO-Di MIDI Implementation** manual is available directly from Roland Support (not redistributed in this repository):  
https://www.roland.com/global/support/by_product/juno-di/owners_manuals/

## License

MIT License — see [LICENSE](LICENSE).
