import Foundation
import CoreGraphics

func assertEq<T: Equatable>(_ actual: T, _ expected: T, _ msg: String, line: Int = #line) {
    if actual != expected {
        fputs("FAIL (line \(line)): \(msg)\n  expected: \(expected)\n  actual:   \(actual)\n", stderr)
        exit(1)
    }
}

func assertOk(_ cond: Bool, _ msg: String, line: Int = #line) {
    if !cond {
        fputs("FAIL (line \(line)): \(msg)\n", stderr)
        exit(1)
    }
}

@main
enum IOSCoreTests {
    static func main() {
        // 1. One-Euro filter behavior
        let f = OneEuroFilter(minCutoff: 6.5, beta: 0.18, dCutoff: 5.0)
        let first = f.filter(100.0, timestampMs: 0.0)
        assertEq(first, 100.0, "First sample passes through unchanged")
        let second = f.filter(110.0, timestampMs: 8.3)
        assertOk(second > 100.0 && second < 110.0, "Filter smooths step change")
        f.reset()
        assertEq(f.filter(50.0, timestampMs: 20.0), 50.0, "Reset clears filter state")

        // 2. ServerMessage parsing
        assertEq(ServerMessage.parse("pong"), .pong, "Parse pong")
        assertEq(
            ServerMessage.parse("{\"type\":\"config\",\"w\":1920,\"h\":1080,\"wsPort\":8766}"),
            .config(w: 1920, h: 1080, wsPort: 8766),
            "Parse config JSON"
        )
        assertEq(
            ServerMessage.parse("{\"type\":\"cursor\",\"nx\":0.25,\"ny\":0.75,\"x\":480,\"y\":810,\"inRegion\":true}"),
            .cursor(MacCursorState(nx: 0.25, ny: 0.75, x: 480, y: 810, inRegion: true, visible: true)),
            "Parse cursor JSON"
        )
        assertEq(
            ServerMessage.parse("{\"type\":\"focus\",\"editable\":true,\"app\":\"Notes\"}"),
            .focus(FocusState(editable: true, app: "Notes")),
            "Parse focus JSON"
        )
        assertEq(
            ServerMessage.parse("{\"type\":\"scribble_status\",\"state\":\"ready\"}"),
            .scribbleStatus("ready"),
            "Parse scribble_status"
        )

        // 3. Smart mapping & inverse cursor projection
        assertEq(PadMath.effectiveMapping(setting: .auto, padMode: .pointer, scribbleMode: false), .relative, "Smart Cursor uses Mouse/Relative")
        assertEq(PadMath.effectiveMapping(setting: .auto, padMode: .write, scribbleMode: false), .absolute, "Smart Write uses Tablet/Absolute")
        assertEq(PadMath.effectiveMapping(setting: .auto, padMode: .write, scribbleMode: true), .relative, "Smart Scribble thumb uses Relative")

        let mapped = PadMath.applyAreaScaleAndOffset(
            nx: 0.5, ny: 0.5,
            areaScalePercent: 60, offsetX: 0, offsetY: 0,
            macRegionW: 1920, macRegionH: 1080
        )
        assertOk(abs(mapped.nx - 0.5) < 0.001 && abs(mapped.ny - 0.5) < 0.001, "Center stays centered at 60% scale")

        let inv = PadMath.macToPadNormalized(
            nx: 0.2, ny: 0.2,
            effective: .absolute,
            areaScalePercent: 60, offsetX: 0, offsetY: 0,
            macRegionW: 1920, macRegionH: 1080
        )
        assertOk(abs(inv.nx) < 0.001 && abs(inv.ny) < 0.001 && inv.inPad, "Scaled corner projects cleanly to (0,0)")

        let outInv = PadMath.macToPadNormalized(
            nx: 0.05, ny: 0.5,
            effective: .absolute,
            areaScalePercent: 60, offsetX: 0, offsetY: 0,
            macRegionW: 1920, macRegionH: 1080
        )
        assertEq(outInv.inPad, false, "Cursor outside scaled region sets inPad=false")

        // 4. Scribble commit payload encoding
        let enc = PadMath.encodeScribbleCommit(
            script: .fa,
            padW: 1000,
            padH: 600,
            autoSpace: true,
            strokes: [[CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.3, y: 0.4)]]
        )
        assertOk(enc != nil && enc!.hasPrefix("scribble|") && enc!.contains("\"script\":\"fa\""), "Scribble payload encodes cleanly")

        print("ALL IOSCoreTests PASSED (100%)")
    }
}
