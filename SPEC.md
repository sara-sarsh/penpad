# PenPad Technical Specification (`SPEC.md`)

**Status:** Active (`v1.3.0` — Live Mac cursor sync, Smart Mouse/Tablet mode, AirDrop URL share + Bonjour P2P readiness, Note-Taking Quick Bar, & Apple Vision Persian/English Scribble)  
**Repository:** `https://github.com/sara-sarsh/penpad`  
**License:** MIT

---

## 1. Current System Baseline (`v1.1.x`)

### 1.1 Architecture
- **macOS Host (`PenPad.app`, Swift 5, zero external dependencies):**
  - `AppDelegate.swift`: Menu bar status item, bilingual EN/FA control window, QR pairing, region picker trigger, demand-driven App Nap, `NWPathMonitor`, conditional Accessibility timer.
  - `Server.swift`: `Network.framework` HTTP (`:8765`, live sibling `Web/` priority, `/health`, `/telemetry`) + WebSocket (`:8766`, newline-batched low-latency pipe protocol), `includePeerToPeer = true`, Bonjour advertising (`_http._tcp`, `_penpad._tcp`), and `25 Hz` change-filtered cursor broadcast loop (cancelled when idle/disconnected).
  - `InputInjector.swift`: `CoreGraphics` (`CGEvent`) injector for absolute/relative pointer motion (cached 120 Hz relative base with `120 ms` idle re-sync), clicks, `cmd|center_cursor`, scrolling, shortcuts, modifiers, rolling telemetry buffer, and battery-aware cursor sampling.
  - `RegionOverlay.swift`: Multi-monitor region selector overlay and click-through guide border window.
  - `Localization.swift`: Persistent EN/FA string table with live switching.
  - `NetworkUtils.swift`: Local IPv4 discovery (USB-C `en*` `169.254.x.x` prioritized, VPN `utun*` excluded) + Bonjour `.local` hostname normalization.
- **iPad Client (`Web/index.html`, `Web/manifest.json`):**
  - Self-contained, zero-CDN Safari/PWA client.
  - Default **Smart (`auto`)** mapping: **Relative (Mouse-like)** in Cursor mode (lift & continue from anywhere with persistent live Mac cursor ring) and **Absolute (Wacom 1:1 Tablet)** in Write mode.
  - Compact flex `#notesBar` quick bar for `Smart/Mouse/Tablet`, `60% (1:1)` scale, paper theme, ghost ink, `↑/↓` scroll, `↓ Next Page` (scroll + clear), and `◎ Center`.
  - Pixel-space One-Euro smoothing (`minCutoff=6.5, beta=0.18, dCutoff=5.0`), capacitive liftoff-hook removal, fractional sub-pixel relative delta carry, Absolute (`100% / 75% / 60% 1:1 / 50%` + `±20px` offset), and Relative (`0.4×–2.5×` + linear/smart accel) mapping.
  - Battery optimizations: O(1) incremental ink rendering, optional `60 Hz` Battery Saver (`1×` DPR), idle Wake Lock release, throttled `4 Hz` DOM updates.
- **Wireless / AirDrop Transport Note:**
  - Apple restricts AirDrop to one-shot file/URL transfers and does **not** expose router-free AWDLPeer-to-Peer streaming to plain Safari HTTP PWAs. PenPad ships **1-click AirDrop URL launch** (`NSSharingService(.sendViaAirDrop)`) + stable `.local` Bonjour addressing for effortless wireless pairing over shared Wi-Fi, Personal Hotspot, or Mac Internet Sharing, and enables `includePeerToPeer = true` + `_penpad._tcp` advertising on the macOS host to stay ready for a future native iPad client using direct AWDL.

### 1.2 Operational Invariants
- Compile with `swiftc -swift-version 5` on macOS 13+.
- Never edit files inside a signed `.app` bundle; keep live web iterations in sibling `Web/`.
- Preserve zero-idle CPU/power draw on both Mac and iPad.
- Never fabricate donation URLs or wallet addresses.

### 1.3 CI/CD Pipeline
- **CI (`.github/workflows/ci.yml`):** Builds `PenPad.app`, verifies `codesign`, runs Swift unit tests, validates `Web/manifest.json` & `Web/index.html` JS syntax, and uploads `PenPad-macOS.zip` artifact (7-day retention).
- **CD (`.github/workflows/release.yml`):** Triggered on `v*` tags (or manual dispatch); runs full verification, packages `PenPad-${TAG}-macOS.zip` + `SHA256SUMS.txt`, and publishes them to the GitHub Release.
- **Local Installer (`install.sh`):** Builds, stops old instance, installs cleanly via `ditto` into `/Applications/PenPad.app`, verifies signature, and launches.

---

