# AGENTS.md — PenPad Engineering & Agent Guide

This document defines the architecture, invariants, build/test commands, and Git workflow rules for AI coding agents working on **PenPad**.

## Project Overview

- **macOS Host (`Sources/PenPadMac/`):** Native Swift 5 app (`PenPad.app`) compiled directly with `swiftc` (zero SPM/CocoaPods dependencies). Runs HTTP on `:8765` and WebSocket on `:8766` via `Network.framework`, injects mouse/keyboard events via `CoreGraphics` (`CGEvent`), and provides live QR pairing + region selection.
- **iPad Client (`Web/index.html`, `Web/manifest.json`):** Single-file, zero-CDN Safari PWA designed for Apple Pencil and capacitive styluses (`touch` or `pen`).
- **Tests (`Tests/CoordinateTests.swift`):** Standalone `@main` Swift test suite covering coordinate transforms, clamping, wire-protocol parsing, telemetry JSON serialization, battery-aware telemetry gating, and EN/FA localization.

## Critical Invariants (Read Before Editing)

1. **Always compile Swift with `-swift-version 5`** to avoid Swift 6 strict-concurrency failures with AppKit/`Network.framework`.
2. **Preserve macOS Accessibility trust when editing web UI:**
   - `Server.swift` (`resolveWebRoot()`) **prefers the sibling `Web/` directory next to `PenPad.app`** over `PenPad.app/Contents/Resources/Web/`.
   - Never modify files inside `PenPad.app/` directly (it is sealed by `codesign`).
   - For `Web/index.html` changes, just edit `Web/index.html` and ask the user to refresh Safari — **do not rebuild `PenPad.app`**, because ad-hoc re-signing invalidates the user's Accessibility TCC grant.
3. **Never move the user's mouse during automated tests:** Only send `meta|...` or `ping` over WebSocket when verifying live servers.
4. **Never fabricate donation links or wallet addresses.** Use only verified handles (`github: [sara-sarsh]`) and clear placeholders in `DONATE.md` / `.github/FUNDING.yml`.
5. **Keep `Web/index.html` 100% offline/zero-CDN** so it loads instantaneously over a hotspot with no internet access.
6. **Keep both English and Persian (`EN` / `FA`) strings in sync** in `Sources/PenPadMac/Localization.swift`, `Web/index.html` (`I18N`), `README.md`, and `README.fa.md`.

## Build, Test, and Verification Commands

```bash
# Build & ad-hoc sign PenPad.app
./build.sh

# Build, verify, install to /Applications/PenPad.app, and launch
./install.sh

# Run Swift unit tests
swiftc -swift-version 5 \
  Sources/PenPadMac/Localization.swift \
  Sources/PenPadMac/InputInjector.swift \
  Tests/CoordinateTests.swift \
  -o /tmp/penpad_tests \
  -framework CoreGraphics -framework ApplicationServices && /tmp/penpad_tests && rm -f /tmp/penpad_tests

# Validate Web/index.html JavaScript syntax
python3 - << 'PY'
import re, subprocess, tempfile, os
html = open("Web/index.html", encoding="utf-8").read()
js = re.search(r"<script>([\s\S]*?)</script>", html).group(1)
with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as f:
    f.write(js); path = f.name
res = subprocess.run(["node", "--check", path], capture_output=True, text=True)
os.unlink(path)
assert res.returncode == 0, res.stderr
print("JS OK")
PY

# Verify running app (always bypass shell HTTP proxies for loopback)
curl --noproxy '*' -sSf http://127.0.0.1:8765/health
curl --noproxy '*' -sSf "http://127.0.0.1:8765/telemetry?limit=20"
```

## Wire Protocol (`ws://<mac-ip>:8766`)

Newline-batched UTF-8 text commands:
- Absolute: `d|nx|ny|p[|rawNx|rawNy|tMs]`, `m|nx|ny|p[|rawNx|rawNy|tMs]`, `u|nx|ny[|rawNx|rawNy|tMs]`, `h|nx|ny[|rawNx|rawNy|tMs]`
- Relative: `rd[|tMs]`, `rm|dx|dy[|tMs]`, `ru[|tMs]`, `rh|dx|dy[|tMs]`
- Other: `s|dx|dy`, `rc`, `cmd|undo|redo|copy|paste|escape`, `mod|shift|cmd|alt|0|1`, `meta|padW|padH|dpr|pointerType`, `ping` (replies `pong`)
- Server → Client config JSON: `{"type":"config","w":1920,"h":1080,"wsPort":8766}`

## Git Workflow

- `main`: tagged SemVer releases only (`v1.0.0`, `v1.1.0`, ...)
- `develop`: integration branch
- Feature/fix/perf/docs branches: `<type>/<short-name>`, single-concern Conventional Commits, merged with `git merge --no-ff`
