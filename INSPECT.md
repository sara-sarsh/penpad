# PenPad Bug Inspection List (`INSPECT.md`)

**Captured on:** `v1.2.0` (live `/Applications/PenPad.app` + iPad Pro M1)  
**Repository:** `https://github.com/sara-sarsh/penpad`  
**Status:** All 10 bugs (`BUG-01`..`BUG-10`) FIXED in `v1.2.1` ✅

<div dir="rtl" style="text-align: right;">

## خلاصه سریع فارسی (چک‌لیست باگ‌های پیداشده)

بر اساس دیتای زنده `/telemetry` و بررسی کد `v1.2.0`، این **۹ باگ واقعی** پیدا و اولویت‌بندی شدند تا در اسپرینت بعدی یکی‌یکی برطرف شوند:

- [x] **BUG-01 (بحرانی — P0 — ✅ `v1.2.1`):** دکمه `🖱️ اشاره‌گر` در حالت تایپ دست‌خط (`Scribble`) به جای Hover، کلیک/درگ می‌فرستد و تپ تکی هم کار نمی‌کند.
- [x] **BUG-02 (بحرانی — P0 — ✅ `v1.2.1`):** با انتخاب یک کادر باریک روی مک (مثل فیلد متن `700×121`)، بوم آیپد به یک نوار خیلی باریک **`1100×191`** جمع می‌شود و مکان‌نما هم داخل همان کادر قفل می‌ماند.
- [x] **BUG-03 (مهم — P1 — ✅ `v1.2.1`):** تشخیص اولیه Vision حدود **۴۴ ثانیه** صف سریال را قفل می‌کند، مکث ارسال خودکار (`750ms`) بدون تایمر بصری است و `usleep()` در تایپ/حذف صف شبکه را مسدود می‌کند.
- [x] **BUG-04 (مهم — P1 — ✅ `v1.2.1`):** لگ لحظه‌ای مکان‌نما (`p95 = 24.6ms`، `max = 338ms`) و تأخیر کلیک (`240ms`) به خاطر ارسال همه نقاط coalesced در Hover، خواب App Nap و نشت hover سخت‌افزاری قلم در حالت Scribble.
- [x] **BUG-05 (مهم — P1 — ✅ `v1.2.1`):** دقت فارسی محدود به `ar-SA` در Apple Vision (حروف `پ چ ژ گ` خارج از لیست کلمات)، نبود فاصله خودکار بین کلمات پشت‌سرهم، و نبود تنظیم UI برای مدل محلی Ollama VLM.
- [x] **BUG-06 (متوسط — P2 — ✅ `v1.2.1`):** نوار شناور `#scribbleUI` روی بالای بوم نوشتن می‌افتد و پیام‌های `#modeHud` را می‌پوشاند.
- [x] **BUG-07 (متوسط — P2 — ✅ `v1.2.1`):** نشانگر فوکوس (`✓ فیلد متنی آماده`) بعد از کلیک روی فیلد مک آپدیت نمی‌شود چون `focus_check` مجدداً صدا زده نمی‌شود.
- [x] **BUG-08 (متوسط — P2 — ✅ `v1.2.1`):** دکمه `🧹 پاک` نوار کناری فقط `strokes` را پاک می‌کند و `scribbleStrokes` یا تایمر ارسال خودکار را لغو نمی‌کند.
- [x] **BUG-09 (پایین — P3 — ✅ `v1.2.1`):** بعد از نصب در `/Applications/PenPad.app`، تغییرات `Web/index.html` داخل ریپو بدون اجرای مجدد `install.sh` دیده نمی‌شوند.
- [x] **BUG-10 (بحرانی — P0 — ✅ `v1.2.1`):** پشتیبانی خودکار کابل USB-C آیپد (`en8` با IP `169.254.x.x`) در `NetworkUtils.swift` فیلتر می‌شد و QR کد فقط Wi-Fi را نشان می‌داد.

</div>

---

## Live Telemetry Snapshot (Evidence)

