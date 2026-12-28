import AppKit

// MARK: - Click-through Active Region Border

private final class RegionBorderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let insetRect = bounds.insetBy(dx: 2.5, dy: 2.5)
        let path = NSBezierPath(roundedRect: insetRect, xRadius: 10, yRadius: 10)
        path.lineWidth = 2.5
        let dash: [CGFloat] = [8, 6]
        path.setLineDash(dash, count: 2, phase: 0)

        NSColor(calibratedRed: 0.16, green: 0.72, blue: 1.0, alpha: 0.85).setStroke()
        path.stroke()

        // Crisp solid corner brackets
        let bracket = NSBezierPath()
        bracket.lineWidth = 4.0
        bracket.lineCapStyle = .round
        let len: CGFloat = min(26, min(insetRect.width, insetRect.height) * 0.18)

        let minX = insetRect.minX, maxX = insetRect.maxX
        let minY = insetRect.minY, maxY = insetRect.maxY

        // Bottom-left
        bracket.move(to: NSPoint(x: minX, y: minY + len))
        bracket.line(to: NSPoint(x: minX, y: minY))
        bracket.line(to: NSPoint(x: minX + len, y: minY))
        // Bottom-right
        bracket.move(to: NSPoint(x: maxX - len, y: minY))
        bracket.line(to: NSPoint(x: maxX, y: minY))
        bracket.line(to: NSPoint(x: maxX, y: minY + len))
        // Top-left
        bracket.move(to: NSPoint(x: minX, y: maxY - len))
        bracket.line(to: NSPoint(x: minX, y: maxY))
        bracket.line(to: NSPoint(x: minX + len, y: maxY))
        // Top-right
        bracket.move(to: NSPoint(x: maxX - len, y: maxY))
        bracket.line(to: NSPoint(x: maxX, y: maxY))
        bracket.line(to: NSPoint(x: maxX, y: maxY - len))

        NSColor(calibratedRed: 0.25, green: 0.85, blue: 1.0, alpha: 0.95).setStroke()
        bracket.stroke()
    }
}

final class RegionBorderWindow: NSWindow {
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isReleasedWhenClosed = false
        contentView = RegionBorderView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    }

    func update(cocoaRect: CGRect, visible: Bool) {
        let padded = cocoaRect.insetBy(dx: -4, dy: -4)
        setFrame(padded, display: true)
        contentView?.needsDisplay = true
        if visible {
            orderFrontRegardless()
        } else {
            orderOut(nil)
        }
    }
}

// MARK: - Interactive Region Selector Overlay

private final class RegionSelectionView: NSView {
    var onDragStart: ((NSPoint) -> Void)?
    var onDragUpdate: ((NSPoint) -> Void)?
    var onDragEnd: ((NSPoint) -> Void)?

    var selectionLocalRect: NSRect? {
        didSet { needsDisplay = true }
    }

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        // Dim background with clear hole inside selection rectangle
        let dimPath = NSBezierPath(rect: bounds)
        if let sel = selectionLocalRect, sel.width > 1, sel.height > 1 {
            dimPath.appendRect(sel)
            dimPath.windingRule = .evenOdd
        }
        NSColor(calibratedWhite: 0.0, alpha: 0.42).setFill()
        dimPath.fill()

        if let sel = selectionLocalRect, sel.width > 1, sel.height > 1 {
            let border = NSBezierPath(roundedRect: sel, xRadius: 6, yRadius: 6)
            border.lineWidth = 2.5
            NSColor(calibratedRed: 0.2, green: 0.78, blue: 1.0, alpha: 1.0).setStroke()
            border.stroke()

            let sizeText = "\(Int(sel.width.rounded())) × \(Int(sel.height.rounded()))"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            let attrStr = NSAttributedString(string: sizeText, attributes: attrs)
            let strSize = attrStr.size()
            let badgeRect = NSRect(
                x: sel.midX - (strSize.width + 16) / 2,
                y: min(sel.maxY + 8, bounds.maxY - 34),
                width: strSize.width + 16,
                height: strSize.height + 8
            )
            let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: 8, yRadius: 8)
            NSColor(calibratedWhite: 0.08, alpha: 0.85).setFill()
            badgePath.fill()
            attrStr.draw(at: NSPoint(x: badgeRect.minX + 8, y: badgeRect.minY + 4))
        }
    }

    private func screenPoint(from event: NSEvent) -> NSPoint {
        guard let window = self.window else { return event.locationInWindow }
        return window.convertPoint(toScreen: event.locationInWindow)
    }

    override func mouseDown(with event: NSEvent) {
        onDragStart?(screenPoint(from: event))
    }

    override func mouseDragged(with event: NSEvent) {
        onDragUpdate?(screenPoint(from: event))
    }

    override func mouseUp(with event: NSEvent) {
        onDragEnd?(screenPoint(from: event))
    }
}

