import AppKit
import CoreImage

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var controlWindow: NSWindow!
    private var borderWindow: RegionBorderWindow!
    private var selectorController = RegionSelectorController()

    private var injector: InputInjector!
    private var server: PenPadServer!
    private var activityToken: NSObjectProtocol?
    private var trustTimer: Timer?

    private var interfaces: [NetworkInterfaceAddress] = []
    private var selectedIP: String = "127.0.0.1"
    private var currentCocoaRegion: CGRect = .zero
    private var isCustomRegion: Bool = false
    private var showBorder: Bool = false
    private var clientCount: Int = 0
    private var isPaused: Bool = false
    private var lastEventCount: Int = 0
    private var lastEventSummary: String = "—"

    // UI Controls
    private var statusDotView: NSView!
    private var statusLabel: NSTextField!
    private var telemetryLabel: NSTextField!
    private var accessLabel: NSTextField!
    private var trustBanner: NSView!
    private var qrImageView: NSImageView!
    private var urlField: NSTextField!
    private var ipPopup: NSPopUpButton!
    private var screenPopup: NSPopUpButton!
    private var regionInfoLabel: NSTextField!
    private var borderCheckbox: NSButton!
    private var pauseButton: NSButton!
    private var testFeedbackLabel: NSTextField!
    private var menuStatusItem: NSMenuItem!
    private var menuPauseItem: NSMenuItem!

    private let httpPort: UInt16 = 8765
    private let wsPort: UInt16 = 8766

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical],
            reason: "PenPad real-time stylus input"
        )

        borderWindow = RegionBorderWindow()

        let initialScreen = primaryCocoaScreen()
        currentCocoaRegion = initialScreen.frame
        let initialCG = InputInjector.cocoaRectToCGRect(currentCocoaRegion, primaryScreenHeight: primaryScreenHeight())

        injector = InputInjector(activeRegion: initialCG)
        injector.onTelemetryUpdate = { [weak self] count, summary in
            self?.updateTelemetryUI(count: count, summary: summary)
        }

        server = PenPadServer(httpPort: httpPort, wsPort: wsPort, injector: injector, initialRegion: initialCG)
        server.onClientCountChanged = { [weak self] count in
            self?.updateConnectionState(count: count)
        }
        server.onServerError = { [weak self] msg in
            self?.showErrorBanner(msg)
        }

        setupStatusItem()
        setupControlWindow()
        refreshInterfaces(force: true)
        refreshScreens()
        updateTrustUI()
        updateRegionUI()
        updateTelemetryUI(count: 0, summary: "—")

        server.start()

        // Prompt accessibility gently if not yet trusted
        if !InputInjector.isAccessibilityTrusted(prompt: false) {
            _ = InputInjector.isAccessibilityTrusted(prompt: true)
        }

        trustTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.updateTrustUI()
            self?.refreshInterfaces(force: false)
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        showControlWindow()
    }

    func applicationWillTerminate(_ notification: Notification) {
        trustTimer?.invalidate()
        server?.stop()
        if let token = activityToken {
            ProcessInfo.processInfo.endActivity(token)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showControlWindow()
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    // MARK: - Screen Helpers

    private func primaryCocoaScreen() -> NSScreen {
        return NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func primaryScreenHeight() -> CGFloat {
        return primaryCocoaScreen().frame.height
    }

    // MARK: - Menu Bar

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            if let img = NSImage(systemSymbolName: "pencil.tip", accessibilityDescription: "PenPad") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "PenPad"
            }
            button.toolTip = "PenPad — قلم نوری آیپد"
        }

        let menu = NSMenu()
        menuStatusItem = NSMenuItem(title: "در انتظار اتصال آیپد...", action: nil, keyEquivalent: "")
        menuStatusItem.isEnabled = false
        menu.addItem(menuStatusItem)
        menu.addItem(NSMenuItem.separator())

        menu.addItem(withTitle: "باز کردن پنجره PenPad", action: #selector(showControlWindow), keyEquivalent: "")
        menu.addItem(withTitle: "انتخاب کادر نوشتن روی مک", action: #selector(selectRegionClicked), keyEquivalent: "")
        menu.addItem(withTitle: "تست حرکت موس", action: #selector(testCursorClicked), keyEquivalent: "")
        menuPauseItem = NSMenuItem(title: "توقف موقت (Pause)", action: #selector(togglePauseClicked), keyEquivalent: "")
        menuPauseItem.target = self
        menu.addItem(menuPauseItem)

        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "ریستارت PenPad", action: #selector(restartClicked), keyEquivalent: "")
        menu.addItem(withTitle: "خروج از PenPad", action: #selector(quitClicked), keyEquivalent: "q")

        for item in menu.items where item.action != nil {
            item.target = self
        }
        statusItem.menu = menu
    }

    // MARK: - Control Window

    private func setupControlWindow() {
        let width: CGFloat = 390
        let height: CGFloat = 678
        controlWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        controlWindow.title = "PenPad — قلم نوری آیپد"
        controlWindow.delegate = self
        controlWindow.isReleasedWhenClosed = false
        controlWindow.appearance = NSAppearance(named: .darkAqua)
        controlWindow.backgroundColor = NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1.0)
        controlWindow.center()

        let root = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        controlWindow.contentView = root

        var y: CGFloat = 18

        // Header
        let titleLabel = NSTextField(labelWithString: "PenPad")
        titleLabel.font = NSFont.systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.frame = NSRect(x: 24, y: y, width: 160, height: 28)
        root.addSubview(titleLabel)

        let subtitleLabel = NSTextField(labelWithString: "تبدیل آیپد به قلم نوری مک")
        subtitleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        subtitleLabel.textColor = NSColor(white: 0.68, alpha: 1.0)
        subtitleLabel.frame = NSRect(x: 24, y: y + 27, width: 200, height: 18)
        root.addSubview(subtitleLabel)

        // Live status pill
        let statusPill = NSView(frame: NSRect(x: width - 170, y: y + 8, width: 146, height: 28))
        statusPill.wantsLayer = true
        statusPill.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.08).cgColor
        statusPill.layer?.cornerRadius = 14
        root.addSubview(statusPill)

        statusDotView = NSView(frame: NSRect(x: 11, y: 9, width: 10, height: 10))
        statusDotView.wantsLayer = true
        statusDotView.layer?.cornerRadius = 5
        statusDotView.layer?.backgroundColor = NSColor.systemOrange.cgColor
        statusPill.addSubview(statusDotView)

        statusLabel = NSTextField(labelWithString: "در انتظار آیپد")
        statusLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        statusLabel.textColor = .white
        statusLabel.alignment = .right
        statusLabel.frame = NSRect(x: 24, y: 6, width: 110, height: 17)
        statusPill.addSubview(statusLabel)

        y += 50

        // Live telemetry strip
        let telemetryBar = NSView(frame: NSRect(x: 20, y: y, width: width - 40, height: 26))
        telemetryBar.wantsLayer = true
        telemetryBar.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.05).cgColor
        telemetryBar.layer?.cornerRadius = 8
        root.addSubview(telemetryBar)

        telemetryLabel = NSTextField(labelWithString: "دریافتی از آیپد: 0 رویداد")
        telemetryLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        telemetryLabel.textColor = NSColor(white: 0.80, alpha: 1.0)
        telemetryLabel.alignment = .right
        telemetryLabel.frame = NSRect(x: 172, y: 5, width: width - 224, height: 16)
        telemetryBar.addSubview(telemetryLabel)

        accessLabel = NSTextField(labelWithString: "دسترسی موس: بررسی...")
        accessLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        accessLabel.textColor = NSColor.systemOrange
        accessLabel.alignment = .left
        accessLabel.frame = NSRect(x: 10, y: 5, width: 158, height: 16)
        telemetryBar.addSubview(accessLabel)

        y += 34

        // Accessibility warning banner
        trustBanner = NSView(frame: NSRect(x: 20, y: y, width: width - 40, height: 78))
        trustBanner.wantsLayer = true
        trustBanner.layer?.backgroundColor = NSColor(calibratedRed: 0.95, green: 0.55, blue: 0.12, alpha: 0.18).cgColor
        trustBanner.layer?.borderWidth = 1
        trustBanner.layer?.borderColor = NSColor(calibratedRed: 0.95, green: 0.62, blue: 0.18, alpha: 0.55).cgColor
        trustBanner.layer?.cornerRadius = 12
        root.addSubview(trustBanner)

        let trustText = NSTextField(wrappingLabelWithString: "دسترسی کنترل موس غیرفعال است. در Accessibility تیک PenPad را روشن کنید (یا بعد از آپدیت، مورد قبلی را با - حذف و دوباره اضافه کنید) و ریستارت بزنید.")
        trustText.font = NSFont.systemFont(ofSize: 10.8, weight: .medium)
        trustText.textColor = NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.62, alpha: 1.0)
        trustText.alignment = .right
        trustText.frame = NSRect(x: 118, y: 8, width: width - 168, height: 62)
        trustBanner.addSubview(trustText)

        let trustBtn = NSButton(title: "باز کردن تنظیمات", target: self, action: #selector(openAccessibilitySettings))
        trustBtn.bezelStyle = .rounded
        trustBtn.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        trustBtn.frame = NSRect(x: 8, y: 10, width: 102, height: 26)
        trustBanner.addSubview(trustBtn)

        let restartBannerBtn = NSButton(title: "ریستارت PenPad", target: self, action: #selector(restartClicked))
        restartBannerBtn.bezelStyle = .rounded
        restartBannerBtn.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        restartBannerBtn.frame = NSRect(x: 8, y: 40, width: 102, height: 26)
        trustBanner.addSubview(restartBannerBtn)

        y += 88

        // QR Card
        let qrCard = NSView(frame: NSRect(x: 20, y: y, width: width - 40, height: 266))
        qrCard.wantsLayer = true
        qrCard.layer?.backgroundColor = NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.20, alpha: 1.0).cgColor
        qrCard.layer?.cornerRadius = 14
        qrCard.layer?.borderWidth = 1
        qrCard.layer?.borderColor = NSColor(white: 1.0, alpha: 0.08).cgColor
        root.addSubview(qrCard)

        let qrHint = NSTextField(labelWithString: "دوربین آیپد را روی QR کد بگیرید (روی یک Wi-Fi)")
        qrHint.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        qrHint.textColor = NSColor(white: 0.82, alpha: 1.0)
        qrHint.alignment = .center
        qrHint.frame = NSRect(x: 12, y: 11, width: width - 64, height: 18)
        qrCard.addSubview(qrHint)

        let qrFrame = NSView(frame: NSRect(x: (width - 40 - 166) / 2, y: 34, width: 166, height: 166))
        qrFrame.wantsLayer = true
        qrFrame.layer?.backgroundColor = NSColor.white.cgColor
        qrFrame.layer?.cornerRadius = 10
        qrCard.addSubview(qrFrame)

        qrImageView = NSImageView(frame: NSRect(x: 8, y: 8, width: 150, height: 150))
        qrImageView.imageScaling = .scaleProportionallyUpOrDown
        qrFrame.addSubview(qrImageView)

        urlField = NSTextField(string: "http://127.0.0.1:\(httpPort)")
        urlField.isEditable = false
        urlField.isSelectable = true
        urlField.isBordered = false
        urlField.backgroundColor = NSColor(white: 0.0, alpha: 0.25)
        urlField.textColor = NSColor(calibratedRed: 0.45, green: 0.85, blue: 1.0, alpha: 1.0)
        urlField.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)
        urlField.alignment = .center
        urlField.wantsLayer = true
        urlField.layer?.cornerRadius = 6
        urlField.frame = NSRect(x: 16, y: 209, width: width - 134, height: 24)
        qrCard.addSubview(urlField)

        let copyBtn = NSButton(title: "کپی", target: self, action: #selector(copyURLClicked))
        copyBtn.bezelStyle = .rounded
        copyBtn.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        copyBtn.frame = NSRect(x: width - 110, y: 207, width: 54, height: 28)
        qrCard.addSubview(copyBtn)

        ipPopup = NSPopUpButton(frame: NSRect(x: 16, y: 237, width: width - 134, height: 22), pullsDown: false)
        ipPopup.font = NSFont.systemFont(ofSize: 11)
        ipPopup.target = self
        ipPopup.action = #selector(ipSelectionChanged)
        qrCard.addSubview(ipPopup)

        let refreshBtn = NSButton(title: "↻", target: self, action: #selector(refreshIPClicked))
        refreshBtn.bezelStyle = .rounded
        refreshBtn.frame = NSRect(x: width - 110, y: 235, width: 54, height: 24)
        refreshBtn.toolTip = "بروزرسانی IP"
        qrCard.addSubview(refreshBtn)

        y += 276

        // Region card
        let regionCard = NSView(frame: NSRect(x: 20, y: y, width: width - 40, height: 134))
        regionCard.wantsLayer = true
        regionCard.layer?.backgroundColor = NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.20, alpha: 1.0).cgColor
        regionCard.layer?.cornerRadius = 14
        regionCard.layer?.borderWidth = 1
        regionCard.layer?.borderColor = NSColor(white: 1.0, alpha: 0.08).cgColor
        root.addSubview(regionCard)

        let regionTitle = NSTextField(labelWithString: "محدوده نوشتن روی مک")
        regionTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        regionTitle.textColor = .white
        regionTitle.alignment = .right
        regionTitle.frame = NSRect(x: width - 200, y: 11, width: 144, height: 18)
        regionCard.addSubview(regionTitle)

        regionInfoLabel = NSTextField(labelWithString: "")
        regionInfoLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        regionInfoLabel.textColor = NSColor(white: 0.65, alpha: 1.0)
        regionInfoLabel.frame = NSRect(x: 16, y: 12, width: 170, height: 16)
        regionCard.addSubview(regionInfoLabel)

        screenPopup = NSPopUpButton(frame: NSRect(x: 14, y: 34, width: width - 68, height: 26), pullsDown: false)
        screenPopup.target = self
        screenPopup.action = #selector(screenSelectionChanged)
        regionCard.addSubview(screenPopup)

        let selectBtn = NSButton(title: "انتخاب کادر نوشتن روی مک", target: self, action: #selector(selectRegionClicked))
        selectBtn.bezelStyle = .rounded
        selectBtn.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        selectBtn.frame = NSRect(x: 14, y: 66, width: 210, height: 30)
        regionCard.addSubview(selectBtn)

        let fullBtn = NSButton(title: "تمام صفحه", target: self, action: #selector(fullScreenRegionClicked))
        fullBtn.bezelStyle = .rounded
        fullBtn.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        fullBtn.frame = NSRect(x: 232, y: 66, width: 104, height: 30)
        regionCard.addSubview(fullBtn)

        borderCheckbox = NSButton(checkboxWithTitle: "نمایش کادر راهنما روی صفحه مک", target: self, action: #selector(toggleBorderClicked))
        borderCheckbox.font = NSFont.systemFont(ofSize: 12)
        borderCheckbox.frame = NSRect(x: 18, y: 103, width: width - 76, height: 22)
        regionCard.addSubview(borderCheckbox)

        y += 144

        // Bottom controls
        let testBtn = NSButton(title: "تست حرکت موس", target: self, action: #selector(testCursorClicked))
        testBtn.bezelStyle = .rounded
        testBtn.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        testBtn.frame = NSRect(x: 20, y: y, width: 118, height: 32)
        root.addSubview(testBtn)

        pauseButton = NSButton(title: "توقف موقت", target: self, action: #selector(togglePauseClicked))
        pauseButton.bezelStyle = .rounded
        pauseButton.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        pauseButton.frame = NSRect(x: 144, y: y, width: 142, height: 32)
        root.addSubview(pauseButton)

        let quitBtn = NSButton(title: "خروج", target: self, action: #selector(quitClicked))
        quitBtn.bezelStyle = .rounded
        quitBtn.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        quitBtn.frame = NSRect(x: width - 96, y: y, width: 76, height: 32)
        root.addSubview(quitBtn)

        y += 38

        testFeedbackLabel = NSTextField(labelWithString: "")
        testFeedbackLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        testFeedbackLabel.textColor = NSColor(white: 0.72, alpha: 1.0)
        testFeedbackLabel.alignment = .center
        testFeedbackLabel.frame = NSRect(x: 20, y: y, width: width - 40, height: 18)
        root.addSubview(testFeedbackLabel)
    }

    // MARK: - Actions

    @objc private func showControlWindow() {
        controlWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openAccessibilitySettings() {
        _ = InputInjector.isAccessibilityTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func copyURLClicked() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(urlField.stringValue, forType: .string)
        testFeedbackLabel.textColor = NSColor.systemCyan
        testFeedbackLabel.stringValue = "آدرس کپی شد: \(urlField.stringValue)"
    }

    @objc private func refreshIPClicked() {
        refreshInterfaces(force: true)
    }

    @objc private func ipSelectionChanged() {
        let idx = ipPopup.indexOfSelectedItem
        if idx >= 0 && idx < interfaces.count {
            selectedIP = interfaces[idx].address
            updateQRAndURL()
        }
    }

    @objc private func screenSelectionChanged() {
        let idx = screenPopup.indexOfSelectedItem
        let screens = NSScreen.screens
        guard idx >= 0 && idx < screens.count else { return }
        isCustomRegion = false
        showBorder = false
        borderCheckbox.state = .off
        applyCocoaRegion(screens[idx].frame)
    }

    @objc private func fullScreenRegionClicked() {
        screenSelectionChanged()
    }

    @objc private func selectRegionClicked() {
        controlWindow.orderOut(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.selectorController.beginSelection { [weak self] selectedRect in
                guard let self = self else { return }
                if let rect = selectedRect {
                    self.isCustomRegion = true
                    self.showBorder = true
                    self.borderCheckbox.state = .on
                    self.applyCocoaRegion(rect)
                }
                self.showControlWindow()
            }
        }
    }

    @objc private func toggleBorderClicked() {
        showBorder = (borderCheckbox.state == .on)
        borderWindow.update(cocoaRect: currentCocoaRegion, visible: showBorder)
    }

    @objc private func testCursorClicked() {
        let trusted = injector.testCursorNudge()
        updateTrustUI()
        if trusted {
            testFeedbackLabel.textColor = NSColor.systemGreen
            testFeedbackLabel.stringValue = "تست ارسال شد — اگر موس تکان خورد یعنی دسترسی مک کامل است."
        } else {
            testFeedbackLabel.textColor = NSColor.systemOrange
            testFeedbackLabel.stringValue = "دسترسی Accessibility فعال نیست — تیک PenPad را روشن و ریستارت کنید."
        }
    }

    @objc private func togglePauseClicked() {
        isPaused.toggle()
        injector.isPaused = isPaused
        if isPaused {
            pauseButton.title = "ادامه نوشتن"
            menuPauseItem.title = "ادامه نوشتن (Resume)"
            statusDotView.layer?.backgroundColor = NSColor.systemYellow.cgColor
            statusLabel.stringValue = "متوقف شده"
        } else {
            pauseButton.title = "توقف موقت"
            menuPauseItem.title = "توقف موقت (Pause)"
            updateConnectionState(count: clientCount)
        }
    }

    @objc private func restartClicked() {
        let bundlePath = Bundle.main.bundlePath
        let escaped = bundlePath.replacingOccurrences(of: "'", with: "'\\''")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", "sleep 0.4; open '\(escaped)'"]
        try? proc.run()
        NSApp.terminate(nil)
    }

    @objc private func quitClicked() {
        NSApp.terminate(nil)
    }

    @objc private func screensDidChange() {
        refreshScreens()
        if !isCustomRegion {
            let screen = primaryCocoaScreen()
            applyCocoaRegion(screen.frame)
        }
    }

    // MARK: - State Updates

    private func applyCocoaRegion(_ cocoaRect: CGRect) {
        currentCocoaRegion = cocoaRect
        let cgRect = InputInjector.cocoaRectToCGRect(cocoaRect, primaryScreenHeight: primaryScreenHeight())
        injector.activeRegion = cgRect
        server.broadcastRegion(cgRect: cgRect)
        borderWindow.update(cocoaRect: cocoaRect, visible: showBorder)
        updateRegionUI()
    }

    private func updateRegionUI() {
        let w = Int(currentCocoaRegion.width.rounded())
        let h = Int(currentCocoaRegion.height.rounded())
        let mode = isCustomRegion ? "کادر انتخابی" : "تمام صفحه"
        regionInfoLabel.stringValue = "\(w)×\(h)  •  \(mode)"
    }

    private func refreshScreens() {
        screenPopup.removeAllItems()
        for (i, screen) in NSScreen.screens.enumerated() {
            let w = Int(screen.frame.width.rounded())
            let h = Int(screen.frame.height.rounded())
            let name = screen.localizedName
            screenPopup.addItem(withTitle: "نمایشگر \(i + 1): \(name) (\(w)×\(h))")
        }
    }

    private func refreshInterfaces(force: Bool) {
        let latest = NetworkUtils.localIPv4Addresses()
        if !force && latest == interfaces {
            return
        }
        interfaces = latest
        ipPopup.removeAllItems()
        if interfaces.isEmpty {
            selectedIP = "127.0.0.1"
            ipPopup.addItem(withTitle: "لوکال (127.0.0.1) — Wi-Fi وصل نیست")
        } else {
            for iface in interfaces {
                ipPopup.addItem(withTitle: "\(iface.name) — \(iface.address)")
            }
            if !interfaces.contains(where: { $0.address == selectedIP }) {
                selectedIP = interfaces[0].address
            }
            if let idx = interfaces.firstIndex(where: { $0.address == selectedIP }) {
                ipPopup.selectItem(at: idx)
            }
        }
        updateQRAndURL()
    }

    private func updateQRAndURL() {
        let url = "http://\(selectedIP):\(httpPort)"
        urlField.stringValue = url
        qrImageView.image = makeQRCode(for: url, size: 300)
    }

    private func makeQRCode(for text: String, size: CGFloat) -> NSImage? {
        guard let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }

        let extent = output.extent
        let scale = max(1.0, floor(size / extent.width))
        let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: nil)
        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else { return nil }

        let result = NSImage(size: NSSize(width: size, height: size))
        result.lockFocus()
        if let cgCtx = NSGraphicsContext.current?.cgContext {
            cgCtx.interpolationQuality = .none
            cgCtx.setFillColor(NSColor.white.cgColor)
            cgCtx.fill(CGRect(x: 0, y: 0, width: size, height: size))
            cgCtx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        result.unlockFocus()
        return result
    }

    private func updateTrustUI() {
        let trusted = InputInjector.isAccessibilityTrusted(prompt: false)
        trustBanner.isHidden = trusted
        if trusted {
            accessLabel.textColor = NSColor.systemGreen
            accessLabel.stringValue = "دسترسی موس: فعال ✓"
        } else {
            accessLabel.textColor = NSColor.systemOrange
            accessLabel.stringValue = "دسترسی موس: غیرفعال ✕"
        }
    }

    private func updateTelemetryUI(count: Int, summary: String) {
        lastEventCount = count
        lastEventSummary = summary
        if summary == "—" {
            telemetryLabel.stringValue = "دریافتی از آیپد: 0 رویداد"
        } else {
            telemetryLabel.stringValue = "دریافتی: \(count) رویداد (\(summary))"
        }
    }

    private func updateConnectionState(count: Int) {
        clientCount = count
        if isPaused { return }
        if count > 0 {
            statusDotView.layer?.backgroundColor = NSColor.systemGreen.cgColor
            statusLabel.stringValue = count == 1 ? "آیپد متصل است" : "\(count) دستگاه متصل"
            menuStatusItem.title = "متصل (\(count) دستگاه)"
        } else {
            statusDotView.layer?.backgroundColor = NSColor.systemOrange.cgColor
            statusLabel.stringValue = "در انتظار آیپد"
            menuStatusItem.title = "در انتظار اتصال آیپد..."
        }
    }

    private func showErrorBanner(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "خطای سرور PenPad"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "باشه")
        alert.runModal()
    }
}