Captured from `GET http://127.0.0.1:8765/health` and `GET http://127.0.0.1:8765/telemetry?limit=500` during user testing:

```json
{
  "health": { "status": "ok", "wsPort": 8766, "clients": 1, "events": 310, "trusted": true },
  "region": { "x": 515.5, "y": 885, "w": 700.4, "h": 121.6 },
  "ipad": { "padW": 1100, "padH": 191, "dpr": 2, "pointerType": "pen" },
  "stats": {
    "sampleRateHz": 120,
    "dtMs": { "p50": 8.33, "p95": 24.56, "max": 249.92 },
    "macErrorPx": { "mean": 0.03, "p95": 0, "max": 2.12 },
    "filterLagPx": { "mean": 0.28, "max": 0.73 },
    "speedRatioMacPerIpadPx": { "x": 0.637, "y": 0.636 },
    "ops": { "h": 261, "d": 2, "u": 2 }
  },
  "anomalies": {
    "observedMacDtMaxMs": 338.08,
    "bigHoverJump": "334.7 px jump across 272.5 ms gap (sample 129)",
    "coldVisionWarmupMs": 44207.3
  }
}
```

---

## Detailed Bug Registry

### P0 — Critical

#### [ ] `BUG-01` — `Cursor` hold button in Scribble mode sends Drag (`leftMouseDown`) instead of Hover and blocks tapping
- **Symptoms:** In Scribble mode, holding the left-thumb `🖱️ Cursor` (`#btnHover`) button accidentally presses mouse-down / selects text instead of hovering, and lifting/tapping does not reliably click a Mac text field.
- **Root Cause:**
  - `Web/index.html` `effectiveHover()` (`L1657-L1662`) only checks `persistentMode` and `auxHeld` — it ignores `scribbleMode`. If the user was in `write` mode (or enters via `pointer` mode where `auxHeld` flips `effectiveHover()` to `false`!), holding `Cursor` in Scribble mode turns into `leftMouseDown` drag!
  - `finishPointer()` (`L2170-L2181`) gates single-tap clicking on `persistentMode === 'pointer' && !auxHeld`, which is always `false` while holding `Cursor` in Scribble mode.
- **Proposed Fix:**
  - Explicitly check `if (scribbleMode) return true;` inside `effectiveHover()` (so `Cursor` hold is **always** pure hover/move).
  - Allow a quick tap with the stylus while holding `Cursor` in Scribble mode to send a single left-click and immediately trigger `focus_check` after `60 ms`.

#### [ ] `BUG-02` — Narrow Mac region collapses iPad `padFrame` to an unusable strip (`1100×191`)
- **Symptoms:** After selecting a single-line Mac text box (`700.4 × 121.6 px`), the iPad canvas shrinks vertically to `191 px` tall — making Persian handwriting nearly impossible and locking Cursor mode inside that tiny horizontal band.
- **Root Cause:** `resizePad()` (`Web/index.html`) strictly aspect-locks `padFrame` to `macRegionW / macRegionH` in all modes, including Scribble mode.
- **Proposed Fix:**
  - Decouple **Scribble pad size** from Mac region aspect ratio: when `scribbleMode === true`, expand `#padFrame` to use the full available stage height/width (comfortable ruled handwriting pad!).
  - When holding `🖱️ Cursor` in Scribble mode, optionally map against the **full Mac display** (or let user click a `"Use Full Screen"` toggle inside the Scribble bar) so they can reach any text field on screen.

---

### P1 — High

#### [ ] `BUG-03` — Slow first recognition (`~44s` cold Vision stall), sluggish `750ms` auto-commit, and blocking `usleep()`
- **Symptoms:** First handwriting commit feels frozen; subsequent words wait a full `750 ms` with no visual countdown; typing long strings or `deleteChars` briefly stalls the high-priority `netQueue`.
- **Root Cause:**
  - `HandwritingRecognizer.warmUp()` runs on the same serial queue as `recognize()`, so if the user writes before the `~44s` first-ever ANE model compilation finishes, recognition queues behind `warmUp()`.
  - Auto-commit uses a blind `750 ms` timer (`Web/index.html:L2135`) with no progress indicator.
  - `InputInjector.handleTypeText()` and `handleDeleteChars()` call `usleep(2000)` / `usleep(1200)` directly on `netQueue` (`Server.swift`), blocking concurrent pointer packets.
