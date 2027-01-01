import SwiftUI
import UIKit

final class PadCanvasController: ObservableObject {
    weak var canvasView: PadCanvasUIView?
    var onHudMessage: ((String, TimeInterval) -> Void)?
    var onScribbleCountdown: ((Double) -> Void)? // duration seconds (0 to cancel)
    var onPenDetectedChanged: ((Bool) -> Void)?

    func clearInk() {
        canvasView?.clearInk()
    }

    func clearScribble() {
        canvasView?.clearScribble()
    }

    func commitScribbleNow() {
        canvasView?.commitScribble()
    }
}

struct TouchPadView: UIViewRepresentable {
    @ObservedObject var settings: PadSettings
    @ObservedObject var client: PeerClient
    @ObservedObject var controller: PadCanvasController
    let padMode: PadMode
    let scribbleMode: Bool
    let auxHeld: Bool
    let onTapDragChanged: (Bool) -> Void

    func makeUIView(context: Context) -> PadCanvasUIView {
        let view = PadCanvasUIView()
        view.settings = settings
        view.client = client
        view.controller = controller
        view.onTapDragChanged = onTapDragChanged
        controller.canvasView = view
        return view
    }

    func updateUIView(_ uiView: PadCanvasUIView, context: Context) {
        uiView.settings = settings
        uiView.client = client
        uiView.controller = controller
        uiView.onTapDragChanged = onTapDragChanged
        uiView.syncState(
            padMode: padMode,
            scribbleMode: scribbleMode,
            auxHeld: auxHeld
        )
    }
}

final class PadCanvasUIView: UIView {
    var settings: PadSettings!
    var client: PeerClient!
    var controller: PadCanvasController?
    var onTapDragChanged: ((Bool) -> Void)?

    private var padMode: PadMode = .pointer
    private var scribbleMode = false
    private var auxHeld = false
    private var lastTheme: CanvasTheme?
    private var lastSize: CGSize = .zero
    private var lastMetaSentSize: CGSize = .zero

    private let bgImageView = UIImageView()
    private let inkLayer = CAShapeLayer()
    private let scribbleLayer = CAShapeLayer()
    private let macRingLayer = CAShapeLayer()
    private let macCrossLayer = CAShapeLayer()
    private let macDotLayer = CAShapeLayer()
    private let touchDotLayer = CAShapeLayer()

    private let filterX = OneEuroFilter()
    private let filterY = OneEuroFilter()

    private var penDetected = false
    private var lastPointerType = "unknown"
    private var activeTouch: UITouch?
    private var activeTouchIsHover = true
    private var activeTouchIsPencil = false
    private var touchDownPos: CGPoint = .zero
    private var touchDownNorm: CGPoint = .zero
    private var touchDownTime: TimeInterval = 0
    private var touchMovedDist: CGFloat = 0

    private var pendingTapWork: DispatchWorkItem?
    private var lastTapUpTime: TimeInterval = 0
    private var lastTapPos: CGPoint = .zero
    private var tapDragEngaged = false

    private var lastRelPos: CGPoint?
    private var lastRelTime: TimeInterval?
    private var relRemX: Double = 0
    private var relRemY: Double = 0
    private var lastSentAbsRaw: CGPoint?
    private var lastSentAbsFiltered: CGPoint?
    private var lastMoveSendTime: TimeInterval = 0
    private var activeTouchNorm: CGPoint?

    // Ink storage (normalized)
    private struct InkStroke {
        var points: [CGPoint]
        var endedAt: TimeInterval?
    }
    private var strokes: [InkStroke] = []
    private var activeInkPath = UIBezierPath()
    private var fadeTimer: Timer?

    // Scribble storage (normalized)
    private var scribbleStrokes: [[CGPoint]] = []
    private var scribbleCurrent: [CGPoint]?
    private var scribbleCommitWork: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        clipsToBounds = true
        layer.cornerRadius = 14

        bgImageView.frame = bounds
        bgImageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        bgImageView.contentMode = .scaleToFill
        addSubview(bgImageView)

        inkLayer.fillColor = UIColor.clear.cgColor
        inkLayer.lineCap = .round
        inkLayer.lineJoin = .round
        inkLayer.lineWidth = 2.4
        layer.addSublayer(inkLayer)

        scribbleLayer.fillColor = UIColor.clear.cgColor
        scribbleLayer.lineCap = .round
        scribbleLayer.lineJoin = .round
        scribbleLayer.lineWidth = 3.2
        layer.addSublayer(scribbleLayer)

