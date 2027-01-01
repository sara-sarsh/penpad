# Changelog

All notable changes to **PenPad** are documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/).

## [1.4.0] - 2027-01-01

### Added
- **Native iPadOS Companion App (`ios/PenPadiOS`) with True AWDL Peer-to-Peer Wi-Fi:** Zero-dependency SwiftUI + UIKit app using `NWBrowser` & `NWConnection` with `includePeerToPeer = true` over `_penpad._tcp`. Connects Mac and iPad directly like AirDrop — **no router, no shared Wi-Fi, no hotspot, and no cable required** — while supporting 120 Hz ProMotion coalesced touches, auto Apple Pencil vs capacitive palm rejection, live Mac cursor ring, Smart Mouse/Tablet mode, Note-Taking Quick Bar, and Persian/English Scribble.
- **Automated Unsigned IPA CI/CD (`.github/workflows/ios-ci.yml`):** Builds and publishes `PenPadiOS-unsigned.ipa` (+ SHA256) on `macos-latest` for easy wireless **SideStore / AltStore / Sideloadly** sideloading without requiring Xcode on the user's Mac (also includes `ios/PenPadiOS.xcodeproj` for local Xcode builds).
- **iOS Core Tests (`Tests/IOSCoreTests.swift`):** macOS-executable unit tests for `OneEuroFilter`, `ServerMessage`, Smart mapping math, and Scribble payload encoding.
- **macOS `NSBonjourServices` & Unique Service Names:** Added `_penpad._tcp` and `_http._tcp` to `Info.plist` and hostname-scoped Bonjour names (`PenPad (<host>)`) for clean Local Network discovery.
- **Bilingual iPad Setup Guide (`ios/README.md`):** Step-by-step EN/FA guide covering SideStore/AltStore auto-refresh, free 7-day Xcode signing, and AWDL direct mode.

## [1.3.0] - 2027-01-01

### Added
- **Live 2-Way Mac Cursor Overlay:** `PenPadServer` now broadcasts real Mac cursor coordinates (`{"type":"cursor","nx","ny","x","y","inRegion"}`) at up to `25 Hz` **only while a client is connected and the cursor moved ≥ `0.5 px`** (timer cancelled completely when disconnected for 0% idle battery). The iPad canvas keeps rendering a glowing cyan ring (amber dashed when outside region) even after lifting the stylus or moving the Mac trackpad.
- **Smart Mouse/Tablet Mapping (`mappingMode: 'auto'`, new default):** **Cursor** mode automatically uses **Relative (Mouse-like)** motion so lifting the pen and touching anywhere continues smoothly from the previous Mac position; **Write** mode switches to **Absolute (Wacom-style 1:1)** mapping for comfortable note-taking. Existing `v1.2` users are migrated once automatically without losing preferences.
- **1-Click AirDrop URL Share & Bonjour `.local`:** Added **Send Link via AirDrop to iPad** (`NSSharingService(.sendViaAirDrop)`) in the Mac control window and menu bar, a stable `http://<host>.local:8765` option in the address selector, and `includePeerToPeer = true` + Bonjour advertising (`_http._tcp`, `_penpad._tcp`) on both listeners.
- **Note-Taking Quick Bar (`#notesBar`):** Non-overlapping flex header above the pad with 1-tap `Smart / Mouse / Tablet` switching, `100% / 75% / 60% (1:1) / 50%` scale, paper theme (`Ruled / Dots / Paper / Black`), Ghost Ink (`Stay / Fade / Off`), `↑ / ↓` Scroll, **`↓ Next Page`** (scrolls Mac down & clears local ghost ink), and `◎ Center Cursor` (`cmd|center_cursor`) with live `Mac(x,y)` readout.