final class RegionSelectorController {
    private var windows: [NSWindow] = []
    private var views: [RegionSelectionView] = []
    private var startScreenPoint: NSPoint?
    private var keyMonitor: Any?
    private var completion: ((CGRect?) -> Void)?

    func beginSelection(instruction: String = "Drag to select writing area — Esc to cancel", completion: @escaping (CGRect?) -> Void) {
        cancel()
        self.completion = completion

        for screen in NSScreen.screens {
            let win = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false,
                screen: screen
            )
            win.isOpaque = false
            win.backgroundColor = .clear
            win.level = .screenSaver
            win.ignoresMouseEvents = false
            win.hasShadow = false
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            win.isReleasedWhenClosed = false

            let view = RegionSelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.onDragStart = { [weak self] pt in self?.dragStart(at: pt) }
            view.onDragUpdate = { [weak self] pt in self?.dragUpdate(to: pt) }
            view.onDragEnd = { [weak self] pt in self?.dragEnd(at: pt) }

            // Instruction pill at top center of each screen
            let pillWidth: CGFloat = 390
            let pillHeight: CGFloat = 42
            let pill = NSView(frame: NSRect(
                x: (screen.frame.width - pillWidth) / 2,
                y: screen.frame.height - 86,
                width: pillWidth,
                height: pillHeight
            ))
            pill.wantsLayer = true
            pill.layer?.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.1, blue: 0.15, alpha: 0.92).cgColor
            pill.layer?.cornerRadius = 21
            pill.layer?.borderWidth = 1
            pill.layer?.borderColor = NSColor(calibratedRed: 0.25, green: 0.78, blue: 1.0, alpha: 0.6).cgColor

            let label = NSTextField(labelWithString: instruction)
            label.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
            label.textColor = .white
            label.alignment = .center
            label.frame = NSRect(x: 12, y: 10, width: pillWidth - 24, height: 22)
            pill.addSubview(label)
            view.addSubview(pill)

            win.contentView = view
            win.makeKeyAndOrderFront(nil)
            windows.append(win)
            views.append(view)
        }

        NSApp.activate(ignoringOtherApps: true)
        NSCursor.crosshair.push()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Esc
                self?.finish(with: nil)
                return nil
            }
            return event
        }
    }

    private func rectFromPoints(_ a: NSPoint, _ b: NSPoint) -> NSRect {
        let minX = min(a.x, b.x)
        let minY = min(a.y, b.y)
        return NSRect(x: minX, y: minY, width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    private func dragStart(at pt: NSPoint) {
        startScreenPoint = pt
        updateSelectionRect(rectFromPoints(pt, pt))
    }

    private func dragUpdate(to pt: NSPoint) {
        guard let start = startScreenPoint else { return }
        updateSelectionRect(rectFromPoints(start, pt))
    }

    private func dragEnd(at pt: NSPoint) {
        guard let start = startScreenPoint else {
            finish(with: nil)
            return
        }
        let selected = rectFromPoints(start, pt)
        if selected.width >= 120 && selected.height >= 120 {
            finish(with: selected)
        } else {
            finish(with: nil)
        }
    }

    private func updateSelectionRect(_ globalRect: NSRect) {
        for (idx, win) in windows.enumerated() {
            let local = win.convertFromScreen(globalRect)
            views[idx].selectionLocalRect = local
        }
    }

    private func finish(with rect: CGRect?) {
        let cb = completion
        completion = nil
        cleanup()
        cb?(rect)
    }

    func cancel() {
        completion = nil
        cleanup()
    }

    private func cleanup() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        if !windows.isEmpty {
            NSCursor.pop()
        }
        for win in windows {
            win.orderOut(nil)
            win.close()
        }
        windows.removeAll()
        views.removeAll()
        startScreenPoint = nil
    }
}
