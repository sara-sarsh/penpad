# Contributing to PenPad

Contributions, bug reports, calibration data, and translations are welcome!

## Git Workflow

We follow a structured branching & SemVer model:
1. Branch off `develop`:
   - `feat/<short-name>` for new features
   - `fix/<short-name>` for bug fixes
   - `perf/<short-name>` for performance/battery improvements
   - `docs/<short-name>` for documentation
2. Make focused, single-concern commits using [Conventional Commits](https://www.conventionalcommits.org/):
   - `feat(web): ...`
   - `perf(mac): ...`
   - `fix(injector): ...`
   - `docs(readme): ...`
   - `test(core): ...`
   - `chore(ci): ...`
3. Verify your changes before opening a PR:
   - macOS build: `./build.sh`
   - Unit tests: `swiftc -swift-version 5 Sources/PenPadMac/Localization.swift Sources/PenPadMac/InputInjector.swift Tests/CoordinateTests.swift -o /tmp/penpad_tests -framework CoreGraphics -framework ApplicationServices && /tmp/penpad_tests`
   - Web JS syntax check: extract `<script>` from `Web/index.html` and run `node --check`.
4. Merge into `develop` with `--no-ff`. Releases merge `develop` into `main` and are tagged with SemVer (`vMAJOR.MINOR.PATCH`).

## Important Note on Accessibility Permissions

Rebuilding `PenPad.app` changes its ad-hoc code signature hash. During `Web/index.html` iterations you do **not** need to rebuild `PenPad.app` — the running server automatically prefers the sibling `Web/` directory.