### Fixed
- **Relative Mode Delta Loss (`InputInjector.swift`):** Kept internal `_lastPoint` during active 120 Hz relative streaming (`< 120 ms`) instead of reading lagging `CGEvent(source: nil)?.location`, while re-syncing cleanly from macOS when idle so physical mouse moves are respected.
- **Sub-Pixel Relative Delta Carry (`Web/index.html`):** Accumulated fractional `relRemX`/`relRemY` so tiny stylus movements are never dropped.
- **Variable Shadowing Crash in `pointerdown` (`Web/index.html`):** Renamed local timestamp `const t` → `const ts` so `t('dragSelectHud')` no longer threw during double-tap-and-drag in Cursor mode.
- **Scribble Aux Hold HUD:** `updateAuxButtonVisual()` now shows the Cursor HUD when holding `Cursor` in Scribble mode.
- **CI Runner Revert:** Switched retired `macos-14` runner back to `macos-latest` (with `timeout-minutes: 30` and fast `ubuntu-latest` `Web CI`).

## [1.2.1] - 2026-12-30

### Fixed
- **USB-C iPad Cable Auto-Detection (`BUG-10`):** `NetworkUtils.swift` now detects and prioritizes active non-`en0` `en*` link-local (`169.254.x.x`) USB-C Ethernet interfaces, excludes VPN `utun*` interfaces, auto-switches the QR code when plugged in, and shows a VPN bypass hint.
- **Scribble Cursor Hold (`BUG-01`):** Holding `🖱️ Cursor` in Scribble mode now always hovers cleanly and supports instant single-tap clicking + post-click `focus_check`.
- **Full-Size Scribble Pad (`BUG-02`):** Decoupled Scribble canvas size from narrow Mac regions and added a 1-tap `🖥️ Full` button (`cmd|fullscreen_region`).
- **Warmup, Non-Blocking Typing & Countdown (`BUG-03`):** Moved `handleTypeText`/`handleDeleteChars` onto a dedicated serial keyboard queue (`com.sara.penpad.kbd`), added `scribble_status` (`warming`/`ready`) feedback, tightened auto-commit to `600 ms`, and added a visual countdown bar.
- **Hover Lag & Hardware Hover Leak (`BUG-04`):** Hover now transmits only the latest coalesced point per frame, blocked pen hardware-hover during Scribble mode, shortened tap wait (`240 ms` → `175 ms`), and extended active App Nap window (`10 s` → `25 s`, waking on connect).
- **Auto-Space & Stroke Scaling (`BUG-05`):** Added `Auto ␣` toggle in `#scribbleBar` and improved aspect-aware stroke thickness for wide/short cursive lines.
- **Scribble Layout Overlap (`BUG-06`):** Converted `#stage` to a flex column with `#padWrap` so `#scribbleUI` never covers `#padFrame` or `#modeHud`.
- **Live Focus Updates (`BUG-07`):** Added `NSWorkspace.didActivateApplicationNotification` focus broadcasts + clickable focus badge.
- **Sidebar Clear Bug (`BUG-08`):** `🧹 Clear` now calls `clearScribblePad()` and cancels the pending timer when in Scribble mode.
- **Dev Web Hot-Reload (`BUG-09`):** Added optional `PENPAD_WEB_DIR` override in `Server.swift`.
- **CI/CD Runner Resilience:** Added fast `ubuntu-latest` `Web CI` workflow, switched macOS CI & Release CD to `macos-14` with `timeout-minutes: 30`, and added `paths-ignore` for docs-only commits.

## [1.2.0] - 2026-12-29

### Added
- **Persian & English Scribble Mode (`📝 تایپ / Scribble`):** Explicit toggle on the iPad sidebar with floating script selector (`فارسی / EN / ترکیبی`), auto-commit (`750 ms`) or manual send, quick `Space / Backspace / Enter / Clear` buttons, adaptive left-thumb `Cursor` hold button, editable live preview strip, and 1-tap undo of last typed text.
- **Offline Vision Handwriting Engine (`HandwritingRecognizer.swift`):** Uses on-device Apple Vision (`ar-SA` / `en-US`) on Apple Silicon with Persian dot-preserving stroke rasterization, Arabic→Persian normalization (`ي/ى/ك/ة` → `ی/ک/ه`, Persian digits, common `پ چ ژ گ` & ZWNJ fixes), and an optional local Ollama VLM hook (`PENPAD_VLM_MODEL`).
- **Mac Unicode Injection & Focus Detection:** Chunked UTF-16 `CGEventKeyboardSetUnicodeString` typing + event-less Accessibility editable-field check (`focus_check`).
- Unit tests for Persian normalization, dot-preserving stroke rasterization, and scribble wire commands.

