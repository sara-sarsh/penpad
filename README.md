<div align="center">

<img src="Assets/AppIcon.png" alt="PenPad 3D App Icon" width="128" height="128" />

# PenPad

**Turn any iPad + Apple Pencil or capacitive stylus into a 120 Hz low-latency drawing tablet & precision cursor for macOS — over local Wi-Fi, with zero App Store fees, zero subscriptions, and zero 7-day Xcode expiry.**

**[English](README.md) | [فارسی (Persian)](README.fa.md)**

[![Release](https://img.shields.io/github/v/release/sara-sarsh/penpad?style=flat-square&color=0ea5e9)](https://github.com/sara-sarsh/penpad/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/sara-sarsh/penpad/ci.yml?style=flat-square&label=build%20%26%20test)](https://github.com/sara-sarsh/penpad/actions)
[![License: MIT](https://img.shields.io/badge/License-MIT-22c55e?style=flat-square)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-1e293b?style=flat-square&logo=apple)](https://github.com/sara-sarsh/penpad)
[![Bilingual EN/FA](https://img.shields.io/badge/i18n-EN%20%7C%20FA-8b5cf6?style=flat-square)](README.fa.md)
[![AI Agent Ready](https://img.shields.io/badge/agents-llms.txt%20%7C%20AGENTS.md-f59e0b?style=flat-square)](llms.txt)

</div>

---

## Why PenPad?

Apple Sidecar turns your iPad into a **second monitor**, not a dedicated graphics tablet under your hand. Commercial tools require subscriptions, App Store accounts, or Apple Pencil-only hardware.

**PenPad** gives you the real **screenless graphics tablet (Wacom Intuos–style) experience** on macOS using a native zero-dependency Swift host app and an instant Safari/PWA client on iPad:

- **Works with any stylus** — Apple Pencil, third-party active styluses, and simple capacitive styluses (`touch` or `pen` protocol auto-detected).
- **Zero 7-day expiry** — runs as a fullscreen Safari Web App (`Add to Home Screen`), no Apple Developer account or weekly Xcode re-signing required.
- **120 Hz ProMotion responsive** — pure `Network.framework` WebSocket + `CGEvent` injection, batched coalesced pointer events, pixel-space One-Euro smoothing, and capacitive liftoff-hook removal.
- **Non-selecting cursor by default** — moving the stylus moves the Mac cursor cleanly **without selecting text**. **Double-tap & drag** (or hold the left-thumb **Drag** button) to select text or draw; switch to **Write** mode for continuous handwriting.
- **Battery-optimized on both Mac & iPad** — demand-driven App Nap, event-driven `NWPathMonitor`, conditional Accessibility timer, O(1) incremental canvas rendering, optional **60 Hz Battery Saver** mode (`1×` DPR), and smart idle Wake Lock release.
- **Fully bilingual (English & Persian / RTL)** — switch live in both the macOS app and iPad client.
- **100% local & private** — no cloud, no telemetry servers, no external CDNs.

---

## Comparison

| Feature | **PenPad** | Apple Sidecar | Astropad Slate | Weylus |
| --- | :---: | :---: | :---: | :---: |
| Screenless tablet feel (eyes on Mac) | **Yes** | No (2nd display) | Yes | Partial |
| Works with cheap/capacitive styluses | **Yes (Auto)** | Apple Pencil only | Apple Pencil only | Partial |
| Non-selecting cursor + double-tap drag | **Yes** | No | No | No |
| Zero App Store / free & open source | **Yes (MIT)** | Built-in | Paid | Yes |
| Zero 7-day sideload expiry | **Yes (PWA)** | Yes | App Store | Yes (Web) |
| Custom Mac writing region + aspect lock | **Yes** | No | Yes | No |
| Battery Saver (60 Hz + demand App Nap) | **Yes** | N/A | Unknown | No |
| Bilingual English & Persian (RTL) | **Yes** | OS locale | No | No |

---

## Architecture

```mermaid
flowchart LR
    subgraph iPad["iPad (Safari / Fullscreen PWA)"]
        P["PointerEvent Pipeline\n(120Hz / 60Hz Eco)"]
        F["Pixel-Space One-Euro\n+ Liftoff Hook Fix"]
        G["O(1) Incremental\nGhost Ink Canvas"]
        T["Cursor Mode +\nDouble-Tap & Drag"]
        P --> F --> G
        P --> T
    end

    subgraph Mac["macOS Host App (PenPad.app — Swift 5)"]
        H["HTTP Server (:8765)\nLive Web/ + /health + /telemetry"]
        W["WebSocket Server (:8766)\nLow-latency pipe protocol"]
        I["InputInjector\nCGEvent + Relative/Absolute"]
        M["Demand App Nap\n+ NWPathMonitor"]
        R["Region Selector &\nClick-through Border"]
        W --> I --> M
    end

    iPad -- "GET /, /manifest.json" --> H
    iPad <-- "Batched WS commands & config JSON" --> W
```

---

## Quick Start

### 1. Build & install on macOS (13+)

```bash
git clone https://github.com/sara-sarsh/penpad.git
cd penpad
chmod +x install.sh
./install.sh
```

*(Installs `PenPad.app` cleanly to `/Applications/PenPad.app`, verifies code signature, and launches it. Or run `./build.sh` to build locally without installing. Requires Xcode Command Line Tools / `swiftc`; zero external dependencies.)*

### 2. Grant Accessibility permission (once)

Go to **System Settings → Privacy & Security → Accessibility** and enable **PenPad**.
> **Note:** After rebuilding `PenPad.app`, macOS ad-hoc signing changes the app hash. Remove the old `PenPad` entry with **`-`**, re-add `PenPad.app` with **`+`**, enable the toggle, and click **Restart PenPad**.
> Future edits to `Web/index.html` load live on Safari refresh without rebuilding or resetting Accessibility!

### 3. Connect your iPad

1. Put Mac and iPad on the **same Wi-Fi or personal hotspot** (or plug in a **USB-C cable** — auto-detected!).
2. Click **Send Link via AirDrop to iPad** in PenPad (or scan the **QR code**). Select the **`🌐 Bonjour (.local)`** option if your Wi-Fi IP changes often.
3. In Safari, tap **Share → Add to Home Screen** for a permanent fullscreen tablet experience.

> *Note on AirDrop:* Apple limits AirDrop to one-shot file/URL transfers (Safari PWAs cannot stream 120 Hz input directly over AWDL without a shared Wi-Fi/hotspot or USB-C cable). **Need true router-free, cable-free AWDL just like AirDrop?** Use the native companion app in **[`ios/`](ios/README.md)** (`PenPadiOS-unsigned.ipa` built automatically by GitHub Actions for **SideStore / AltStore** or free 7-day Xcode signing).

---

## Key Features & Controls

### Smart Mouse / Tablet Mode & Live Mac Cursor (Default in `v1.3.0`)
- **Live Mac cursor on iPad:** A glowing cyan ring continuously tracks your real Mac cursor even after lifting the stylus or moving your Mac trackpad (amber dashed ring if outside the active region).
- **Cursor mode (`🖱️ Cursor` — Mouse / Relative):** Lift your hand and start again anywhere on the iPad — the cursor smoothly continues from its previous Mac position without jumping or selecting text. **Double-tap & drag** (or hold **Drag**) to select.
- **Write / Note-Taking mode (`✏️ Write` — Tablet / Absolute):** 1:1 graphics-tablet feel for writing notes directly on Mac. The compact quick bar above the canvas gives 1-tap access to **`Smart / Mouse / Tablet`**, **`100% / 75% / 60% (1:1) / 50%`** scale, **`Ruled / Dots / Paper / Black`** themes, Ghost Ink (`Stay / Fade / Off`), **`↑ / ↓`** scroll, and **`↓ Next Page`** (scrolls Mac down & clears local ghost ink).
- **Thumb button:** Holds **Drag** in Cursor mode and **Hover** in Write mode.

### Persian & English Scribble Mode (`📝 Scribble`)
- Tap **`📝 Scribble`** in the iPad sidebar to switch into offline handwriting-to-text mode.
- Choose **`فارسی` (FA)**, **`EN`**, or **`Mixed`**, plus **`Auto 0.75s`** or **`Manual`** commit.
- Hold the left-thumb **`🖱️ Cursor`** button to move onto and tap any editable Mac text field without leaving Scribble mode (a green badge shows when a text field is ready).
- Write naturally — PenPad runs on-device Apple Vision OCR on your Mac with Persian normalization and types Unicode text directly into the focused Mac field. Use the editable preview bar to fix a character, resend, or delete the last typed word in 1 tap.
- *(Optional power-user hook: set `PENPAD_VLM_MODEL` to a local Ollama vision model for even stronger cursive Persian handwriting recognition.)*

### Speed & Position Calibration (`⚙️ Setup`)
- **Absolute (Tablet):** Direct aspect-locked mapping with **`100% / 75% / 60% (1:1) / 50%`** active Mac area presets and **`±20 px`** fine X/Y offset.
- **Relative (Speed):** Smooth trackpad-style motion with **`0.4×–2.5×`** speed slider and **Linear / Smart** acceleration.
- **One-Euro Smoothing:** Pixel-space low-lag presets (**Off / Crisp / Strong**) tuned from real 120 Hz telemetry.
- **Local Ghost Ink:** **Stay / Fade 5s / Off** rendered incrementally in O(1) time.
- **Active Region Selector (Mac):** Drag any rectangle over Excalidraw, Freeform, PDFs, or drawing apps with an optional click-through guide border.

### Battery Optimization
- **macOS:** Demand-driven App Nap (high-perf latency assertion acquired only during active input and released after 10 s idle), event-driven `NWPathMonitor`, Accessibility timer stopped once trusted or hidden, and CG cursor IPC reads skipped at 120 Hz unless `/telemetry` is queried.
- **iPad:** O(1) incremental canvas segment drawing (no full-history redraw during strokes), optional **Battery Saver (60 Hz + 1× DPR)** cutting GPU fill rate by 4×, automatic idle Wake Lock release (`180s` / `90s` eco), and throttled `4 Hz` status DOM updates.

---

## Wire Protocol & Diagnostic Endpoints

| Endpoint | Purpose |
| --- | --- |
| `GET http://<mac-ip>:8765/` | Serves live `Web/index.html` (sibling `Web/` preferred over bundled copy) |
| `GET http://<mac-ip>:8765/health` | `{"status":"ok","wsPort":8766,"clients":1,"events":42,"trusted":true}` |
| `GET http://<mac-ip>:8765/telemetry?limit=80` | Live Mac/iPad calibration stats (`sampleRateHz`, `dtMs`, `macErrorPx`, `filterLagPx`, `speedRatioMacPerIpadPx`) & recent samples. Add `&clear=1` to reset buffer. |
| `WS ws://<mac-ip>:8766` | Pipe-delimited commands: `d\|nx\|ny\|p[...]` · `m\|...` · `u\|...` · `h\|...` · `rd` · `rm\|dx\|dy` · `ru` · `rh\|dx\|dy` · `s\|dx\|dy` · `rc` · `cmd\|undo\|redo` · `mod\|shift\|0\|1` · `meta\|w\|h\|dpr\|type` · `ping` |

---

## Tests

```bash
swiftc -swift-version 5 Sources/PenPadMac/Localization.swift Sources/PenPadMac/InputInjector.swift Tests/CoordinateTests.swift -o /tmp/penpad_tests -framework CoreGraphics -framework ApplicationServices && /tmp/penpad_tests
```

---

## For AI Agents, Roadmap & Contributors

- [`SPEC.md`](SPEC.md) — system specification & **v2.0 Roadmap** (bilingual Persian & English handwriting-to-text / Scribble directly into focused Mac text fields).
- [`llms.txt`](llms.txt) — concise machine-readable project index for LLMs and discovery agents.
- [`AGENTS.md`](AGENTS.md) — build rules, architecture invariants (preserving Accessibility trust), wire protocol, and Git workflow conventions for coding agents.
- [`CONTRIBUTING.md`](CONTRIBUTING.md) · [`CHANGELOG.md`](CHANGELOG.md)
- **CI/CD:** [`.github/workflows/ci.yml`](.github/workflows/ci.yml) (build, tests, downloadable artifact) · [`.github/workflows/release.yml`](.github/workflows/release.yml) (automated GitHub Release packaging & SHA256 checksums on `v*` tags)

---

## Support & Donate

If PenPad saved you a paid subscription or made teaching/drawing on Mac nicer, you can support ongoing development:

- **GitHub Sponsors:** [github.com/sponsors/sara-sarsh](https://github.com/sponsors/sara-sarsh)
- **More options (Coffee / Crypto / Local Iran support):** see **[DONATE.md](DONATE.md)**

---

## License

Released under the [MIT License](LICENSE) © 2026 [sara-sarsh](https://github.com/sara-sarsh).