- **Proposed Fix:**
  - Track `isWarmingUp` state in `HandwritingRecognizer` and send `{"type":"scribble_status","state":"warming"|"ready"}` so the iPad shows a subtle indicator instead of hanging silently.
  - Run `handleTypeText()` / `handleDeleteChars()` on a dedicated serial keyboard queue (`com.sara.penpad.kbd`) so `netQueue` never sleeps.
  - Lower default auto-commit debounce to `550–600 ms` (configurable) and render a thin animated countdown bar along the bottom of `#scribbleBar`.

#### [ ] `BUG-04` — Cursor lag spikes (`p95=24.6ms`, `max=338ms`), delayed clicks (`240ms`), and hardware hover leak
- **Symptoms:** Cursor occasionally feels sluggish or jumps (`334.7 px` across `272.5 ms`), single taps feel noticeably delayed, and in Scribble mode on Apple Pencil hardware hover can move the Mac cursor unexpectedly.
- **Root Cause:**
  - `pointermove` (`Web/index.html:L2046-L2104`) sends **every coalesced sample** during hover (`h|...`) over Wi-Fi instead of only the latest point per frame (coalescing matters for drawing curves, NOT hover cursor position!).
  - Single-tap click waits `240 ms` (`L2155` / `L2180`) for a potential double-tap even when the user just wants instant clicking.
  - Hardware hover listener (`L1968`) still fires `h|...` while `scribbleMode === true`, moving the Mac cursor away from the focused field while the pen hovers over the iPad pad!
  - Demand-driven App Nap wakes up on `onInputActivity` (throttled to `1.0 s`) asynchronously on `main`, so the first burst after idle can experience a brief OS scheduling delay.
- **Proposed Fix:**
  - In `pointermove`, when `activePointerIsHover === true`, send only the **latest** point (skip intermediate coalesced points).
  - Guard `L1968` hardware hover with `&& !scribbleMode`.
  - Make double-tap wait optional / tighten to `180 ms` when in single-tap workflows (or fire click immediately in Write/Scribble-Cursor modes).
  - Trigger `activateHighPerfWindow()` immediately on `ws` connect/resume or shorten idle release timeout to `20–30 s` for smoother continuous sessions.

#### [ ] `BUG-05` — Persian handwriting accuracy (`پ چ ژ گ`), missing auto-space, and VLM UX
- **Symptoms:** Apple Vision (`ar-SA`) cannot emit native Persian letters `پ چ ژ گ` unless matched by our small `wordCorrections` dictionary; consecutive committed phrases concatenate without spaces (`سلامخوبی`); wide short strokes get thin ink when scaled down.
- **Root Cause:**
  - Apple Vision does not ship a dedicated `fa-IR` model (verified: only `ar-SA` / `ars-SA`).
  - `Server.swift` commits exact `result.text` with no trailing space toggle.
  - `HandwritingRecognizer.swift` computes `strokeWidth` from `contentH * 0.045`, which becomes too thin for wide single-line cursive words.
  - Optional `PENPAD_VLM_MODEL` Ollama hook has no status badge or selector in the macOS window.
- **Proposed Fix:**
  - Add an **Auto-Space** toggle (`␣ خودکار`) in `#scribbleBar` (inserts trailing space between consecutive words when enabled).
  - Tune `strokeWidth` from median bounding-box height / aspect ratio and test `2×` upscale + slight contrast dilation for thin capacitive strokes.
  - Expand `PersianTextNormalizer` with a safe Persian lexicon/bigram check (or pluggable offline CoreML/MLX Persian HTR model as tracked in `SPEC.md`).
  - Surface Ollama VLM availability / model selector in the macOS Control Window once a local vision model is installed.

---

