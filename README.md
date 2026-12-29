# Juno DI Revived

**Version:** `1.0.0`  
**Supported Platforms:** **macOS** (Apple Silicon macOS 11–28+ & Intel macOS 10.14+), **Windows** (Windows 10/11 x64), and **Linux** (x86_64 `.deb` / `.rpm` / `.AppImage`).

A lightweight, native cross-platform **Patch Editor & Librarian** for the **Roland JUNO-Di** synthesizer, powered by **Rust (`midir` + Tauri v2)**. Uses native **CoreMIDI** on macOS, **WinMM** on Windows, and **ALSA** on Linux—requiring zero proprietary Roland kernel drivers.

---

## Downloads (macOS, Windows & Linux)

Pre-built installers for all three operating systems are automatically built and attached on the [**Releases**](https://github.com/cutthill/Juno-DI-Revived/releases) page:

- **macOS:** `.dmg` / `.app` (`aarch64` for Apple Silicon macOS 11–28+, `x64` for Intel macOS 10.14+). *On first launch, right-click `Juno DI Revived.app` → **Open** (ad-hoc signed).*
- **Windows:** `_x64-setup.exe` (NSIS installer) or `_x64_en-US.msi`.
- **Linux:** `_amd64.deb` (Debian/Ubuntu) or `_amd64.AppImage`.

---

## Hardware Setup (`GENERIC` Class-Compliant USB Mode)

Because Roland discontinued its proprietary `VENDOR` USB driver for modern operating systems, set your JUNO-Di once to use built-in class-compliant USB-MIDI (works plug-and-play on macOS, Windows 10/11, and Linux!):

1. Unplug the USB cable from the JUNO-Di.
2. Press **[MENU]** → **SYSTEM** → **[ENTER]**.
3. Navigate to the **MIDI** tab → **USB Driver** → set to **`GENERIC`**.
4. Press **[EXIT]**, power the JUNO-Di **OFF and back ON**, and plug in the USB cable.

*(Tip: If your physical keyboard plays at a fixed velocity, click **`KBD VEL: REAL`** in the app's LCD bar—or go to `MENU → SYSTEM → KBD/CTRL` on the synth—to restore full velocity sensitivity.)*

---

## Features

- **Unified Librarian:**
  - **User Bank (`U001–U128`):** Fast 128-slot hardware scanner, category & text filter, permanent write-to-slot with readback verification, and full 128-patch `.junobank.json` + `.syx` backups.
  - **Factory Preset Browser:** Switch to any of the **1,082 Factory Presets (`PR-A`–`PR-I`)** or **128 GM2 Patches** and immediately pull all 4 Tones, Filters, Envelopes & MFX into the editor.
  - **Cross-Platform Local Library:** Save unlimited patches locally (`~/Library/Application Support/JunoDiRevived` on macOS, `%APPDATA%\JunoDiRevived` on Windows, `~/.local/share/JunoDiRevived` on Linux), import/export standard Roland `.syx` files, and non-destructively audition patches in Temporary memory.
- **8-Tab Deep Patch Editor:**
  1. **Common & Structure (TMT):** Tuning, Mono/Poly/Portamento, Global Offsets, Structure 1&2 / 3&4 (`Type 1–10` + `Boosters`), and visual 4-Tone Keyboard & Velocity Split/Fade zone bars.
  2. **WG / Pitch:** Stereo PCM Wave L/R (`0–16384`), Wave Gain, FXM, Pitch Keyfollow, and 5-stage bipolar Pitch Envelope graph.
  3. **TVF (Filter):** `OFF / LPF / BPF / HPF / PKG / LPF2 / LPF3`, Cutoff, Resonance, Velocity curves, and 5-stage TVF Envelope graph.
  4. **TVA (Amp):** Level, Pan, Tone Delay (with musical note sync), Keyboard Bias, and TVA Amplitude Envelope graph.
  5. **LFO & Step:** Dual LFO 1 & 2 + interactive drag-to-draw **16-Step LFO Sequencer**.
  6. **Matrix Ctrl:** All 4 Matrix Control buses (110 sources × 34 destinations × per-Tone `OFF/ON/REV` routing).
  7. **Effects (MFX):** All 80 MFX algorithms (`00: THROUGH` – `79: VOCODER`), Chorus, Reverb, and per-Tone sends.
  8. **4-Tone Grid:** Classic Roland side-by-side 4-column Tone comparison editor.
- **Velocity Layer Audition Bar:** Built-in `C3 / C4 / Maj7 / Min9` triggers with a live **Velocity (`1–127`)** slider to test multi-velocity layers directly from your computer.
- **Native macOS Menu Bar & Roland JUNO Styling:** Full macOS Menu Bar integration (`File`, `Edit`, `JUNO-Di`) for quick library saving (`⌘S`), `.syx` export (`⇧⌘S`), importing (`⌘O`), bank backups (`⌘B`), and hardware sync (`⌘R` / `⌘P` / `⇧⌘W`), styled in classic Roland JUNO Blue, Red, Silver, and Black.

---

## Building from Source

### Prerequisites
- **Rust** (`stable` toolchain via [rustup.rs](https://rustup.rs) or Homebrew)
- **Linux only:** `sudo apt-get install libwebkit2gtk-4.1-dev libappindicator3-dev librsvg2-dev patchelf libasound2-dev`
- *(Optional for installer bundling)* Node.js 20+ (`npm install && npx tauri build`) or `cargo install tauri-cli` (`cargo tauri build`)

### Run Tests & Build
```bash
cd src-tauri
cargo test
cargo build --release
```

### Build & Upload Both macOS DMGs (`aarch64` + `x64`) Locally
```bash
./release_macos_dmgs.sh           # Builds Apple Silicon & Intel DMGs into ./dist-macos/
./release_macos_dmgs.sh v1.0.0    # Builds and uploads both DMGs to a GitHub Release tag
```

## Documentation Reference

Roland's official **JUNO-Di MIDI Implementation** manual is available directly from Roland Support:  
https://www.roland.com/global/support/by_product/juno-di/owners_manuals/

## License

MIT License — see [LICENSE](LICENSE).
