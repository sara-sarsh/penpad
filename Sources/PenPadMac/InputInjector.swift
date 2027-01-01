import Foundation
import CoreGraphics
import ApplicationServices

struct ActiveRegion: Equatable {
    var cgRect: CGRect
    var displayName: String
}

struct IPadMeta: Equatable {
    var padW: Double = 0
    var padH: Double = 0
    var dpr: Double = 1
    var pointerType: String = "unknown"
}

struct TelemetrySample {
    let op: String
    let tMacMs: Double
    let tIpadMs: Double?
    let rawNx: Double?
    let rawNy: Double?
    let nx: Double?
    let ny: Double?
    let targetX: Double
    let targetY: Double
    let actualX: Double
    let actualY: Double
    let errPx: Double
}

struct CursorSnapshot: Equatable {
    let nx: Double
    let ny: Double
    let x: Double
    let y: Double
    let inRegion: Bool
}

enum PenPadCommand: Equatable {
    case penDown(nx: Double, ny: Double, pressure: Double, rawNx: Double?, rawNy: Double?, tIpadMs: Double?)
    case penDrag(nx: Double, ny: Double, pressure: Double, rawNx: Double?, rawNy: Double?, tIpadMs: Double?)
    case penUp(nx: Double, ny: Double, rawNx: Double?, rawNy: Double?, tIpadMs: Double?)
    case hover(nx: Double, ny: Double, rawNx: Double?, rawNy: Double?, tIpadMs: Double?)
    case relDown(tIpadMs: Double?)
    case relDrag(dx: Double, dy: Double, tIpadMs: Double?)
    case relUp(tIpadMs: Double?)
    case relHover(dx: Double, dy: Double, tIpadMs: Double?)
    case meta(padW: Double, padH: Double, dpr: Double, pointerType: String)
    case scribbleCommit(json: String)
    case scribbleWarmup
    case typeText(String)
    case deleteChars(Int)
    case checkFocus
    case fullScreenRegion
    case centerCursor
    case scroll(dx: Double, dy: Double)
    case rightClick
    case ping
    case shortcut(String)
    case modifier(name: String, active: Bool)

    static func parse(_ raw: String) -> PenPadCommand? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed == "rc" { return .rightClick }
        if trimmed == "ping" { return .ping }
        if trimmed == "rd" { return .relDown(tIpadMs: nil) }
        if trimmed == "ru" { return .relUp(tIpadMs: nil) }
        if trimmed == "scribble_warmup" { return .scribbleWarmup }
        if trimmed == "focus_check" { return .checkFocus }
        if trimmed == "cmd|fullscreen_region" { return .fullScreenRegion }
        if trimmed == "cmd|center_cursor" { return .centerCursor }

        if trimmed.hasPrefix("scribble|") {
            let json = String(trimmed.dropFirst("scribble|".count))
            return json.isEmpty ? nil : .scribbleCommit(json: json)
        }
        if trimmed.hasPrefix("text|") {
            let value = String(trimmed.dropFirst("text|".count))
            return value.isEmpty ? nil : .typeText(value)
        }
        if trimmed.hasPrefix("cmd|del|") {
            let countStr = String(trimmed.dropFirst("cmd|del|".count))
            guard let count = Int(countStr), count > 0 else { return nil }
            return .deleteChars(count)
        }

        let parts = trimmed.split(separator: "|", omittingEmptySubsequences: false)
        guard let op = parts.first else { return nil }

        switch op {
        case "d":
            guard parts.count >= 3,
                  let nx = Double(parts[1]),
                  let ny = Double(parts[2]) else { return nil }
            let p = parts.count >= 4 ? (Double(parts[3]) ?? 0.5) : 0.5
            let rawNx = parts.count >= 5 ? Double(parts[4]) : nil
            let rawNy = parts.count >= 6 ? Double(parts[5]) : nil
            let tMs = parts.count >= 7 ? Double(parts[6]) : nil
            return .penDown(nx: nx, ny: ny, pressure: p, rawNx: rawNx, rawNy: rawNy, tIpadMs: tMs)
        case "m":
            guard parts.count >= 3,
                  let nx = Double(parts[1]),
                  let ny = Double(parts[2]) else { return nil }
            let p = parts.count >= 4 ? (Double(parts[3]) ?? 0.5) : 0.5
            let rawNx = parts.count >= 5 ? Double(parts[4]) : nil
            let rawNy = parts.count >= 6 ? Double(parts[5]) : nil
            let tMs = parts.count >= 7 ? Double(parts[6]) : nil
            return .penDrag(nx: nx, ny: ny, pressure: p, rawNx: rawNx, rawNy: rawNy, tIpadMs: tMs)
        case "u":
            guard parts.count >= 3,
                  let nx = Double(parts[1]),
                  let ny = Double(parts[2]) else { return nil }
            let rawNx = parts.count >= 4 ? Double(parts[3]) : nil
            let rawNy = parts.count >= 5 ? Double(parts[4]) : nil
            let tMs = parts.count >= 6 ? Double(parts[5]) : nil
            return .penUp(nx: nx, ny: ny, rawNx: rawNx, rawNy: rawNy, tIpadMs: tMs)
        case "h":
            guard parts.count >= 3,
                  let nx = Double(parts[1]),
                  let ny = Double(parts[2]) else { return nil }
            let rawNx = parts.count >= 4 ? Double(parts[3]) : nil
            let rawNy = parts.count >= 5 ? Double(parts[4]) : nil
            let tMs = parts.count >= 6 ? Double(parts[5]) : nil
            return .hover(nx: nx, ny: ny, rawNx: rawNx, rawNy: rawNy, tIpadMs: tMs)
        case "rd":
            let tMs = parts.count >= 2 ? Double(parts[1]) : nil
            return .relDown(tIpadMs: tMs)
        case "rm":
            guard parts.count >= 3,
                  let dx = Double(parts[1]),
                  let dy = Double(parts[2]) else { return nil }
            let tMs = parts.count >= 4 ? Double(parts[3]) : nil
            return .relDrag(dx: dx, dy: dy, tIpadMs: tMs)
        case "ru":
            let tMs = parts.count >= 2 ? Double(parts[1]) : nil
            return .relUp(tIpadMs: tMs)
        case "rh":
            guard parts.count >= 3,
                  let dx = Double(parts[1]),
                  let dy = Double(parts[2]) else { return nil }
            let tMs = parts.count >= 4 ? Double(parts[3]) : nil
            return .relHover(dx: dx, dy: dy, tIpadMs: tMs)
        case "meta":
            guard parts.count >= 5,
                  let padW = Double(parts[1]),
                  let padH = Double(parts[2]),
                  let dpr = Double(parts[3]) else { return nil }
            let pType = String(parts[4])
            return .meta(padW: padW, padH: padH, dpr: dpr, pointerType: pType)
        case "s":
            guard parts.count >= 3,
                  let dx = Double(parts[1]),
                  let dy = Double(parts[2]) else { return nil }
            return .scroll(dx: dx, dy: dy)
        case "cmd":
            guard parts.count >= 2 else { return nil }
            let name = String(parts[1])
            guard !name.isEmpty else { return nil }
            return .shortcut(name)
        case "mod":
            guard parts.count >= 3 else { return nil }
            let name = String(parts[1])
            let active = (parts[2] == "1" || parts[2] == "true")
            return .modifier(name: name, active: active)
        default:
            return nil
        }
    }
}