        macRingLayer.fillColor = UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.2).cgColor
        macRingLayer.strokeColor = UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 1.0).cgColor
        macRingLayer.lineWidth = 1.8
        layer.addSublayer(macRingLayer)

        macCrossLayer.fillColor = UIColor.clear.cgColor
        macCrossLayer.strokeColor = UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.95).cgColor
        macCrossLayer.lineWidth = 1.2
        layer.addSublayer(macCrossLayer)

        macDotLayer.fillColor = UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 1.0).cgColor
        layer.addSublayer(macDotLayer)

        touchDotLayer.fillColor = UIColor(white: 1.0, alpha: 0.35).cgColor
        layer.addSublayer(touchDotLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // Gesture tracking
    private var gestureTouches = Set<UITouch>()
    private var gestureStartPoints: [ObjectIdentifier: CGPoint] = [:]
    private var gestureMaxCount = 0
    private var gestureStartTime: TimeInterval = 0
    private var gestureMoved: CGFloat = 0
    private var lastTwoCenter: CGPoint?

    func syncState(padMode: PadMode, scribbleMode: Bool, auxHeld: Bool) {
        let modeChanged = (self.padMode != padMode) || (self.scribbleMode != scribbleMode) || (self.auxHeld != auxHeld)
        self.padMode = padMode
        self.scribbleMode = scribbleMode
        self.auxHeld = auxHeld

        applySmoothingPreset()
        let desiredScale = settings.batterySaver ? 1.0 : min(UIScreen.main.scale, 2.0)
        if contentScaleFactor != desiredScale {
            contentScaleFactor = desiredScale
        }

        if lastTheme != settings.theme || lastSize != bounds.size {
            rebuildBackground()
        }

        let inkColor = (settings.theme == .paperLight)
            ? UIColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 0.72)
            : UIColor(red: 0.49, green: 0.83, blue: 0.99, alpha: 0.72)
        inkLayer.strokeColor = inkColor.cgColor

        let scrColor = (settings.theme == .paperLight)
            ? UIColor(red: 0.12, green: 0.16, blue: 0.23, alpha: 0.95)
            : UIColor(red: 0.77, green: 0.71, blue: 0.99, alpha: 0.96)
        scribbleLayer.strokeColor = scrColor.cgColor

        if settings.ghostInk == .off {
            inkLayer.path = nil
        }

        if modeChanged {
            updateBorderAppearance()
            if scribbleMode {
                activeInkPath.removeAllPoints()
                inkLayer.path = nil
            }
        }
        renderCursorOverlay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 10, bounds.height > 10 else { return }
        if lastSize != bounds.size {
            rebuildBackground()
            redrawAllInk()
            redrawAllScribble()
            renderCursorOverlay()
            if lastMetaSentSize != bounds.size {
                lastMetaSentSize = bounds.size
                client?.updateMeta(
                    padW: Int(bounds.width.rounded()),
                    padH: Int(bounds.height.rounded()),
                    dpr: Double(contentScaleFactor),
                    pointerType: lastPointerType
                )
            }
        }
    }

    private func updateBorderAppearance() {
        let dragActive = !scribbleMode && padMode == .pointer && (auxHeld || tapDragEngaged)
        if scribbleMode && !auxHeld {
            layer.borderWidth = 2.2
            layer.borderColor = UIColor(red: 0.65, green: 0.55, blue: 0.98, alpha: 0.95).cgColor
        } else if dragActive {
            layer.borderWidth = 2.2
            layer.borderColor = UIColor(red: 0.20, green: 0.83, blue: 0.60, alpha: 0.92).cgColor
        } else if (scribbleMode && auxHeld) || effectiveHover() {
            layer.borderWidth = 1.8
            layer.borderColor = UIColor(red: 0.98, green: 0.75, blue: 0.14, alpha: 0.78).cgColor
        } else {
            layer.borderWidth = 1.5
            layer.borderColor = UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.45).cgColor
        }
    }

    private func effectiveHover() -> Bool {
        if scribbleMode { return true }
        if padMode == .pointer { return !(auxHeld || tapDragEngaged) }
        return auxHeld
    }

    private func effectiveMap() -> EffectiveMapping {
        return PadMath.effectiveMapping(setting: settings.mappingMode, padMode: padMode, scribbleMode: scribbleMode)
    }

    private func applySmoothingPreset() {
        switch settings.smoothing {
        case .off: break
        case .mild:
            filterX.setParams(minCutoff: 6.5, beta: 0.18, dCutoff: 5.0)
            filterY.setParams(minCutoff: 6.5, beta: 0.18, dCutoff: 5.0)
        case .strong:
            filterX.setParams(minCutoff: 2.8, beta: 0.08, dCutoff: 3.0)
            filterY.setParams(minCutoff: 2.8, beta: 0.08, dCutoff: 3.0)
        }
    }

    // MARK: - Background Cache

    private func rebuildBackground() {
        lastSize = bounds.size
        lastTheme = settings.theme
        guard bounds.width > 10, bounds.height > 10 else { return }

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = settings.batterySaver ? 1.0 : min(UIScreen.main.scale, 2.0)
        let renderer = UIGraphicsImageRenderer(size: bounds.size, format: fmt)
        bgImageView.image = renderer.image { ctx in
            let w = bounds.width
            let h = bounds.height
            let cg = ctx.cgContext

            switch settings.theme {
            case .paperLight:
                UIColor(red: 0.97, green: 0.96, blue: 0.93, alpha: 1).setFill()
                cg.fill(bounds)
                let step = max(28, (h / 16).rounded())
                cg.setStrokeColor(UIColor(red: 0.28, green: 0.33, blue: 0.41, alpha: 0.18).cgColor)
                cg.setLineWidth(1)
                var y = step
                while y < h {
                    cg.move(to: CGPoint(x: 0, y: y))
                    cg.addLine(to: CGPoint(x: w, y: y))
                    y += step
                }
                cg.strokePath()
                cg.setStrokeColor(UIColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 0.18).cgColor)
                cg.move(to: CGPoint(x: w - 42, y: 0))
                cg.addLine(to: CGPoint(x: w - 42, y: h))
                cg.strokePath()

            case .ruledDark:
                UIColor(red: 0.09, green: 0.10, blue: 0.14, alpha: 1).setFill()
                cg.fill(bounds)
                let step = max(30, (h / 16).rounded())
                cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.06).cgColor)
                cg.setLineWidth(1)
                var y = step
                while y < h {
                    cg.move(to: CGPoint(x: 0, y: y))
                    cg.addLine(to: CGPoint(x: w, y: y))
                    y += step
                }
                cg.strokePath()
                cg.setStrokeColor(UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.12).cgColor)
                cg.setLineDash(phase: 0, lengths: [6, 6])
                cg.move(to: CGPoint(x: 0, y: h / 2))
                cg.addLine(to: CGPoint(x: w, y: h / 2))
                cg.move(to: CGPoint(x: w / 2, y: 0))
                cg.addLine(to: CGPoint(x: w / 2, y: h))
                cg.strokePath()

            case .gridDark:
                UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1).setFill()
                cg.fill(bounds)
                cg.setFillColor(UIColor(white: 1.0, alpha: 0.14).cgColor)
                let step: CGFloat = 28
                var y = step
                while y < h {
                    var x = step
                    while x < w {
                        cg.fillEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                        x += step
                    }
                    y += step
                }

            case .black:
                UIColor(red: 0.04, green: 0.04, blue: 0.06, alpha: 1).setFill()
                cg.fill(bounds)
            }
        }
    }

    // MARK: - Live Mac Cursor Overlay

    func renderCursorOverlay() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if scribbleMode && !auxHeld {
            macRingLayer.isHidden = true
            macCrossLayer.isHidden = true
            macDotLayer.isHidden = true
            touchDotLayer.isHidden = true
            CATransaction.commit()
            return
        }

        let eff = effectiveMap()
        let isRel = eff == .relative
        let isDragging = !scribbleMode && padMode == .pointer && (auxHeld || tapDragEngaged)
        let w = max(1, Double(bounds.width))
        let h = max(1, Double(bounds.height))

        if settings.showMacCursor && client.macCursor.visible {
            let mapped = PadMath.macToPadNormalized(
                nx: client.macCursor.nx,
                ny: client.macCursor.ny,
                effective: eff,
                areaScalePercent: Double(settings.areaScale),
                offsetX: settings.offsetX,
                offsetY: settings.offsetY,
                macRegionW: Double(client.macRegionW),
                macRegionH: Double(client.macRegionH)
            )
            let mx = CGFloat(mapped.nx * w)
            let my = CGFloat(mapped.ny * h)
            let outside = !client.macCursor.inRegion || !mapped.inPad

            let ringColor: UIColor = outside
                ? UIColor(red: 0.98, green: 0.75, blue: 0.14, alpha: 1)
                : (isDragging && isRel
                    ? UIColor(red: 0.20, green: 0.83, blue: 0.60, alpha: 1)
                    : UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 1))

            let radius: CGFloat = outside ? 10 : ((activeTouchNorm != nil && isRel) ? 12 : 9.5)
            macRingLayer.isHidden = false
            macRingLayer.strokeColor = ringColor.cgColor
            macRingLayer.fillColor = ringColor.withAlphaComponent(0.22).cgColor
            macRingLayer.lineDashPattern = outside ? [4, 3] : nil
            macRingLayer.path = UIBezierPath(
                ovalIn: CGRect(x: mx - radius, y: my - radius, width: radius * 2, height: radius * 2)
            ).cgPath

            macDotLayer.isHidden = false
            macDotLayer.fillColor = ringColor.cgColor
            macDotLayer.path = UIBezierPath(ovalIn: CGRect(x: mx - 2.7, y: my - 2.7, width: 5.4, height: 5.4)).cgPath

            if outside {
                macCrossLayer.isHidden = true
            } else {
                let cross = UIBezierPath()
                cross.move(to: CGPoint(x: mx - 15, y: my)); cross.addLine(to: CGPoint(x: mx - 10, y: my))
                cross.move(to: CGPoint(x: mx + 10, y: my)); cross.addLine(to: CGPoint(x: mx + 15, y: my))
                cross.move(to: CGPoint(x: mx, y: my - 15)); cross.addLine(to: CGPoint(x: mx, y: my - 10))
                cross.move(to: CGPoint(x: mx, y: my + 10)); cross.addLine(to: CGPoint(x: mx, y: my + 15))
                macCrossLayer.isHidden = false
                macCrossLayer.strokeColor = ringColor.cgColor
                macCrossLayer.path = cross.cgPath
            }
        } else {
            macRingLayer.isHidden = true
            macCrossLayer.isHidden = true
            macDotLayer.isHidden = true
        }

        if let pt = activeTouchNorm {
            let tx = pt.x * bounds.width
            let ty = pt.y * bounds.height
            let r: CGFloat = isRel ? 4.2 : (activeTouchIsHover ? 10.5 : 4.8)
            touchDotLayer.isHidden = false
            if isRel {
                touchDotLayer.fillColor = (isDragging ? UIColor(red: 0.20, green: 0.83, blue: 0.60, alpha: 0.45) : UIColor(white: 1, alpha: 0.30)).cgColor
                touchDotLayer.strokeColor = UIColor.clear.cgColor
                touchDotLayer.lineWidth = 0
            } else if activeTouchIsHover {
                touchDotLayer.fillColor = UIColor.clear.cgColor
                touchDotLayer.strokeColor = UIColor(red: 0.98, green: 0.75, blue: 0.14, alpha: 0.95).cgColor
                touchDotLayer.lineWidth = 1.6
            } else {
                touchDotLayer.fillColor = (isDragging ? UIColor(red: 0.20, green: 0.83, blue: 0.60, alpha: 0.72) : UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.55)).cgColor
                touchDotLayer.strokeColor = UIColor.clear.cgColor
                touchDotLayer.lineWidth = 0
            }
            touchDotLayer.path = UIBezierPath(ovalIn: CGRect(x: tx - r, y: ty - r, width: r * 2, height: r * 2)).cgPath
        } else {
            touchDotLayer.isHidden = true
        }

        CATransaction.commit()
    }

    // MARK: - Ink & Scribble Drawing

    func clearInk() {
        strokes.removeAll()
        activeInkPath.removeAllPoints()
        inkLayer.path = nil
        fadeTimer?.invalidate()
        fadeTimer = nil
    }

    private func redrawAllInk() {
        guard settings.ghostInk != .off else {
            inkLayer.path = nil
            return
        }
        let path = UIBezierPath()
        let w = bounds.width
        let h = bounds.height
        for stroke in strokes where !stroke.points.isEmpty {
            let first = CGPoint(x: stroke.points[0].x * w, y: stroke.points[0].y * h)
            if stroke.points.count == 1 {
                path.append(UIBezierPath(ovalIn: CGRect(x: first.x - 1.2, y: first.y - 1.2, width: 2.4, height: 2.4)))
            } else {
                path.move(to: first)
                for p in stroke.points.dropFirst() {
                    path.addLine(to: CGPoint(x: p.x * w, y: p.y * h))
                }
            }
        }
        activeInkPath = path
        inkLayer.path = path.cgPath
    }

    private func scheduleFadeCleanupIfNeeded() {
        guard settings.ghostInk == .fade else { return }
        if fadeTimer == nil {
            fadeTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                self.strokes.removeAll { s in
                    guard let end = s.endedAt else { return false }
                    return (now - end) >= 5.0
                }
                self.redrawAllInk()
                if self.strokes.isEmpty {
                    self.fadeTimer?.invalidate()
                    self.fadeTimer = nil
                }
            }
        }
    }

    func clearScribble() {
        cancelScribbleCommit()
        scribbleStrokes.removeAll()
        scribbleCurrent = nil
        scribbleLayer.path = nil
        client?.clearScribbleResult()
    }

    private func redrawAllScribble() {
        let path = UIBezierPath()
        let w = bounds.width
        let h = bounds.height
        let all = scribbleStrokes + (scribbleCurrent.map { [$0] } ?? [])
        for stroke in all where !stroke.isEmpty {
            let first = CGPoint(x: stroke[0].x * w, y: stroke[0].y * h)
            if stroke.count == 1 {
                path.append(UIBezierPath(ovalIn: CGRect(x: first.x - 2.4, y: first.y - 2.4, width: 4.8, height: 4.8)))
            } else {
                path.move(to: first)
                for p in stroke.dropFirst() {
                    path.addLine(to: CGPoint(x: p.x * w, y: p.y * h))
                }
            }
        }
        scribbleLayer.path = path.cgPath
    }

    private func cancelScribbleCommit() {
        scribbleCommitWork?.cancel()
        scribbleCommitWork = nil
        controller?.onScribbleCountdown?(0)
    }

    private func startScribbleCountdown(seconds: TimeInterval = 0.6) {
        cancelScribbleCommit()
        controller?.onScribbleCountdown?(seconds)
        let work = DispatchWorkItem { [weak self] in
            self?.commitScribble()
        }
        scribbleCommitWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func commitScribble() {
        cancelScribbleCommit()
        guard !scribbleStrokes.isEmpty else { return }
        if let msg = PadMath.encodeScribbleCommit(
            script: settings.scribbleScript,
            padW: Int(bounds.width.rounded()),
            padH: Int(bounds.height.rounded()),
            autoSpace: settings.scribbleAutoSpace,
            strokes: scribbleStrokes
        ) {
            client?.send(msg)
            client?.setScribbleStatus(settings.s("Recognizing...", "در حال تشخیص..."))
        }
        scribbleStrokes.removeAll()
        scribbleCurrent = nil
        scribbleLayer.path = nil
    }

    // MARK: - Helpers

    private func isTouchAllowed(_ touch: UITouch) -> Bool {
        let isPencil = (touch.type == .pencil)
        switch settings.inputMode {
        case .pen: return isPencil
        case .all: return true
        case .auto:
            if isPencil {
                if !penDetected {
                    penDetected = true
                    controller?.onPenDetectedChanged?(true)
                    controller?.onHudMessage?(settings.s("Pen-only mode enabled", "حالت فقط قلم فعال شد"), 2.0)
                }
                return true
            }
            return !penDetected
        }
    }

    private func normPoint(for point: CGPoint) -> CGPoint {
        return CGPoint(
            x: PadMath.clamp01(Double(point.x / max(1, bounds.width))),
            y: PadMath.clamp01(Double(point.y / max(1, bounds.height)))
        )
    }

    private func filterNorm(_ raw: CGPoint, tsMs: Double) -> CGPoint {
        guard settings.smoothing != .off else { return raw }
        let w = max(1.0, Double(bounds.width))
        let h = max(1.0, Double(bounds.height))
        let fx = filterX.filter(Double(raw.x) * w, timestampMs: tsMs) / w
        let fy = filterY.filter(Double(raw.y) * h, timestampMs: tsMs) / h
        return CGPoint(x: PadMath.clamp01(fx), y: PadMath.clamp01(fy))
    }

    private func sendSingleClick(normPt: CGPoint, rawPt: CGPoint, tsMs: Double) {
        if effectiveMap() == .relative {
            client?.send("rd|\(String(format: "%.1f", tsMs))\nru|\(String(format: "%.1f", tsMs))")
        } else {
            let mapped = PadMath.applyAreaScaleAndOffset(
                nx: Double(normPt.x),
                ny: Double(normPt.y),
                areaScalePercent: Double(settings.areaScale),
                offsetX: settings.offsetX,
                offsetY: settings.offsetY,
                macRegionW: Double(client.macRegionW),
                macRegionH: Double(client.macRegionH)
            )
            let mStr = "\(PadMath.fmt4(mapped.nx))|\(PadMath.fmt4(mapped.ny))"
            let rStr = "\(PadMath.fmt4(Double(rawPt.x)))|\(PadMath.fmt4(Double(rawPt.y)))"
            client?.send("d|\(mStr)|0.5|\(rStr)|\(String(format: "%.1f", tsMs))\nu|\(mStr)|\(rStr)|\(String(format: "%.1f", tsMs))")
        }
    }

    private func cancelPendingTap() {
        pendingTapWork?.cancel()
        pendingTapWork = nil
    }

    // MARK: - Touch Events (120 Hz ProMotion Coalesced)

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let isPencil = (touch.type == .pencil)
            let pType = isPencil ? "pen" : "touch"
            if pType != lastPointerType {
                lastPointerType = pType
                client?.updateMeta(
                    padW: Int(bounds.width.rounded()),
                    padH: Int(bounds.height.rounded()),
                    dpr: Double(contentScaleFactor),
                    pointerType: pType
                )
            }

            // Preempt stray finger touch if Apple Pencil arrives
            if isPencil, let existing = activeTouch, !activeTouchIsPencil, existing !== touch {
                if effectiveMap() == .relative {
                    client?.send("ru|\(String(format: "%.1f", touch.timestamp * 1000.0))")
                }
                activeTouch = nil
                tapDragEngaged = false
                onTapDragChanged?(false)
                lastRelPos = nil
                relRemX = 0; relRemY = 0
                gestureTouches.removeAll()
            }

            let allowed = isTouchAllowed(touch)
            if !allowed && !isPencil {
                if activeTouch == nil { handleGestureBegan(touch) }
                continue
            }

            // Two-finger gesture preemption if first touch barely moved
            if !isPencil, let existing = activeTouch, existing !== touch {
                if touchMovedDist < 10 && (touch.timestamp - touchDownTime) < 0.16 {
                    if !activeTouchIsHover, effectiveMap() == .relative {
                        client?.send("ru|\(String(format: "%.1f", touch.timestamp * 1000.0))")
                    }
                    activeTouch = nil
                    tapDragEngaged = false
                    onTapDragChanged?(false)
                    lastRelPos = nil
                    relRemX = 0; relRemY = 0
                    handleGestureBegan(touch)
                }
                continue
            }

            guard activeTouch == nil else { continue }

            let loc = touch.preciseLocation(in: self)
            let raw = normPoint(for: loc)
            let tsMs = touch.timestamp * 1000.0

            // Scribble capture
            if scribbleMode && !auxHeld {
                cancelScribbleCommit()
                activeTouch = touch
                activeTouchIsPencil = isPencil
                scribbleCurrent = [raw]
                redrawAllScribble()
                continue
            }

            // Double-tap-and-drag check in Cursor mode
            tapDragEngaged = false
            if padMode == .pointer && !auxHeld && (touch.timestamp - lastTapUpTime) < 0.32 {
                let d = hypot(loc.x - lastTapPos.x, loc.y - lastTapPos.y)
                if d <= 36 {
                    cancelPendingTap()
                    tapDragEngaged = true
                    onTapDragChanged?(true)
                    controller?.onHudMessage?(settings.s("✏️ Select / Drag active", "✏️ حالت انتخاب / کشیدن فعال"), 0)
                }
            }

            activeTouch = touch
            activeTouchIsPencil = isPencil
            activeTouchIsHover = effectiveHover()
            touchDownPos = loc
            touchDownNorm = raw
            touchDownTime = touch.timestamp
            touchMovedDist = 0

            filterX.reset()
            filterY.reset()
            let smoothed = filterNorm(raw, tsMs: tsMs)
            activeTouchNorm = smoothed
            lastRelPos = loc
            lastRelTime = touch.timestamp
            relRemX = 0; relRemY = 0
            lastSentAbsRaw = raw
            lastSentAbsFiltered = smoothed
            updateBorderAppearance()

            if effectiveMap() == .relative {
                if !activeTouchIsHover {
                    client?.send("rd|\(String(format: "%.1f", tsMs))")
                    if settings.ghostInk != .off {
                        strokes.append(InkStroke(points: [smoothed], endedAt: nil))
                        if strokes.count > 260 { strokes.removeFirst() }
                        redrawAllInk()
                    }
                }
            } else {
                let mapped = PadMath.applyAreaScaleAndOffset(
                    nx: Double(smoothed.x),
                    ny: Double(smoothed.y),
                    areaScalePercent: Double(settings.areaScale),
                    offsetX: settings.offsetX,
                    offsetY: settings.offsetY,
                    macRegionW: Double(client.macRegionW),
                    macRegionH: Double(client.macRegionH)
                )
                let mStr = "\(PadMath.fmt4(mapped.nx))|\(PadMath.fmt4(mapped.ny))"
                let rStr = "\(PadMath.fmt4(Double(raw.x)))|\(PadMath.fmt4(Double(raw.y)))"
                if activeTouchIsHover {
                    client?.send("h|\(mStr)|\(rStr)|\(String(format: "%.1f", tsMs))")
                } else {
                    let p = touch.type == .pencil && touch.maximumPossibleForce > 0
                        ? max(0.05, min(1.0, Double(touch.force / touch.maximumPossibleForce)))
                        : 0.5
                    client?.send("d|\(mStr)|\(String(format: "%.3f", p))|\(rStr)|\(String(format: "%.1f", tsMs))")
                    if settings.ghostInk != .off {
                        strokes.append(InkStroke(points: [smoothed], endedAt: nil))
                        if strokes.count > 260 { strokes.removeFirst() }
                        redrawAllInk()
                    }
                }
            }
            renderCursorOverlay()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        var movedGesture = false
        for touch in touches where gestureTouches.contains(touch) {
            handleGestureMoved(touch)
            movedGesture = true
        }
        if movedGesture { return }

        guard let active = activeTouch, touches.contains(active) else { return }
        let coalesced = event?.coalescedTouches(for: active) ?? [active]

        if scribbleMode && !auxHeld, scribbleCurrent != nil {
            for ct in coalesced {
                let raw = normPoint(for: ct.preciseLocation(in: self))
                if let last = scribbleCurrent?.last {
                    let dist = hypot((raw.x - last.x) * bounds.width, (raw.y - last.y) * bounds.height)
                    if dist >= 2.2 {
                        scribbleCurrent?.append(raw)
                    }
                }
            }
            redrawAllScribble()
            return
        }

        let now = active.timestamp
        if settings.batterySaver && (now - lastMoveSendTime) < 0.015 { return }
        lastMoveSendTime = now

        let list: [UITouch] = (activeTouchIsHover && effectiveMap() == .absolute)
            ? [coalesced.last ?? active]
            : coalesced

        var batch: [String] = []
        var lastSmoothed: CGPoint?
        var appendedInk = false

        for ct in list {
            let loc = ct.preciseLocation(in: self)
            let raw = normPoint(for: loc)
            let tsMs = ct.timestamp * 1000.0
            let smoothed = filterNorm(raw, tsMs: tsMs)
            lastSmoothed = smoothed
            touchMovedDist = max(touchMovedDist, hypot(loc.x - touchDownPos.x, loc.y - touchDownPos.y))

            if effectiveMap() == .relative {
                if let prev = lastRelPos {
                    let rawDx = Double(loc.x - prev.x)
                    let rawDy = Double(loc.y - prev.y)
                    var accel = 1.0
                    if settings.relativeSmartAccel, let prevT = lastRelTime {
                        let dt = max(0.002, ct.timestamp - prevT)
                        let pxPerSec = hypot(rawDx, rawDy) / dt
                        if pxPerSec > 600 {
                            accel = min(1.45, 1.0 + (pxPerSec - 600.0) / 1800.0)
                        }
                    }
                    let ratioX = Double(client.macRegionW) / max(1.0, Double(bounds.width))
                    let ratioY = Double(client.macRegionH) / max(1.0, Double(bounds.height))
                    relRemX += rawDx * settings.relativeSpeed * accel * ratioX
                    relRemY += rawDy * settings.relativeSpeed * accel * ratioY
                    let sendDx = (relRemX * 100.0).rounded() / 100.0
                    let sendDy = (relRemY * 100.0).rounded() / 100.0
                    if abs(sendDx) >= 0.1 || abs(sendDy) >= 0.1 {
                        relRemX -= sendDx
                        relRemY -= sendDy
                        let op = activeTouchIsHover ? "rh" : "rm"
                        batch.append("\(op)|\(String(format: "%.2f", sendDx))|\(String(format: "%.2f", sendDy))|\(String(format: "%.1f", tsMs))")
                    }
                }
                lastRelPos = loc
                lastRelTime = ct.timestamp
                if !activeTouchIsHover && settings.ghostInk != .off && !strokes.isEmpty {
                    strokes[strokes.count - 1].points.append(smoothed)
                    appendedInk = true
                }
            } else {
                lastSentAbsRaw = raw
                lastSentAbsFiltered = smoothed
                let mapped = PadMath.applyAreaScaleAndOffset(
                    nx: Double(smoothed.x),
                    ny: Double(smoothed.y),
                    areaScalePercent: Double(settings.areaScale),
                    offsetX: settings.offsetX,
                    offsetY: settings.offsetY,
                    macRegionW: Double(client.macRegionW),
                    macRegionH: Double(client.macRegionH)
                )
                let mStr = "\(PadMath.fmt4(mapped.nx))|\(PadMath.fmt4(mapped.ny))"
                let rStr = "\(PadMath.fmt4(Double(raw.x)))|\(PadMath.fmt4(Double(raw.y)))"
                if activeTouchIsHover {
                    batch.append("h|\(mStr)|\(rStr)|\(String(format: "%.1f", tsMs))")
                } else {
                    let p = ct.type == .pencil && ct.maximumPossibleForce > 0
                        ? max(0.05, min(1.0, Double(ct.force / ct.maximumPossibleForce)))
                        : 0.5
                    batch.append("m|\(mStr)|\(String(format: "%.3f", p))|\(rStr)|\(String(format: "%.1f", tsMs))")
                    if settings.ghostInk != .off && !strokes.isEmpty {
                        strokes[strokes.count - 1].points.append(smoothed)
                        appendedInk = true
                    }
                }
            }
        }

        if !batch.isEmpty {
            client?.send(batch.joined(separator: "\n"))
        }
        if let pt = lastSmoothed {
            activeTouchNorm = pt
            renderCursorOverlay()
        }
        if appendedInk {
            redrawAllInk()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouches(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouches(touches)
    }

    private func finishTouches(_ touches: Set<UITouch>) {
        for touch in touches where gestureTouches.contains(touch) {
            handleGestureEnded(touch)
        }
        guard let active = activeTouch, touches.contains(active) else { return }

        if scribbleMode && !auxHeld, let cur = scribbleCurrent {
            if !cur.isEmpty {
                scribbleStrokes.append(cur)
            }
            scribbleCurrent = nil
            activeTouch = nil
            redrawAllScribble()
            if settings.scribbleAutoCommit {
                startScribbleCountdown(seconds: 0.6)
            }
            return
        }

        let loc = active.preciseLocation(in: self)
        let raw = normPoint(for: loc)
        let tsMs = active.timestamp * 1000.0
        let elapsed = active.timestamp - touchDownTime
        let wasTapDrag = tapDragEngaged

        if activeTouchIsHover {
            if scribbleMode && auxHeld && elapsed < 0.22 && touchMovedDist < 12 {
                sendSingleClick(normPt: raw, rawPt: raw, tsMs: tsMs)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { [weak self] in
                    self?.client?.send("focus_check")
                }
            } else if padMode == .pointer && !auxHeld && elapsed < 0.20 && touchMovedDist < 10 {
                lastTapUpTime = active.timestamp
                lastTapPos = loc
                cancelPendingTap()
                let work = DispatchWorkItem { [weak self] in
                    self?.pendingTapWork = nil
                    self?.sendSingleClick(normPt: raw, rawPt: raw, tsMs: tsMs)
                }
                pendingTapWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.175, execute: work)
            }
        } else {
            if effectiveMap() == .relative {
                client?.send("ru|\(String(format: "%.1f", tsMs))")
                if wasTapDrag && elapsed < 0.20 && touchMovedDist < 8 {
                    sendSingleClick(normPt: raw, rawPt: raw, tsMs: tsMs + 1.0)
                }
            } else {
                let relRaw = lastSentAbsRaw ?? raw
                let relPt = lastSentAbsFiltered ?? relRaw
                let mapped = PadMath.applyAreaScaleAndOffset(
                    nx: Double(relPt.x),
                    ny: Double(relPt.y),
                    areaScalePercent: Double(settings.areaScale),
                    offsetX: settings.offsetX,
                    offsetY: settings.offsetY,
                    macRegionW: Double(client.macRegionW),
                    macRegionH: Double(client.macRegionH)
                )
                client?.send("u|\(PadMath.fmt4(mapped.nx))|\(PadMath.fmt4(mapped.ny))|\(PadMath.fmt4(Double(relRaw.x)))|\(PadMath.fmt4(Double(relRaw.y)))|\(String(format: "%.1f", tsMs))")
                if wasTapDrag && elapsed < 0.20 && touchMovedDist < 8 {
                    sendSingleClick(normPt: relPt, rawPt: relRaw, tsMs: tsMs + 1.0)
                }
            }
            if !strokes.isEmpty && strokes[strokes.count - 1].endedAt == nil {
                strokes[strokes.count - 1].endedAt = ProcessInfo.processInfo.systemUptime
                scheduleFadeCleanupIfNeeded()
            }
        }

        if wasTapDrag {
            tapDragEngaged = false
            onTapDragChanged?(false)
            lastTapUpTime = 0
        }

        activeTouch = nil
        activeTouchNorm = nil
        activeTouchIsHover = effectiveHover()
        lastRelPos = nil
        lastRelTime = nil
        relRemX = 0; relRemY = 0
        lastSentAbsRaw = nil
        lastSentAbsFiltered = nil
        updateBorderAppearance()
        renderCursorOverlay()
    }

    // MARK: - Multi-Finger Gestures

    private func handleGestureBegan(_ touch: UITouch) {
        if gestureTouches.isEmpty {
            gestureMaxCount = 0
            gestureStartTime = touch.timestamp
            gestureMoved = 0
            gestureStartPoints.removeAll()
            lastTwoCenter = nil
        }
        gestureTouches.insert(touch)
        gestureStartPoints[ObjectIdentifier(touch)] = touch.location(in: self)
        gestureMaxCount = max(gestureMaxCount, gestureTouches.count)
        if gestureTouches.count == 2 {
            let pts = Array(gestureTouches).map { $0.location(in: self) }
            lastTwoCenter = CGPoint(x: (pts[0].x + pts[1].x) * 0.5, y: (pts[0].y + pts[1].y) * 0.5)
        }
    }

    private func handleGestureMoved(_ touch: UITouch) {
        let loc = touch.location(in: self)
        let start = gestureStartPoints[ObjectIdentifier(touch)] ?? loc
        gestureMoved = max(gestureMoved, hypot(loc.x - start.x, loc.y - start.y))
        if gestureTouches.count == 2, let prev = lastTwoCenter {
            let pts = Array(gestureTouches).map { $0.location(in: self) }
            let center = CGPoint(x: (pts[0].x + pts[1].x) * 0.5, y: (pts[0].y + pts[1].y) * 0.5)
            let dx = (center.x - prev.x) * 1.4
            let dy = (center.y - prev.y) * 1.4
            lastTwoCenter = center
            if abs(dx) > 0.4 || abs(dy) > 0.4 {
                client?.send("s|\(String(format: "%.1f", dx))|\(String(format: "%.1f", dy))")
            }
        }
    }

    private func handleGestureEnded(_ touch: UITouch) {
        gestureTouches.remove(touch)
        gestureStartPoints.removeValue(forKey: ObjectIdentifier(touch))
        if gestureTouches.isEmpty {
            let elapsed = touch.timestamp - gestureStartTime
            if gestureMaxCount == 2 && elapsed < 0.24 && gestureMoved < 14 {
                client?.send("cmd|undo")
                controller?.onHudMessage?("↩️ Undo", 0.7)
            } else if gestureMaxCount == 3 && elapsed < 0.28 && gestureMoved < 18 {
                client?.send("cmd|redo")
                controller?.onHudMessage?("↪️ Redo", 0.7)
            }
            gestureMaxCount = 0
            lastTwoCenter = nil
        }
    }
}