### P2 — Medium

#### [ ] `BUG-06` — Floating `#scribbleUI` overlaps top of `#padFrame` and hides `#modeHud`
- **Symptoms:** When Scribble mode is open, the 2-row `#scribbleUI` floats directly over the upper part of the drawing area and completely obscures `#modeHud` toast pills (`top: 10px`).
- **Root Cause:** `#scribbleUI` uses `position: absolute; top: 10px` on top of `#stage` instead of participating in a flex-column layout.
- **Proposed Fix:** Convert `#stage` to `display: flex; flex-direction: column` so `#scribbleUI` reserves its own top strip cleanly above `#padFrame`, and move `#modeHud` beneath `#scribbleUI` (or right above `#debugStatus`).

#### [ ] `BUG-07` — Stale `scribbleFocusBadge` status
- **Symptoms:** `✓ فیلد متنی آماده` / `روی فیلد مک تپ کنید` only reflects the focus state from the moment `scribble_warmup` ran; clicking into or out of a Mac text field never updates the badge.
- **Root Cause:** `focus_check` is never sent after a click or when switching apps.
- **Proposed Fix:** Send `focus_check` after clicks in Scribble-Cursor mode, and add an event-driven `AXObserver` (`kAXFocusedUIElementChangedNotification`) on macOS (zero polling) to push `{"type":"focus",...}` live whenever focus changes.

#### [ ] `BUG-08` — Sidebar `🧹 Clear` button does not clear Scribble strokes or cancel timer
- **Symptoms:** Tapping `🧹 Clear` on the right/left sidebar while in Scribble mode wipes `inkCanvas` visually, **but 750 ms later the erased strokes still get sent and typed into the Mac!**
- **Root Cause:** `btnClear` click handler (`Web/index.html` ~`L2360`) calls `clearInk()` instead of `if (scribbleMode) clearScribblePad(); else clearInk();`.
- **Proposed Fix:** Update `btnClear` and `btnClearFromSettings` to call `clearScribblePad()` when `scribbleMode === true`.

---

### P3 — Low

#### [ ] `BUG-09` — Live `Web/` hot-reload doesn't apply to `/Applications/PenPad.app`
- **Symptoms:** When running the installed `/Applications/PenPad.app`, editing `Web/index.html` in the git repo does not take effect until `./install.sh` is re-run (which also resets macOS Accessibility TCC hash).
- **Root Cause:** `Server.swift` `resolveWebRoot()` checks sibling `/Applications/Web/` (doesn't exist), then falls back to sealed `/Applications/PenPad.app/Contents/Resources/Web/`.
- **Proposed Fix:** Support an optional `PENPAD_WEB_DIR` environment variable or `UserDefaults` path (dev mode toggle) in `resolveWebRoot()` so local web tuning works without rebuilding `/Applications/PenPad.app`.

---

## Recommended Fix Order (Next 3 PRs)

1. **`fix/scribble-cursor-and-layout`** (Web-only first — huge UX win!):
   - `BUG-01` (Cursor hold in Scribble always hovers + taps click cleanly)
   - `BUG-02` (Full-size Scribble pad decoupled from narrow Mac regions)
   - `BUG-06` (Flex-column layout so `#scribbleUI` never overlaps pad or `#modeHud`)
   - `BUG-08` (Sidebar `🧹 Clear` cancels `scribbleTimer` and clears `scribbleStrokes`)
2. **`perf/scribble-latency-and-hover`**:
   - `BUG-04` (Latest-only coalesced hover, block pen hw-hover in Scribble, faster tap/App Nap)
   - `BUG-03` (Dedicated keyboard queue without blocking `netQueue`, warmup status indicator, countdown bar)
   - `BUG-07` (Live `AXObserver` focus push + post-click `focus_check`)
3. **`feat/persian-htr-and-autospace`**:
   - `BUG-05` (Auto-space toggle, adaptive stroke thickness, stronger Persian HTR / Ollama VLM selector)
   - `BUG-09` (`PENPAD_WEB_DIR` dev override)