final class InputInjector {
    private let stateLock = NSLock()
    private let keyboardQueue = DispatchQueue(label: "com.sara.penpad.kbd", qos: .userInteractive)
    private let eventSource: CGEventSource? = {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.localEventsSuppressionInterval = 0.0
        return source
    }()

    private var _activeRegion: CGRect
    private var _isPaused: Bool = false
    private var _activeModifiers: CGEventFlags = []
    private var _lastPoint: CGPoint
    private var _lastRelSyncTime: TimeInterval = 0
    private var _isPenDown: Bool = false
    private var _lastDownTime: TimeInterval = 0
    private var _lastDownPoint: CGPoint = .zero
    private var _clickState: Int64 = 1

    private var _receivedEventCount: Int = 0
    private var _lastEventSummary: String = "—"
    private var _lastTelemetryDispatchTime: TimeInterval = 0

    // Rolling telemetry buffer (ring capacity 500)
    private let maxSamples = 500
    private var _samples: [TelemetrySample] = []
    private var _iPadMeta = IPadMeta()
    private var _telemetryActiveUntil: TimeInterval = 0
    private var _lastActivityNotifyTime: TimeInterval = 0

    var onTelemetryUpdate: ((Int, String) -> Void)?
    var onInputActivity: (() -> Void)?