## 2. Planned Feature Specification (`v2.0`): Bilingual Persian & English Handwriting-to-Text (`Scribble` into Mac Text Fields)

### 2.1 Problem Statement & Goal
Users often want to move their stylus cursor onto **any editable text field on macOS** (browser search bar, Notion, Slack, Notes, IDE input, Terminal, forms) and **handwrite directly in Persian (`fa`) or English (`en`)** on the iPad — converting natural handwriting into clean Unicode text typed straight into the focused Mac field, similar to Apple Scribble on iPadOS, **with first-class Persian support**.

### 2.2 User Experience & Flow
1. **Hover & Focus:** User moves the stylus cursor (Cursor mode) over an editable Mac field and taps once to focus it (or focuses it normally on Mac).
2. **Automatic Editable-Field Detection:**
   - macOS host detects the newly focused UI element is editable and sends `{"type":"focus","editable":true,"app":"<bundle-or-name>"}` to the iPad over WebSocket.
   - A subtle **Scribble-ready badge** (`📝 FA/EN`) appears on the iPad canvas edge (auto-switch option in Settings: `Auto Scribble when focused` / `Manual toggle`).
3. **Write Naturally on iPad:**
   - User writes a Persian word/sentence, English phrase, numbers, or mixed FA/EN text anywhere inside the iPad writing pad.
   - Optional script selector pill: **`Auto` / `فارسی` / `EN`**.
4. **Live Preview & Commit:**
   - After a configurable pause-to-commit debounce (`550–800 ms`, default `650 ms`), strokes are recognized locally.
   - A lightweight floating preview chip on iPad shows the recognized text (with quick one-tap Undo / Edit / Space / Enter actions).
   - Validated Unicode text is injected immediately into the focused Mac text field.
5. **Natural Scribble Gestures:**
   - **Scratch-out** (zigzag across text) → deletes the preceding word (`Option+Backspace` or range delete).
   - **Quick horizontal swipe right/left** → inserts space or switches cursor position.
   - **Quick downward hook** → sends `Return` (Enter).
   - **Backspace swipe** → deletes last character.

### 2.3 Mac Editable-Field Focus Detection (`Accessibility` — Zero Polling)
- Use `AXUIElementCreateApplication(pid)` + `AXObserver` registered on `kAXFocusedUIElementChangedNotification` when the active app changes via `NSWorkspace.didActivateApplicationNotification`.
- Inspect the focused `AXUIElement`:
  - Editable roles: `AXTextField`, `AXTextArea`, `AXSearchField`, `AXComboBox`, or editable `AXWebArea` descendants.
  - Confirm `AXUIElementIsAttributeSettable(el, kAXValueAttribute, &settable)` is `true` OR `kAXSelectedTextAttribute` is settable.
- **Battery invariant:** Pure event-driven observer; zero periodic polling when idle or when Scribble is disabled.

### 2.4 Stroke Capture & Normalization (iPad)
- Represent each stroke as an array of `[x, y, tMs]` points (using normalized pad coords and timestamp relative to stroke start) plus bounding box.
- Group strokes belonging to the same writing line/word based on spatial proximity and idle pause (`debounceMs`).
- Apply lightweight geometric preprocessing before recognition:
  - Resample & deduplicate near-identical points.
  - Preserve **Persian diacritics/dots (نقطه‌ها)** strictly — never apply aggressive smoothing/erosion that merges dots above/below `ب پ ت ث ن ج چ خ ز ژ ش`.
  - Split multi-line captures cleanly into top-to-bottom lines.

### 2.5 Pluggable Offline-First Recognition Engine (FA + EN)
All recognition must work **100% locally / offline** with a clean protocol adapter (`HandwritingRecognizer` Swift protocol):

| Script / Mode | Primary Engine (Local) | Fallback / Optional |
| --- | --- | --- |
| **English (`en`)** | Apple `Vision` (`VNRecognizeTextRequest`, on-device, fast & zero-download) | Local VLM / TrOCR |
| **Persian (`fa`)** | Pluggable local Apple Silicon HTR backend (CoreML / MLX CRNN or TrOCR fine-tuned on Persian handwriting, or local HTTP sidecar at `http://127.0.0.1:<port>/recognize`) | User-configured local LLM/VLM vision endpoint (e.g. Ollama / MLX-VLM) |
| **Mixed (`Auto` FA+EN)** | Script router using bounding-box/stroke-direction heuristic + dual-pass scoring (`fa` RTL cursive ligatures vs `en` LTR strokes) | Manual toggle `FA` / `EN` |

