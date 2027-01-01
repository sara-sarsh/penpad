import Foundation
import CoreGraphics

func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String, line: Int = #line) {
    if actual != expected {
        fputs("FAIL (line \(line)): \(message)\n  expected: \(expected)\n  actual:   \(actual)\n", stderr)
        exit(1)
    }
}

func assertTrue(_ cond: Bool, _ message: String, line: Int = #line) {
    if !cond {
        fputs("FAIL (line \(line)): \(message)\n", stderr)
        exit(1)
    }
}

func approx(_ a: CGFloat, _ b: CGFloat, eps: CGFloat = 0.001) -> Bool {
    return abs(a - b) <= eps
}

@main
enum CoordinateTests {
    static func main() {
        // 1. Primary screen Cocoa -> CoreGraphics conversion
        let primaryH: CGFloat = 982
        let fullCocoa = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let fullCG = InputInjector.cocoaRectToCGRect(fullCocoa, primaryScreenHeight: primaryH)
        assertEqual(fullCG, CGRect(x: 0, y: 0, width: 1512, height: 982), "Primary full screen should stay (0,0,1512,982)")

        // 2. Sub-region on primary screen (top-left quadrant in Cocoa is y = 491..982)
        let subCocoa = CGRect(x: 200, y: 500, width: 600, height: 400)
        let subCG = InputInjector.cocoaRectToCGRect(subCocoa, primaryScreenHeight: primaryH)
        assertEqual(subCG, CGRect(x: 200, y: 82, width: 600, height: 400), "Sub-region Y should flip relative to primary screen height")

        // 3. Secondary monitor positioned above primary monitor (Cocoa y = 982..2062)
        let upperCocoa = CGRect(x: 100, y: 982, width: 1920, height: 1080)
        let upperCG = InputInjector.cocoaRectToCGRect(upperCocoa, primaryScreenHeight: primaryH)
        assertEqual(upperCG, CGRect(x: 100, y: -1080, width: 1920, height: 1080), "Upper secondary monitor should have negative CG Y")

        // 4. Secondary monitor to the right (same baseline)
        let rightCocoa = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let rightCG = InputInjector.cocoaRectToCGRect(rightCocoa, primaryScreenHeight: primaryH)
        assertEqual(rightCG, CGRect(x: 1512, y: -98, width: 1920, height: 1080), "Right monitor Y offset should match primary height difference")

        // 5. Normalized coordinate mapping & clamping
        let target = CGRect(x: 100, y: 200, width: 800, height: 400)
        let p0 = InputInjector.mapNormalized(nx: 0, ny: 0, in: target)
        let p1 = InputInjector.mapNormalized(nx: 1, ny: 1, in: target)
        let pMid = InputInjector.mapNormalized(nx: 0.5, ny: 0.25, in: target)
        let pLow = InputInjector.mapNormalized(nx: -0.5, ny: -10, in: target)
        let pHigh = InputInjector.mapNormalized(nx: 1.5, ny: 2.0, in: target)

        assertTrue(approx(p0.x, 100) && approx(p0.y, 200), "Origin maps to top-left")
        assertTrue(approx(p1.x, 900) && approx(p1.y, 600), "(1,1) maps to bottom-right")
        assertTrue(approx(pMid.x, 500) && approx(pMid.y, 300), "Midpoint maps accurately")
        assertEqual(pLow, p0, "Negative coords clamp to 0")
        assertEqual(pHigh, p1, "Coords > 1 clamp to 1")

        // 6. Wire-protocol parsing (backward-compatible + extended telemetry + relative mode)
        assertEqual(
            PenPadCommand.parse("d|0.25|0.75|0.8"),
            .penDown(nx: 0.25, ny: 0.75, pressure: 0.8, rawNx: nil, rawNy: nil, tIpadMs: nil),
            "Parse penDown with pressure"
        )
        assertEqual(
            PenPadCommand.parse("d|0.1|0.2"),
            .penDown(nx: 0.1, ny: 0.2, pressure: 0.5, rawNx: nil, rawNy: nil, tIpadMs: nil),
            "Parse penDown default pressure"
        )
        assertEqual(
            PenPadCommand.parse("d|0.25|0.75|0.5|0.26|0.74|123.4"),
            .penDown(nx: 0.25, ny: 0.75, pressure: 0.5, rawNx: 0.26, rawNy: 0.74, tIpadMs: 123.4),
            "Parse penDown with telemetry"
        )
        assertEqual(
            PenPadCommand.parse("m|0.5|0.6|0.4"),
            .penDrag(nx: 0.5, ny: 0.6, pressure: 0.4, rawNx: nil, rawNy: nil, tIpadMs: nil),
            "Parse penDrag"
        )
        assertEqual(
            PenPadCommand.parse("m|0.5|0.6|0.4|0.51|0.59|456.7"),
            .penDrag(nx: 0.5, ny: 0.6, pressure: 0.4, rawNx: 0.51, rawNy: 0.59, tIpadMs: 456.7),
            "Parse penDrag with telemetry"
        )
        assertEqual(
            PenPadCommand.parse("u|0.5|0.6"),
            .penUp(nx: 0.5, ny: 0.6, rawNx: nil, rawNy: nil, tIpadMs: nil),
            "Parse penUp"
        )
        assertEqual(
            PenPadCommand.parse("u|0.5|0.6|0.52|0.61|789.0"),
            .penUp(nx: 0.5, ny: 0.6, rawNx: 0.52, rawNy: 0.61, tIpadMs: 789.0),
            "Parse penUp with telemetry"
        )
        assertEqual(
            PenPadCommand.parse("h|0.3|0.4"),
            .hover(nx: 0.3, ny: 0.4, rawNx: nil, rawNy: nil, tIpadMs: nil),
            "Parse hover"
        )
        assertEqual(
            PenPadCommand.parse("h|0.3|0.4|0.31|0.41|111.2"),
            .hover(nx: 0.3, ny: 0.4, rawNx: 0.31, rawNy: 0.41, tIpadMs: 111.2),
            "Parse hover with telemetry"
        )
        assertEqual(PenPadCommand.parse("meta|1024|576|2|pen"), .meta(padW: 1024, padH: 576, dpr: 2, pointerType: "pen"), "Parse meta")
        assertEqual(PenPadCommand.parse("rd"), .relDown(tIpadMs: nil), "Parse relDown bare")
        assertEqual(PenPadCommand.parse("rd|42.5"), .relDown(tIpadMs: 42.5), "Parse relDown timed")
        assertEqual(PenPadCommand.parse("rm|12.5|-4.2|1234.5"), .relDrag(dx: 12.5, dy: -4.2, tIpadMs: 1234.5), "Parse relDrag")
        assertEqual(PenPadCommand.parse("ru"), .relUp(tIpadMs: nil), "Parse relUp bare")
        assertEqual(PenPadCommand.parse("rh|3.0|1.5"), .relHover(dx: 3.0, dy: 1.5, tIpadMs: nil), "Parse relHover")
        assertEqual(PenPadCommand.parse("s|-12.5|20"), .scroll(dx: -12.5, dy: 20), "Parse scroll")
        assertEqual(PenPadCommand.parse("rc"), .rightClick, "Parse rightClick")
        assertEqual(PenPadCommand.parse("ping"), .ping, "Parse ping")
        assertEqual(PenPadCommand.parse("cmd|undo"), .shortcut("undo"), "Parse shortcut undo")
        assertEqual(PenPadCommand.parse("mod|shift|1"), .modifier(name: "shift", active: true), "Parse modifier on")
        assertEqual(PenPadCommand.parse("mod|shift|0"), .modifier(name: "shift", active: false), "Parse modifier off")
        assertEqual(PenPadCommand.parse("invalid|foo"), nil, "Reject unknown op")
        assertEqual(PenPadCommand.parse(""), nil, "Reject empty string")
        assertEqual(PenPadCommand.parse("d|bad|0.5"), nil, "Reject malformed floats")

        // 7. Clamp helper & Telemetry JSON serialization
        let clamped = InputInjector.clampPoint(CGPoint(x: -50, y: 1200), to: target)
        assertEqual(clamped, CGPoint(x: 100, y: 600), "clampPoint keeps cursor inside activeRegion")

        let injector = InputInjector(activeRegion: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        injector.dispatch(.meta(padW: 1024, padH: 576, dpr: 2.0, pointerType: "pen"))
        let jsonStr = injector.telemetryJSON(sampleLimit: 10)
        guard let jsonData = jsonStr.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            fputs("FAIL: telemetryJSON is not valid JSON: \(jsonStr)\n", stderr)
            exit(1)
        }
        assertTrue(parsed["region"] is [String: Any], "telemetryJSON contains region")
        assertTrue(parsed["stats"] is [String: Any], "telemetryJSON contains stats")
        assertTrue(parsed["recentSamples"] is [[String: Any]], "telemetryJSON contains recentSamples")
        if let ipad = parsed["ipad"] as? [String: Any] {
            assertEqual(ipad["pointerType"] as? String, "pen", "telemetryJSON records ipad pointerType")
            assertEqual(ipad["padW"] as? Double, 1024.0, "telemetryJSON records ipad padW")
        } else {
            fputs("FAIL: telemetryJSON missing ipad object\n", stderr)
            exit(1)
        }

        // 8. Battery-aware detailed telemetry window
        assertEqual(injector.isDetailedTelemetryActive, true, "telemetryJSON activates detailed telemetry window")
        injector.enableDetailedTelemetry(for: 0.0)
        assertEqual(injector.isDetailedTelemetryActive, false, "enableDetailedTelemetry(for: 0) disables detailed mode")

        // 9. Localization (EN/FA switching)
        let savedLang = AppLanguage.current
        AppLanguage.current = .en
        assertEqual(L10n.pauseBtn, "Pause", "EN pause label")
        assertEqual(AppLanguage.current.isRTL, false, "EN is LTR")
        AppLanguage.current = .fa
        assertEqual(L10n.pauseBtn, "توقف موقت", "FA pause label")
        assertEqual(AppLanguage.current.isRTL, true, "FA is RTL")
        AppLanguage.current = savedLang

        // 10. Scribble protocol parsing
        assertEqual(PenPadCommand.parse("scribble_warmup"), .scribbleWarmup, "Parse scribble_warmup")
        assertEqual(PenPadCommand.parse("focus_check"), .checkFocus, "Parse focus_check")
        assertEqual(PenPadCommand.parse("text|سلام دنیا"), .typeText("سلام دنیا"), "Parse text command")
        assertEqual(PenPadCommand.parse("cmd|del|5"), .deleteChars(5), "Parse deleteChars")
        assertEqual(PenPadCommand.parse("cmd|space"), .shortcut("space"), "Parse space shortcut")
        assertEqual(PenPadCommand.parse("cmd|backspace"), .shortcut("backspace"), "Parse backspace shortcut")
        assertEqual(PenPadCommand.parse("cmd|enter"), .shortcut("enter"), "Parse enter shortcut")
        if case let .scribbleCommit(json)? = PenPadCommand.parse("scribble|{\"script\":\"fa\",\"w\":800,\"h\":400,\"strokes\":[]}") {
            assertTrue(json.contains("\"script\":\"fa\""), "scribbleCommit carries JSON payload")
        } else {
            fputs("FAIL: expected scribbleCommit\n", stderr)
            exit(1)
        }

        // 11. Persian text normalization (Arabic variants, digits, پ چ ژ گ, ZWNJ, mixed EN)
        assertEqual(PersianTextNormalizer.normalize("سلام خوبى", script: .fa), "سلام خوبی", "Arabic alif maqsura -> Persian yeh")
        assertEqual(PersianTextNormalizer.normalize("كزارش بروره جطور ميشود", script: .fa), "گزارش پروژه چطور می‌شود", "Normalize Persian non-Arabic letters and ZWNJ")
        assertEqual(PersianTextNormalizer.normalize("تست ١٢٣", script: .fa), "تست ۱۲۳", "Arabic-Indic digits -> Persian digits")
        assertEqual(PersianTextNormalizer.normalize("Hello World 123", script: .en), "Hello World 123", "English text untouched")
        assertEqual(PersianTextNormalizer.normalize("سلام PenPad", script: .auto), "سلام PenPad", "Mixed FA+EN preserved")

        // 12. Stroke rasterization (includes single-point Persian dot)
        let testPayload = ScribblePayload(
            script: "fa",
            w: 1000,
            h: 500,
            strokes: [
                [[0.2, 0.4], [0.25, 0.5], [0.35, 0.48]],
                [[0.28, 0.36]] // single-point dot
            ],
            autoSpace: true
        )
        let rendered = HandwritingRecognizer.renderStrokesToCGImage(testPayload)
        assertTrue(rendered != nil, "renderStrokesToCGImage produces CGImage")
        if let cg = rendered {
            assertTrue(cg.width >= 320 && cg.height >= 180, "Rendered image meets minimum OCR dimensions")
        }

        // 13. v1.2.1 fixes: fullscreen_region command, autoSpace JSON decode, USB-C priority
        assertEqual(PenPadCommand.parse("cmd|fullscreen_region"), .fullScreenRegion, "Parse fullscreen_region")
        let autoSpaceData = "{\"script\":\"fa\",\"w\":800,\"h\":400,\"autoSpace\":true,\"strokes\":[]}".data(using: .utf8)!
        let decodedPayload = try? JSONDecoder().decode(ScribblePayload.self, from: autoSpaceData)
        assertEqual(decodedPayload?.autoSpace, true, "ScribblePayload decodes autoSpace")

        assertEqual(NetworkUtils.isUSBCableCandidate(name: "en8", ip: "169.254.93.253"), true, "en8 link-local detected as USB-C")
        assertEqual(NetworkUtils.isUSBCableCandidate(name: "en0", ip: "169.254.1.2"), false, "en0 link-local is NOT USB-C")
        assertEqual(NetworkUtils.isExcludedInterface("utun4"), true, "VPN utun interface excluded")
        let unsorted = [
            NetworkInterfaceAddress(name: "bridge100", address: "192.168.64.1", isUSB: false),
            NetworkInterfaceAddress(name: "en0", address: "172.17.72.181", isUSB: false),
            NetworkInterfaceAddress(name: "en8", address: "169.254.93.253", isUSB: true)
        ]
        let sorted = NetworkUtils.sortInterfaces(unsorted)
        assertEqual(sorted.first?.name, "en8", "USB-C interface sorted first ahead of Wi-Fi")
        assertEqual(sorted[1].name, "en0", "Wi-Fi sorted second")

        // 14. v1.3.0: live cursor snapshot, relative continuity, center_cursor, Bonjour host
        assertEqual(PenPadCommand.parse("cmd|center_cursor"), .centerCursor, "Parse center_cursor")

        let region = CGRect(x: 100, y: 50, width: 1000, height: 500)
        let insideSnap = InputInjector.makeCursorSnapshot(location: CGPoint(x: 600, y: 300), in: region)
        assertEqual(insideSnap.inRegion, true, "Midpoint cursor is inside region")
        assertTrue(approx(CGFloat(insideSnap.nx), 0.5) && approx(CGFloat(insideSnap.ny), 0.5), "Midpoint normalizes to (0.5, 0.5)")

        let edgeSnap = InputInjector.makeCursorSnapshot(location: CGPoint(x: 1100, y: 550), in: region)
        assertEqual(edgeSnap.inRegion, true, "Max edge cursor is inclusively inside region")

        let outsideSnap = InputInjector.makeCursorSnapshot(location: CGPoint(x: 1200, y: 20), in: region)
        assertEqual(outsideSnap.inRegion, false, "Out-of-bounds cursor reports inRegion == false")
        assertTrue(outsideSnap.nx > 1.0 && outsideSnap.ny < 0.0, "Out-of-bounds normalized coords remain unclamped for indicator")

        let activeBase = InputInjector.resolveRelativeBase(
            cached: CGPoint(x: 500, y: 250),
            systemLocation: CGPoint(x: 120, y: 80),
            elapsedSinceLastRel: 0.008,
            region: region
        )
        assertEqual(activeBase, CGPoint(x: 500, y: 250), "Active 120Hz relative motion uses cached internal point (no lag drop)")

        let idleBase = InputInjector.resolveRelativeBase(
            cached: CGPoint(x: 500, y: 250),
            systemLocation: CGPoint(x: 120, y: 80),
            elapsedSinceLastRel: 0.25,
            region: region
        )
        assertEqual(idleBase, CGPoint(x: 120, y: 80), "Idle relative motion re-syncs from real macOS cursor")

        let clampedIdle = InputInjector.resolveRelativeBase(
            cached: CGPoint(x: 500, y: 250),
            systemLocation: CGPoint(x: 9999, y: -50),
            elapsedSinceLastRel: 1.0,
            region: region
        )
        assertEqual(clampedIdle, CGPoint(x: 1100, y: 50), "Re-synced relative base clamps to active region")

        assertEqual(NetworkUtils.normalizeBonjourHost("MacBook-Pro"), "MacBook-Pro.local", "Append .local to bare hostname")
        assertEqual(NetworkUtils.normalizeBonjourHost("macbook-pro.local."), "macbook-pro.local", "Preserve .local and strip trailing dot")
        assertEqual(NetworkUtils.normalizeBonjourHost("my-mac.corp.example"), "my-mac.local", "Use first label for Bonjour .local")
        assertEqual(NetworkUtils.normalizeBonjourHost("localhost"), nil, "Reject localhost for Bonjour")
        assertEqual(NetworkUtils.normalizeBonjourHost("  "), nil, "Reject empty hostname")

        print("ALL CoordinateTests PASSED (100%)")
    }
}