    var isDetailedTelemetryActive: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return ProcessInfo.processInfo.systemUptime < _telemetryActiveUntil
    }

    func enableDetailedTelemetry(for seconds: TimeInterval = 120.0) {
        stateLock.lock()
        _telemetryActiveUntil = ProcessInfo.processInfo.systemUptime + max(0.0, seconds)
        stateLock.unlock()
    }

    var receivedEventCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _receivedEventCount
    }

    var lastEventSummary: String {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _lastEventSummary
    }

    var activeRegion: CGRect {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _activeRegion }
        set { stateLock.lock(); defer { stateLock.unlock() }; _activeRegion = newValue }
    }

    var isPaused: Bool {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _isPaused }
        set {
            stateLock.lock()
            let wasDown = _isPenDown
            let lastPt = _lastPoint
            let mods = _activeModifiers
            let clicks = _clickState
            _isPaused = newValue
            if newValue { _isPenDown = false }
            stateLock.unlock()

            if newValue && wasDown {
                if let up = CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseUp, mouseCursorPosition: lastPt, mouseButton: .left) {
                    up.setIntegerValueField(.mouseEventClickState, value: clicks)
                    up.flags = mods
                    up.post(tap: .cghidEventTap)
                }
            }
        }
    }

    init(activeRegion: CGRect = CGRect(x: 0, y: 0, width: 1512, height: 982)) {
        self._activeRegion = activeRegion
        self._lastPoint = CGPoint(x: activeRegion.midX, y: activeRegion.midY)
    }

    static func cocoaRectToCGRect(_ cocoaRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        return CGRect(
            x: cocoaRect.origin.x,
            y: primaryScreenHeight - (cocoaRect.origin.y + cocoaRect.size.height),
            width: cocoaRect.size.width,
            height: cocoaRect.size.height
        )
    }

    static func mapNormalized(nx: CGFloat, ny: CGFloat, in rect: CGRect) -> CGPoint {
        let clampedX = min(max(nx, 0.0), 1.0)
        let clampedY = min(max(ny, 0.0), 1.0)
        return CGPoint(
            x: rect.origin.x + clampedX * rect.size.width,
            y: rect.origin.y + clampedY * rect.size.height
        )
    }

    static func clampPoint(_ pt: CGPoint, to rect: CGRect) -> CGPoint {
        let minX = rect.origin.x
        let maxX = rect.origin.x + rect.size.width
        let minY = rect.origin.y
        let maxY = rect.origin.y + rect.size.height
        return CGPoint(
            x: min(max(pt.x, minX), maxX),
            y: min(max(pt.y, minY), maxY)
        )
    }

    static func resolveRelativeBase(
        cached: CGPoint,
        systemLocation: CGPoint?,
        elapsedSinceLastRel: TimeInterval,
        region: CGRect,
        maxCacheAge: TimeInterval = 0.12
    ) -> CGPoint {
        // Keep internal cursor position during active 120Hz relative streaming so lagging
        // CGEvent cursor reads never drop deltas; re-sync from macOS when idle.
        let useCached = elapsedSinceLastRel >= 0 && elapsedSinceLastRel < maxCacheAge
        let raw = useCached ? cached : (systemLocation ?? cached)
        return clampPoint(raw, to: region)
    }

    static func makeCursorSnapshot(location: CGPoint, in region: CGRect) -> CursorSnapshot {
        let w = max(region.width, 1)
        let h = max(region.height, 1)
        let nx = Double((location.x - region.origin.x) / w)
        let ny = Double((location.y - region.origin.y) / h)
        let inRegion = location.x >= region.minX && location.x <= region.maxX &&
            location.y >= region.minY && location.y <= region.maxY
        return CursorSnapshot(
            nx: nx.isFinite ? nx : 0.5,
            ny: ny.isFinite ? ny : 0.5,
            x: location.x.isFinite ? Double(location.x) : 0.0,
            y: location.y.isFinite ? Double(location.y) : 0.0,
            inRegion: inRegion
        )
    }

    func cursorSnapshot() -> CursorSnapshot {
        let now = ProcessInfo.processInfo.systemUptime
        stateLock.lock()
        let region = _activeRegion
        let fallback = _lastPoint
        let relActive = (_lastRelSyncTime > 0) && ((now - _lastRelSyncTime) < 0.12)
        stateLock.unlock()

        let loc = relActive ? fallback : (CGEvent(source: nil)?.location ?? fallback)
        return Self.makeCursorSnapshot(location: loc, in: region)
    }

    private func resolvedRelativeBaseLocked(now: TimeInterval) -> CGPoint {
        let elapsed = _lastRelSyncTime > 0 ? (now - _lastRelSyncTime) : .infinity
        let sysLoc = (elapsed < 0.12) ? nil : CGEvent(source: nil)?.location
        return Self.resolveRelativeBase(
            cached: _lastPoint,
            systemLocation: sysLoc,
            elapsedSinceLastRel: elapsed,
            region: _activeRegion
        )
    }

    static func isAccessibilityTrusted(prompt: Bool) -> Bool {
        if prompt {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            let options = [key: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            _ = CGRequestPostEventAccess()
        }
        return AXIsProcessTrusted() && CGPreflightPostEventAccess()
    }

    static func focusedFieldStatus() -> (editable: Bool, app: String) {
        guard AXIsProcessTrusted() else {
            return (false, "")
        }
        let systemWide = AXUIElementCreateSystemWide()

        var appName = ""
        var focusedAppRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedApplicationAttribute as CFString, &focusedAppRef) == .success,
           let appEl = focusedAppRef {
            var titleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl as! AXUIElement, kAXTitleAttribute as CFString, &titleRef) == .success,
               let title = titleRef as? String {
                appName = title
            }
        }

        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focused = focusedRef else {
            return (false, appName)
        }
        let element = focused as! AXUIElement

        let editableRoles: Set<String> = [
            "AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"
        ]
        var roleRef: CFTypeRef?
        var role = ""
        if AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
           let r = roleRef as? String {
            role = r
        }

        var valueSettable: DarwinBoolean = false
        let hasSettableValue = (AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &valueSettable) == .success && valueSettable.boolValue)

        var selSettable: DarwinBoolean = false
        let hasSettableSelection = (AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &selSettable) == .success && selSettable.boolValue)

        let editable = editableRoles.contains(role) || hasSettableValue || hasSettableSelection
        return (editable, appName)
    }

    private func recordTelemetry(_ summary: String, isRealInput: Bool = true) {
        let now = ProcessInfo.processInfo.systemUptime
        var shouldNotify = false
        var shouldNotifyActivity = false
        var count = 0
        var callback: ((Int, String) -> Void)?
        var activityCallback: (() -> Void)?

        stateLock.lock()
        _receivedEventCount += 1
        _lastEventSummary = summary
        count = _receivedEventCount
        if (now - _lastTelemetryDispatchTime) >= 0.25 || _receivedEventCount == 1 {
            _lastTelemetryDispatchTime = now
            shouldNotify = true
            callback = onTelemetryUpdate
        }
        if isRealInput && (now - _lastActivityNotifyTime) >= 1.0 {
            _lastActivityNotifyTime = now
            shouldNotifyActivity = true
            activityCallback = onInputActivity
        }
        stateLock.unlock()

        if shouldNotify, let cb = callback {
            DispatchQueue.main.async {
                cb(count, summary)
            }
        }
        if shouldNotifyActivity, let actCb = activityCallback {
            DispatchQueue.main.async {
                actCb()
            }
        }
    }

    private func appendSample(
        op: String,
        tIpadMs: Double?,
        rawNx: Double?,
        rawNy: Double?,
        nx: Double?,
        ny: Double?,
        target: CGPoint
    ) {
        let nowUptime = ProcessInfo.processInfo.systemUptime
        stateLock.lock()
        let detailed = nowUptime < _telemetryActiveUntil
        stateLock.unlock()

        // Battery optimization: avoid 120 Hz CGEvent cursor IPC reads unless /telemetry
        // was recently queried or this is a discrete pen-down / pen-up event.
        let sampleActual = detailed || op == "d" || op == "u" || op == "rd" || op == "ru"
        let actual = sampleActual ? (CGEvent(source: nil)?.location ?? target) : target
        let err = hypot(Double(actual.x - target.x), Double(actual.y - target.y))
        let nowMs = nowUptime * 1000.0
        let sample = TelemetrySample(
            op: op,
            tMacMs: nowMs,
            tIpadMs: tIpadMs,
            rawNx: rawNx,
            rawNy: rawNy,
            nx: nx,
            ny: ny,
            targetX: Double(target.x),
            targetY: Double(target.y),
            actualX: Double(actual.x),
            actualY: Double(actual.y),
            errPx: err
        )

        stateLock.lock()
        _samples.append(sample)
        if _samples.count > maxSamples {
            _samples.removeFirst(_samples.count - maxSamples)
        }
        stateLock.unlock()
    }

    func clearTelemetry() {
        stateLock.lock()
        _samples.removeAll(keepingCapacity: true)
        stateLock.unlock()
    }

    private static func finite(_ v: Double) -> Double {
        return v.isFinite ? v : 0.0
    }

    private static func roundTo(_ v: Double, places: Int = 2) -> Double {
        let clean = finite(v)
        let factor = pow(10.0, Double(places))
        return (clean * factor).rounded() / factor
    }

    private static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        guard !sorted.isEmpty else { return 0.0 }
        let idx = min(max(Int((Double(sorted.count - 1) * p).rounded()), 0), sorted.count - 1)
        return sorted[idx]
    }

    func telemetryJSON(sampleLimit: Int = 80) -> String {
        enableDetailedTelemetry(for: 120.0)
        let limit = min(max(sampleLimit, 0), maxSamples)

        stateLock.lock()
        let region = _activeRegion
        let meta = _iPadMeta
        let totalEvents = _receivedEventCount
        let samplesSnapshot = _samples
        let fallbackPoint = _lastPoint
        stateLock.unlock()

        let currentCursor = CGEvent(source: nil)?.location ?? fallbackPoint

        // Compute dt stats from consecutive Mac timestamps in (0.5, 250) ms
        var dts: [Double] = []
        if samplesSnapshot.count >= 2 {
            dts.reserveCapacity(samplesSnapshot.count - 1)
            for i in 1..<samplesSnapshot.count {
                let dt = samplesSnapshot[i].tMacMs - samplesSnapshot[i - 1].tMacMs
                if dt > 0.5 && dt < 250.0 {
                    dts.append(dt)
                }
            }
        }
        dts.sort()
        let dtP50 = Self.percentile(dts, 0.50)
        let dtP95 = Self.percentile(dts, 0.95)
        let dtMax = dts.last ?? 0.0
        let sampleRateHz = dtP50 > 0.0 ? (1000.0 / dtP50) : 0.0

        // Compute Mac positioning error stats
        let errs = samplesSnapshot.map { Self.finite($0.errPx) }.sorted()
        let errMean = errs.isEmpty ? 0.0 : (errs.reduce(0, +) / Double(errs.count))
        let errP95 = Self.percentile(errs, 0.95)
        let errMax = errs.last ?? 0.0

        // Compute One-Euro filter lag stats in Mac pixels
        let regionW = max(Double(region.width), 1.0)
        let regionH = max(Double(region.height), 1.0)
        var lags: [Double] = []
        for s in samplesSnapshot {
            if let rx = s.rawNx, let ry = s.rawNy, let fx = s.nx, let fy = s.ny {
                let lag = hypot((rx - fx) * regionW, (ry - fy) * regionH)
                if lag.isFinite {
                    lags.append(lag)
                }
            }
        }
        let lagMean = lags.isEmpty ? 0.0 : (lags.reduce(0, +) / Double(lags.count))
        let lagMax = lags.max() ?? 0.0

        // Bounds
        var minNx: Double? = nil, maxNx: Double? = nil
        var minNy: Double? = nil, maxNy: Double? = nil
        var minMacX: Double? = nil, maxMacX: Double? = nil
        var minMacY: Double? = nil, maxMacY: Double? = nil
        for s in samplesSnapshot {
            if let x = s.nx, x.isFinite {
                minNx = minNx.map { min($0, x) } ?? x
                maxNx = maxNx.map { max($0, x) } ?? x
            }
            if let y = s.ny, y.isFinite {
                minNy = minNy.map { min($0, y) } ?? y
                maxNy = maxNy.map { max($0, y) } ?? y
            }
            let mx = Self.finite(s.actualX)
            let my = Self.finite(s.actualY)
            minMacX = minMacX.map { min($0, mx) } ?? mx
            maxMacX = maxMacX.map { max($0, mx) } ?? mx
            minMacY = minMacY.map { min($0, my) } ?? my
            maxMacY = maxMacY.map { max($0, my) } ?? my
        }

        let ratioX = meta.padW > 0 ? (regionW / meta.padW) : 0.0
        let ratioY = meta.padH > 0 ? (regionH / meta.padH) : 0.0

        let tailSamples = limit == 0 ? [] : Array(samplesSnapshot.suffix(limit))
        let serializedSamples: [[String: Any]] = tailSamples.map { s in
            var obj: [String: Any] = [
                "op": s.op,
                "tMacMs": Self.roundTo(s.tMacMs, places: 2),
                "targetX": Self.roundTo(s.targetX, places: 2),
                "targetY": Self.roundTo(s.targetY, places: 2),
                "actualX": Self.roundTo(s.actualX, places: 2),
                "actualY": Self.roundTo(s.actualY, places: 2),
                "errPx": Self.roundTo(s.errPx, places: 2)
            ]
            if let tI = s.tIpadMs, tI.isFinite { obj["tIpadMs"] = Self.roundTo(tI, places: 1) }
            if let rx = s.rawNx, rx.isFinite { obj["rawNx"] = Self.roundTo(rx, places: 4) }
            if let ry = s.rawNy, ry.isFinite { obj["rawNy"] = Self.roundTo(ry, places: 4) }
            if let fx = s.nx, fx.isFinite { obj["nx"] = Self.roundTo(fx, places: 4) }
            if let fy = s.ny, fy.isFinite { obj["ny"] = Self.roundTo(fy, places: 4) }
            return obj
        }

        var boundsObj: [String: Any] = [:]
        if let v = minNx { boundsObj["minNx"] = Self.roundTo(v, places: 4) }
        if let v = maxNx { boundsObj["maxNx"] = Self.roundTo(v, places: 4) }
        if let v = minNy { boundsObj["minNy"] = Self.roundTo(v, places: 4) }
        if let v = maxNy { boundsObj["maxNy"] = Self.roundTo(v, places: 4) }
        if let v = minMacX { boundsObj["minMacX"] = Self.roundTo(v, places: 1) }
        if let v = maxMacX { boundsObj["maxMacX"] = Self.roundTo(v, places: 1) }
        if let v = minMacY { boundsObj["minMacY"] = Self.roundTo(v, places: 1) }
        if let v = maxMacY { boundsObj["maxMacY"] = Self.roundTo(v, places: 1) }

        let root: [String: Any] = [
            "region": [
                "x": Self.roundTo(Double(region.origin.x), places: 1),
                "y": Self.roundTo(Double(region.origin.y), places: 1),
                "w": Self.roundTo(Double(region.width), places: 1),
                "h": Self.roundTo(Double(region.height), places: 1)
            ],
            "ipad": [
                "padW": Self.roundTo(meta.padW, places: 1),
                "padH": Self.roundTo(meta.padH, places: 1),
                "dpr": Self.roundTo(meta.dpr, places: 2),
                "pointerType": meta.pointerType
            ],
            "currentCursor": [
                "x": Self.roundTo(Double(currentCursor.x), places: 2),
                "y": Self.roundTo(Double(currentCursor.y), places: 2)
            ],
            "stats": [
                "totalEvents": totalEvents,
                "bufferedSamples": samplesSnapshot.count,
                "sampleRateHz": Self.roundTo(sampleRateHz, places: 1),
                "dtMs": [
                    "p50": Self.roundTo(dtP50, places: 2),
                    "p95": Self.roundTo(dtP95, places: 2),
                    "max": Self.roundTo(dtMax, places: 2)
                ],
                "macErrorPx": [
                    "mean": Self.roundTo(errMean, places: 2),
                    "p95": Self.roundTo(errP95, places: 2),
                    "max": Self.roundTo(errMax, places: 2)
                ],
                "filterLagPx": [
                    "mean": Self.roundTo(lagMean, places: 2),
                    "max": Self.roundTo(lagMax, places: 2)
                ],
                "speedRatioMacPerIpadPx": [
                    "x": Self.roundTo(ratioX, places: 3),
                    "y": Self.roundTo(ratioY, places: 3)
                ],
                "bounds": boundsObj
            ],
            "recentSamples": serializedSamples
        ]

        if let data = try? JSONSerialization.data(withJSONObject: root, options: []),
           let json = String(data: data, encoding: .utf8) {
            return json
        }
        return "{\"error\":\"serialization_failed\"}"
    }

    func dispatch(_ command: PenPadCommand) {
        switch command {
        case let .penDown(nx, ny, p, rawNx, rawNy, tIpadMs):
            recordTelemetry("down")
            handlePenDown(nx: nx, ny: ny, pressure: p, rawNx: rawNx, rawNy: rawNy, tIpadMs: tIpadMs)
        case let .penDrag(nx, ny, p, rawNx, rawNy, tIpadMs):
            recordTelemetry("drag")
            handlePenDrag(nx: nx, ny: ny, pressure: p, rawNx: rawNx, rawNy: rawNy, tIpadMs: tIpadMs)
        case let .penUp(nx, ny, rawNx, rawNy, tIpadMs):
            recordTelemetry("up")
            handlePenUp(nx: nx, ny: ny, rawNx: rawNx, rawNy: rawNy, tIpadMs: tIpadMs)
        case let .hover(nx, ny, rawNx, rawNy, tIpadMs):
            recordTelemetry("hover")
            handleHover(nx: nx, ny: ny, rawNx: rawNx, rawNy: rawNy, tIpadMs: tIpadMs)
        case let .relDown(tIpadMs):
            recordTelemetry("relDown")
            handleRelDown(tIpadMs: tIpadMs)
        case let .relDrag(dx, dy, tIpadMs):
            recordTelemetry("relDrag")
            handleRelDrag(dx: dx, dy: dy, tIpadMs: tIpadMs)
        case let .relUp(tIpadMs):
            recordTelemetry("relUp")
            handleRelUp(tIpadMs: tIpadMs)
        case let .relHover(dx, dy, tIpadMs):
            recordTelemetry("relHover")
            handleRelHover(dx: dx, dy: dy, tIpadMs: tIpadMs)
        case let .meta(padW, padH, dpr, pointerType):
            stateLock.lock()
            _iPadMeta = IPadMeta(padW: padW, padH: padH, dpr: dpr, pointerType: pointerType)
            stateLock.unlock()
            recordTelemetry("meta", isRealInput: false)
        case .scribbleCommit:
            recordTelemetry("scribble")
        case .scribbleWarmup:
            recordTelemetry("scribble_warmup", isRealInput: false)
        case let .typeText(text):
            recordTelemetry("text")
            handleTypeText(text)
        case let .deleteChars(count):
            recordTelemetry("del:\(count)")
            handleDeleteChars(count)
        case .checkFocus:
            recordTelemetry("focus_check", isRealInput: false)
        case .fullScreenRegion:
            recordTelemetry("fullscreen_region", isRealInput: false)
        case .centerCursor:
            recordTelemetry("cmd:center_cursor", isRealInput: false)
            handleCenterCursor()
        case let .scroll(dx, dy):
            recordTelemetry("scroll")
            handleScroll(dx: dx, dy: dy)
        case .rightClick:
            recordTelemetry("rightClick")
            handleRightClick()
        case .ping:
            recordTelemetry("ping", isRealInput: false)
        case let .shortcut(name):
            recordTelemetry("cmd:\(name)")
            handleShortcut(name)
        case let .modifier(name, active):
            recordTelemetry("mod:\(name)=\(active ? 1 : 0)")
            setModifier(name, active: active)
        }
    }

    func testCursorNudge() -> Bool {
        let current = CGEvent(source: nil)?.location ?? CGPoint(x: activeRegion.midX, y: activeRegion.midY)
        let nudged = CGPoint(x: current.x + 28, y: current.y)

        if let moveOut = CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved, mouseCursorPosition: nudged, mouseButton: .left) {
            moveOut.post(tap: .cghidEventTap)
        }

        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.08) { [weak self] in
            if let moveBack = CGEvent(mouseEventSource: self?.eventSource, mouseType: .mouseMoved, mouseCursorPosition: current, mouseButton: .left) {
                moveBack.post(tap: .cghidEventTap)
            }
        }

        return Self.isAccessibilityTrusted(prompt: false)
    }

    // MARK: - Absolute Mode Handlers

    func handlePenDown(
        nx: Double,
        ny: Double,
        pressure: Double,
        rawNx: Double? = nil,
        rawNy: Double? = nil,
        tIpadMs: Double? = nil
    ) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        let point = Self.mapNormalized(nx: CGFloat(nx), ny: CGFloat(ny), in: _activeRegion)
        let now = ProcessInfo.processInfo.systemUptime
        let dist = hypot(point.x - _lastDownPoint.x, point.y - _lastDownPoint.y)

        if (now - _lastDownTime) < 0.32 && dist < 14.0 {
            _clickState = min(_clickState + 1, 3)
        } else {
            _clickState = 1
        }
        _lastDownTime = now
        _lastDownPoint = point
        _lastPoint = point
        _lastRelSyncTime = 0
        _isPenDown = true
        let clickState = _clickState
        let mods = _activeModifiers
        stateLock.unlock()

        if let move = CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) {
            move.flags = mods
            move.post(tap: .cghidEventTap)
        }

        if let event = CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left) {
            event.setIntegerValueField(.mouseEventClickState, value: clickState)
            event.flags = mods
            if pressure > 0 && pressure <= 1 && abs(pressure - 0.5) > 0.01 {
                event.setDoubleValueField(.tabletEventPointPressure, value: pressure)
            }
            event.post(tap: .cghidEventTap)
        }

        appendSample(op: "d", tIpadMs: tIpadMs, rawNx: rawNx, rawNy: rawNy, nx: nx, ny: ny, target: point)
    }

    func handlePenDrag(
        nx: Double,
        ny: Double,
        pressure: Double,
        rawNx: Double? = nil,
        rawNy: Double? = nil,
        tIpadMs: Double? = nil
    ) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        let wasDown = _isPenDown
        if !wasDown {
            stateLock.unlock()
            handlePenDown(nx: nx, ny: ny, pressure: pressure, rawNx: rawNx, rawNy: rawNy, tIpadMs: tIpadMs)
            return
        }
        let point = Self.mapNormalized(nx: CGFloat(nx), ny: CGFloat(ny), in: _activeRegion)
        _lastPoint = point
        _lastRelSyncTime = 0
        let clickState = _clickState
        let mods = _activeModifiers
        stateLock.unlock()

        if let event = CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseDragged, mouseCursorPosition: point, mouseButton: .left) {
            event.setIntegerValueField(.mouseEventClickState, value: clickState)
            event.flags = mods
            if pressure > 0 && pressure <= 1 && abs(pressure - 0.5) > 0.01 {
                event.setDoubleValueField(.tabletEventPointPressure, value: pressure)
            }
            event.post(tap: .cghidEventTap)
        }

        appendSample(op: "m", tIpadMs: tIpadMs, rawNx: rawNx, rawNy: rawNy, nx: nx, ny: ny, target: point)
    }

    func handlePenUp(
        nx: Double,
        ny: Double,
        rawNx: Double? = nil,
        rawNy: Double? = nil,
        tIpadMs: Double? = nil
    ) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        let point = Self.mapNormalized(nx: CGFloat(nx), ny: CGFloat(ny), in: _activeRegion)
        _lastPoint = point
        _lastRelSyncTime = 0
        guard _isPenDown else { stateLock.unlock(); return }
        _isPenDown = false
        let clickState = _clickState
        let mods = _activeModifiers
        stateLock.unlock()

        if let event = CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) {
            event.setIntegerValueField(.mouseEventClickState, value: clickState)
            event.flags = mods
            event.post(tap: .cghidEventTap)
        }

        appendSample(op: "u", tIpadMs: tIpadMs, rawNx: rawNx, rawNy: rawNy, nx: nx, ny: ny, target: point)
    }

    func handleHover(
        nx: Double,
        ny: Double,
        rawNx: Double? = nil,
        rawNy: Double? = nil,
        tIpadMs: Double? = nil
    ) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        let point = Self.mapNormalized(nx: CGFloat(nx), ny: CGFloat(ny), in: _activeRegion)
        let needsRelease = _isPenDown
        let prevPoint = _lastPoint
        let clickState = _clickState
        let mods = _activeModifiers
        _isPenDown = false
        _lastPoint = point
        _lastRelSyncTime = 0
        stateLock.unlock()

        if needsRelease,
           let up = CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseUp, mouseCursorPosition: prevPoint, mouseButton: .left) {
            up.setIntegerValueField(.mouseEventClickState, value: clickState)
            up.flags = mods
            up.post(tap: .cghidEventTap)
        }

        if let move = CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) {
            move.flags = mods
            move.post(tap: .cghidEventTap)
        }

        appendSample(op: "h", tIpadMs: tIpadMs, rawNx: rawNx, rawNy: rawNy, nx: nx, ny: ny, target: point)
    }

    // MARK: - Relative Mode Handlers

    func handleCenterCursor() {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        let point = CGPoint(x: _activeRegion.midX, y: _activeRegion.midY)
        _lastPoint = point
        _lastRelSyncTime = 0
        let mods = _activeModifiers
        stateLock.unlock()

        if let move = CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) {
            move.flags = mods
            move.post(tap: .cghidEventTap)
        }
    }

    func handleRelDown(tIpadMs: Double? = nil) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let point = resolvedRelativeBaseLocked(now: now)
        let dist = hypot(point.x - _lastDownPoint.x, point.y - _lastDownPoint.y)

        if (now - _lastDownTime) < 0.32 && dist < 14.0 {
            _clickState = min(_clickState + 1, 3)
        } else {
            _clickState = 1
        }
        _lastDownTime = now
        _lastDownPoint = point
        _lastPoint = point
        _lastRelSyncTime = now
        _isPenDown = true
        let clickState = _clickState
        let mods = _activeModifiers
        let region = _activeRegion
        stateLock.unlock()

        if let event = CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left) {
            event.setIntegerValueField(.mouseEventClickState, value: clickState)
            event.flags = mods
            event.post(tap: .cghidEventTap)
        }

        let nx = region.width > 0 ? Double((point.x - region.origin.x) / region.width) : nil
        let ny = region.height > 0 ? Double((point.y - region.origin.y) / region.height) : nil
        appendSample(op: "rd", tIpadMs: tIpadMs, rawNx: nil, rawNy: nil, nx: nx, ny: ny, target: point)
    }

    func handleRelDrag(dx: Double, dy: Double, tIpadMs: Double? = nil) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let base = resolvedRelativeBaseLocked(now: now)
        let region = _activeRegion
        let point = Self.clampPoint(CGPoint(x: base.x + CGFloat(dx), y: base.y + CGFloat(dy)), to: region)
        let wasDown = _isPenDown
        _lastPoint = point
        _lastRelSyncTime = now
        let clickState = _clickState
        let mods = _activeModifiers
        stateLock.unlock()

        if !wasDown {
            handleRelDown(tIpadMs: tIpadMs)
            return
        }

        if let event = CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseDragged, mouseCursorPosition: point, mouseButton: .left) {
            event.setIntegerValueField(.mouseEventClickState, value: clickState)
            event.flags = mods
            event.post(tap: .cghidEventTap)
        }

        let nx = region.width > 0 ? Double((point.x - region.origin.x) / region.width) : nil
        let ny = region.height > 0 ? Double((point.y - region.origin.y) / region.height) : nil
        appendSample(op: "rm", tIpadMs: tIpadMs, rawNx: nil, rawNy: nil, nx: nx, ny: ny, target: point)
    }

    func handleRelUp(tIpadMs: Double? = nil) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let region = _activeRegion
        let point = resolvedRelativeBaseLocked(now: now)
        _lastPoint = point
        _lastRelSyncTime = now
        guard _isPenDown else { stateLock.unlock(); return }
        _isPenDown = false
        let clickState = _clickState
        let mods = _activeModifiers
        stateLock.unlock()

        if let event = CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) {
            event.setIntegerValueField(.mouseEventClickState, value: clickState)
            event.flags = mods
            event.post(tap: .cghidEventTap)
        }

        let nx = region.width > 0 ? Double((point.x - region.origin.x) / region.width) : nil
        let ny = region.height > 0 ? Double((point.y - region.origin.y) / region.height) : nil
        appendSample(op: "ru", tIpadMs: tIpadMs, rawNx: nil, rawNy: nil, nx: nx, ny: ny, target: point)
    }

    func handleRelHover(dx: Double, dy: Double, tIpadMs: Double? = nil) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let base = resolvedRelativeBaseLocked(now: now)
        let region = _activeRegion
        let point = Self.clampPoint(CGPoint(x: base.x + CGFloat(dx), y: base.y + CGFloat(dy)), to: region)
        let needsRelease = _isPenDown
        let prevPoint = _lastPoint
        let clickState = _clickState
        let mods = _activeModifiers
        _isPenDown = false
        _lastPoint = point
        _lastRelSyncTime = now
        stateLock.unlock()

        if needsRelease,
           let up = CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseUp, mouseCursorPosition: prevPoint, mouseButton: .left) {
            up.setIntegerValueField(.mouseEventClickState, value: clickState)
            up.flags = mods
            up.post(tap: .cghidEventTap)
        }

        if let move = CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) {
            move.flags = mods
            move.post(tap: .cghidEventTap)
        }

        let nx = region.width > 0 ? Double((point.x - region.origin.x) / region.width) : nil
        let ny = region.height > 0 ? Double((point.y - region.origin.y) / region.height) : nil
        appendSample(op: "rh", tIpadMs: tIpadMs, rawNx: nil, rawNy: nil, nx: nx, ny: ny, target: point)
    }

    // MARK: - Other Input Handlers

    func handleRightClick() {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let point = resolvedRelativeBaseLocked(now: now)
        _lastPoint = point
        let mods = _activeModifiers
        stateLock.unlock()

        if let down = CGEvent(mouseEventSource: eventSource, mouseType: .rightMouseDown, mouseCursorPosition: point, mouseButton: .right) {
            down.flags = mods
            down.post(tap: .cghidEventTap)
        }
        if let up = CGEvent(mouseEventSource: eventSource, mouseType: .rightMouseUp, mouseCursorPosition: point, mouseButton: .right) {
            up.flags = mods
            up.post(tap: .cghidEventTap)
        }
    }

    func handleScroll(dx: Double, dy: Double) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        stateLock.unlock()

        let clampedDX = max(min(dx, 500), -500)
        let clampedDY = max(min(dy, 500), -500)
        guard let event = CGEvent(
            scrollWheelEvent2Source: eventSource,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(clampedDY.rounded()),
            wheel2: Int32(clampedDX.rounded()),
            wheel3: 0
        ) else { return }
        event.post(tap: .cghidEventTap)
    }

    func handleShortcut(_ name: String) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        stateLock.unlock()

        let keyCode: CGKeyCode
        let flags: CGEventFlags
        switch name.lowercased() {
        case "undo":
            keyCode = 6 // z
            flags = .maskCommand
        case "redo":
            keyCode = 6 // z
            flags = [.maskCommand, .maskShift]
        case "copy":
            keyCode = 8 // c
            flags = .maskCommand
        case "paste":
            keyCode = 9 // v
            flags = .maskCommand
        case "escape", "esc":
            keyCode = 53
            flags = []
        case "space":
            keyCode = 49
            flags = []
        case "backspace", "delete":
            keyCode = 51
            flags = []
        case "enter", "return":
            keyCode = 36
            flags = []
        default:
            return
        }

        guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    func handleDeleteChars(_ count: Int) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        stateLock.unlock()

        let safeCount = min(max(count, 0), 200)
        guard safeCount > 0 else { return }
        // Run off netQueue so usleep never blocks 120Hz mouse packets
        keyboardQueue.async { [weak self] in
            guard let self = self else { return }
            for _ in 0..<safeCount {
                guard let down = CGEvent(keyboardEventSource: self.eventSource, virtualKey: 51, keyDown: true),
                      let up = CGEvent(keyboardEventSource: self.eventSource, virtualKey: 51, keyDown: false) else { break }
                down.flags = []
                up.flags = []
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
                usleep(1200)
            }
        }
    }

    func handleTypeText(_ text: String) {
        stateLock.lock()
        guard !_isPaused else { stateLock.unlock(); return }
        stateLock.unlock()

        guard !text.isEmpty else { return }
        let utf16 = Array(text.utf16)
        // Run off netQueue so usleep never blocks 120Hz mouse packets
        keyboardQueue.async { [weak self] in
            guard let self = self else { return }
            let chunkSize = 16
            var idx = 0
            while idx < utf16.count {
                let end = min(idx + chunkSize, utf16.count)
                var chunk = Array(utf16[idx..<end])
                if let down = CGEvent(keyboardEventSource: self.eventSource, virtualKey: 0, keyDown: true),
                   let up = CGEvent(keyboardEventSource: self.eventSource, virtualKey: 0, keyDown: false) {
                    down.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: &chunk)
                    up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: &chunk)
                    down.post(tap: .cghidEventTap)
                    up.post(tap: .cghidEventTap)
                }
                idx = end
                if idx < utf16.count {
                    usleep(2000)
                }
            }
        }
    }

    func setModifier(_ name: String, active: Bool) {
        let flag: CGEventFlags
        switch name.lowercased() {
        case "shift": flag = .maskShift
        case "cmd", "command": flag = .maskCommand
        case "alt", "option", "opt": flag = .maskAlternate
        default: return
        }

        stateLock.lock()
        if active {
            _activeModifiers.insert(flag)
        } else {
            _activeModifiers.remove(flag)
        }
        stateLock.unlock()
    }

    func clearModifiers() {
        stateLock.lock()
        _activeModifiers = []
        stateLock.unlock()
    }
}