## [1.1.2] - 2026-12-29

### Added
- **3D App Icon (`Assets/AppIcon.icns`, `Assets/AppIcon.png`):** Custom macOS squircle 3D icon with frosted dark-glass drawing pad, brushed-silver stylus, and glowing cyan-to-indigo stroke.
- **iPad PWA Icons (`Web/apple-touch-icon.png`, `Web/icon-512.png`):** Full-bleed Home Screen and manifest icons served directly by `PenPadServer`.
- Embedded the 3D icon at the top of `README.md` and `README.fa.md`.

## [1.1.1] - 2026-12-29

### Added
- **Automated Release CD (`.github/workflows/release.yml`):** Builds, tests, packages `PenPad-<tag>-macOS.zip` + `SHA256SUMS.txt`, and publishes assets to GitHub Releases on `v*` tags (and manual dispatch).
- **CI Build Artifacts (`.github/workflows/ci.yml`):** Added concurrency cancellation, `codesign --verify`, and downloadable `PenPad-macOS.zip` artifacts.
- **macOS Installer (`install.sh`):** One-command build, signature verification, clean `ditto` install to `/Applications/PenPad.app`, and launch.
- **Technical Specification (`SPEC.md`):** Documented current baseline plus detailed **v2.0 Bilingual Persian & English Handwriting-to-Text (Scribble directly into Mac text fields)** roadmap.

## [1.1.0] - 2026-12-29

### Added
- **Non-selecting Cursor Mode (default):** Moving the stylus moves the Mac cursor without accidentally selecting text.
- **Double-Tap & Drag:** Double-tap and drag in Cursor mode to select text or draw; quick double-tap performs a normal double-click; left-thumb **Drag** button engages drag/selection immediately.
- **Bilingual UI & Docs (EN/FA):** Live English/Persian switcher (`EN` / `فارسی`) on both the macOS app and iPad PWA, plus full `README.md` and `README.fa.md`.
- **Battery Saver Mode (60 Hz):** Caps canvas DPR to `1×` and throttles wireless move updates to ~60 Hz.
- **AI-Agent Discoverability:** Added `llms.txt` and `AGENTS.md`.
- **CI & Funding:** Added GitHub Actions macOS build/test workflow (`.github/workflows/ci.yml`), `.github/FUNDING.yml`, `DONATE.md`, and `CONTRIBUTING.md`.

### Changed
- **Demand-Driven App Nap (macOS):** Latency assertion is acquired only during active input and released after 10 s idle.
- **Event-Driven Networking (macOS):** Replaced timer-based IP polling with `NWPathMonitor`.
- **Conditional Accessibility Polling:** Timer stops immediately once Accessibility is granted or the control window is closed.
- **O(1) Incremental Ink Rendering (iPad):** Draws only the latest quadratic segment during active strokes instead of redrawing the entire stroke history at 120 Hz.
- **Idle Wake Lock Release & 4 Hz Status Throttle:** Releases screen wake lock after idle timeout and caps DOM status updates to max 4 Hz.

### Fixed
- Eliminated excessive `CGEvent` cursor location IPC reads at 120 Hz (enabled on demand via `/telemetry` and on discrete pen down/up events).

## [1.0.0] - 2026-12-29

### Added
- Initial native macOS host app (`PenPad.app`, zero-dependency Swift 5) with QR pairing, Accessibility status, region selector overlay, and click-through border.
- Fullscreen iPadOS Safari/PWA client with auto palm-rejection (`pen` vs capacitive `touch`), One-Euro pixel-space smoothing, liftoff-hook removal, Absolute/Relative mapping calibration (`60% 1:1` preset), fine X/Y offset, batched coalesced WebSocket transport, and `/telemetry` diagnostic endpoint.
- Unit tests (`Tests/CoordinateTests.swift`) for Cocoa↔CG coordinate conversion, clamping, wire protocol, and telemetry serialization.
