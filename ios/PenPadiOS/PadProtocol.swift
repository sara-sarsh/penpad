import Foundation
import CoreGraphics

enum MappingMode: String, CaseIterable {
    case auto
    case relative
    case absolute
}

enum EffectiveMapping: String {
    case relative
    case absolute
}

enum PadMode: String {
    case pointer
    case write
}

enum InputMode: String, CaseIterable {
    case auto
    case pen
    case all
}

enum SmoothingPreset: String, CaseIterable {
    case off
    case mild
    case strong
}

enum GhostInkMode: String, CaseIterable {
    case stay
    case fade
    case off
}

enum CanvasTheme: String, CaseIterable {
    case ruledDark = "ruled-dark"
    case gridDark = "grid-dark"
    case paperLight = "paper-light"
    case black = "black"
}

enum ScribbleScript: String, CaseIterable {
    case fa
    case en
    case auto
}

struct MacCursorState: Equatable {
    var nx: Double = 0.5
    var ny: Double = 0.5
    var x: Int = 0
    var y: Int = 0
    var inRegion: Bool = true
    var visible: Bool = false
}

struct FocusState: Equatable {
    var editable: Bool = false
    var app: String = ""
}

enum ServerMessage: Equatable {
    case pong
    case config(w: CGFloat, h: CGFloat, wsPort: Int)
    case cursor(MacCursorState)
    case focus(FocusState)
    case scribbleStatus(String)
    case scribbleResult(text: String, raw: String, ms: Int, engine: String)

    static func parse(_ raw: String) -> ServerMessage? {
        if raw == "pong" { return .pong }
        guard raw.first == "{", let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else {
            return nil
        }

        switch type {
        case "config":
            guard let w = (obj["w"] as? NSNumber)?.doubleValue, w > 0,
                  let h = (obj["h"] as? NSNumber)?.doubleValue, h > 0 else { return nil }
            let port = (obj["wsPort"] as? NSNumber)?.intValue ?? 8766
            return .config(w: CGFloat(w), h: CGFloat(h), wsPort: port)

        case "cursor":
            guard let nx = (obj["nx"] as? NSNumber)?.doubleValue, nx.isFinite,
                  let ny = (obj["ny"] as? NSNumber)?.doubleValue, ny.isFinite else { return nil }
            let x = Int(((obj["x"] as? NSNumber)?.doubleValue ?? 0).rounded())
            let y = Int(((obj["y"] as? NSNumber)?.doubleValue ?? 0).rounded())
            let inRegion = (obj["inRegion"] as? Bool) ?? true
            return .cursor(MacCursorState(nx: nx, ny: ny, x: x, y: y, inRegion: inRegion, visible: true))

        case "focus":
            let editable = (obj["editable"] as? Bool) ?? false
            let app = (obj["app"] as? String) ?? ""
            return .focus(FocusState(editable: editable, app: app))

        case "scribble_status":
            let state = (obj["state"] as? String) ?? ""
            return .scribbleStatus(state)

        case "scribble_result":
            let text = (obj["text"] as? String) ?? ""
            let rawText = (obj["raw"] as? String) ?? ""
            let ms = (obj["ms"] as? NSNumber)?.intValue ?? 0
            let engine = (obj["engine"] as? String) ?? ""
            return .scribbleResult(text: text, raw: rawText, ms: ms, engine: engine)

        default:
            return nil
        }
    }
}

enum PadMath {
    static func clamp01(_ v: Double) -> Double {
        return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v)
    }

    static func effectiveMapping(
        setting: MappingMode,
        padMode: PadMode,
        scribbleMode: Bool
    ) -> EffectiveMapping {
        switch setting {
        case .relative: return .relative
        case .absolute: return .absolute
        case .auto:
            if scribbleMode { return .relative }
            return padMode == .pointer ? .relative : .absolute
        }
    }

    static func applyAreaScaleAndOffset(
        nx: Double,
        ny: Double,
        areaScalePercent: Double,
        offsetX: Double,
        offsetY: Double,
        macRegionW: Double,
        macRegionH: Double
    ) -> (nx: Double, ny: Double) {
        let scale = min(1.0, max(0.25, areaScalePercent / 100.0))
        let margin = (1.0 - scale) * 0.5
        let ox = offsetX / max(1.0, macRegionW)
        let oy = offsetY / max(1.0, macRegionH)
        return (
            nx: clamp01(margin + nx * scale + ox),
            ny: clamp01(margin + ny * scale + oy)
        )
    }

    static func macToPadNormalized(
        nx: Double,
        ny: Double,
        effective: EffectiveMapping,
        areaScalePercent: Double,
        offsetX: Double,
        offsetY: Double,
        macRegionW: Double,
        macRegionH: Double
    ) -> (nx: Double, ny: Double, inPad: Bool) {
        if effective == .absolute {
            let scale = min(1.0, max(0.25, areaScalePercent / 100.0))
            let margin = (1.0 - scale) * 0.5
            let ox = offsetX / max(1.0, macRegionW)
            let oy = offsetY / max(1.0, macRegionH)
            let rawNx = (nx - margin - ox) / scale
            let rawNy = (ny - margin - oy) / scale
            let inPad = rawNx >= 0.0 && rawNx <= 1.0 && rawNy >= 0.0 && rawNy <= 1.0
            return (clamp01(rawNx), clamp01(rawNy), inPad)
        }
        let inPad = nx >= 0.0 && nx <= 1.0 && ny >= 0.0 && ny <= 1.0
        return (clamp01(nx), clamp01(ny), inPad)
    }

    static func fmt4(_ v: Double) -> String {
        return String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), v)
    }

    static func encodeScribbleCommit(
        script: ScribbleScript,
        padW: Int,
        padH: Int,
        autoSpace: Bool,
        strokes: [[CGPoint]]
    ) -> String? {
        let rounded: [[[Double]]] = strokes.map { stroke in
            stroke.map { pt in
                [
                    (Double(pt.x) * 10000.0).rounded() / 10000.0,
                    (Double(pt.y) * 10000.0).rounded() / 10000.0
                ]
            }
        }
        let payload: [String: Any] = [
            "script": script.rawValue,
            "w": max(1, padW),
            "h": max(1, padH),
            "autoSpace": autoSpace,
            "strokes": rounded
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return "scribble|\(json)"
    }
}