**Mandatory Persian Post-Processing:**
- Normalize Arabic variants to standard Persian: `ي` → `ی` (`U+06CC`), `ك` → `ک` (`U+06A9`), `ة` → `ه`.
- Preserve **ZWNJ (`U+200C`, نیم‌فاصله)** in common prefixes/suffixes (e.g. `می‌شود`, `ها`, `های`).
- Respect user preference for Persian digits (`۰-۹`) vs ASCII digits (`0-9`).

### 2.6 Mac Unicode Text Injection
1. **Primary path:** `CGEvent(keyboardEventSource: eventSource, virtualKey: 0, keyDown: true)` + `CGEventKeyboardSetUnicodeString(...)` (chunked safely in `≤ 20` UTF-16 code units per event so Persian RTL strings and ZWNJ arrive intact).
2. **Fallback A (AX direct insert):** If target element supports settable `kAXSelectedTextAttribute`, insert directly via Accessibility API.
3. **Fallback B (Clipboard-preserving paste):** For Electron/custom web apps that ignore synthetic Unicode key events, save current `NSPasteboard`, copy text, fire `Cmd+V`, and restore the previous pasteboard after `80 ms`.

### 2.7 Wire Protocol v2 Extensions (`ws://<mac-ip>:8766`)
- **iPad → Mac:**
  - `scribble_start` — notifies Mac a handwriting batch began.
  - `scribble_stroke|<json>` — compact vector stroke payload `{id, script, points:[[x,y,t],...]}`.
  - `scribble_commit|<script>` — triggers recognition (`auto | fa | en`) and injection.
  - `scribble_cancel` — discards pending strokes without typing.
  - `text|<utf8>` — direct UTF-8 text injection (used when editing/re-submitting preview text on iPad).
- **Mac → iPad:**
  - `{"type":"focus","editable":true,"app":"Safari","role":"AXTextField"}`
  - `{"type":"scribble_preview","text":"سلام world","lang":"fa","confidence":0.94}`
  - `{"type":"scribble_error","code":"engine_unavailable"}`

### 2.8 Non-Functional Requirements & Acceptance Criteria
- **Latency:** `< 350 ms` end-to-end from commit debounce trigger to text appearing in the Mac field on Apple Silicon (`M1+`).
- **Accuracy Target:** `≥ 92%` word accuracy on clean Latin handwriting; `≥ 90%` character accuracy (and `≥ 85%` word accuracy) on clean connected Persian handwriting after normalization.
- **Privacy & Offline:** Zero cloud API calls required; strokes stay strictly on localhost/LAN.
- **Battery Impact:** Zero additional CPU/GPU wakeups when no editable field is active or Scribble is toggled off.
- **Verification Plan:**
  - Unit tests for Arabic→Persian normalization, ZWNJ preservation, UTF-16 chunking, and `scribble_*` protocol parsing.
  - Automated mock-recognizer integration test verifying `scribble_commit` → `text` pipeline.
  - Manual E2E verification across **Safari**, **Notes**, **Notion**, **VS Code**, and **Terminal**.

---

<div dir="rtl" style="text-align: right;">

## ۳. خلاصه فارسی نقشه راه نسخه ۲.۰ (تشخیص دست‌خط فارسی و انگلیسی)

هدف نسخه **`v2.0`** این است که وقتی نشانگر قلم روی **هر فیلد تایپ‌شونده در مک** (مرورگر، نوشن، یادداشت‌ها، اسلک، ترمینال یا کد ادیتور) قرار می‌گیرد، کاربر بتواند مستقیم با قلم روی آیپد **به فارسی یا انگلیسی بنویسد** و متن تایپ‌شده به‌صورت زنده و آفلاین داخل همان فیلد مک درج شود:

- **تشخیص خودکار فیلد متنی روی مک:** با `AXObserver` (رویدادمحور و بدون مصرف باتری اضافه) تشخیص می‌دهد که فیلد فوکوس‌شده قابل تایپ است و وضعیت را به آیپد اعلام می‌کند.
- **ثبت برداری حرکات قلم روی آیپد:** با حفظ دقیق نقطه‌های حروف فارسی (`ب پ ت ث ن ج چ خ ز ژ ش`)، مکث کوتاه پس از نوشتن (`650 ms`) برای تبدیل به متن، و ژست‌های خط زدن برای پاک کردن کلمه.
- **موتور تشخیص آفلاین و ماژولار:** برای انگلیسی از `Vision` نیتیو اپل و برای فارسی/ترکیبی از یک مدل محلی روی Apple Silicon (CoreML / MLX یا سرویس لوکال) با نرمال‌سازی خودکار (`ي/ك` ← `ی/ک` و حفظ نیم‌فاصله).
- **تایپ امن یونیکد در مک:** ارسال مستقیم با `CGEventKeyboardSetUnicodeString` (و روش جایگزین `AXSelectedText` یا `Cmd+V` با حفظ کلیپ‌بورد برای اپ‌های خاص).

</div>
