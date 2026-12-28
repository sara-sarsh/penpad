# Changelog

All notable changes to **PenPad** are documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/).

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
