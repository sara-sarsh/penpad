import AppKit
import CoreImage
import Network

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
    private var idlePowerTimer: Timer?
    private var trustTimer: Timer?
    private var pathMonitor: NWPathMonitor?
    private let pathQueue = DispatchQueue(label: "com.sara.penpad.path", qos: .utility)

    private struct IPOption: Equatable {
        let host: String
        let isUSB: Bool
        let isBonjour: Bool
    }

    private var interfaces: [NetworkInterfaceAddress] = []
    private var ipOptions: [IPOption] = []
    private var selectedIP: String = "127.0.0.1"
    private var currentCocoaRegion: CGRect = .zero
    private var isCustomRegion: Bool = false
    private var showBorder: Bool = false
    private var clientCount: Int = 0
    private var isPaused: Bool = false
    private var lastEventCount: Int = 0
    private var lastEventSummary: String = "—"

    // UI Controls
    private var subtitleLabel: NSTextField!
    private var langButton: NSButton!
    private var statusDotView: NSView!
    private var statusLabel: NSTextField!
    private var telemetryLabel: NSTextField!
    private var accessLabel: NSTextField!
    private var trustBanner: NSView!
    private var trustText: NSTextField!
    private var trustBtn: NSButton!
    private var restartBannerBtn: NSButton!
    private var qrHint: NSTextField!
    private var qrImageView: NSImageView!
    private var urlField: NSTextField!
    private var copyBtn: NSButton!
    private var airdropBtn: NSButton!
    private var ipPopup: NSPopUpButton!
    private var refreshBtn: NSButton!
    private var regionTitle: NSTextField!
    private var screenPopup: NSPopUpButton!
    private var selectBtn: NSButton!
    private var fullBtn: NSButton!
    private var regionInfoLabel: NSTextField!
    private var borderCheckbox: NSButton!
    private var testBtn: NSButton!
    private var pauseButton: NSButton!
    private var quitBtn: NSButton!
    private var testFeedbackLabel: NSTextField!
    private var menuStatusItem: NSMenuItem!
    private var menuOpenItem: NSMenuItem!
    private var menuAirDropItem: NSMenuItem!
    private var menuRegionItem: NSMenuItem!
    private var menuTestItem: NSMenuItem!
    private var menuPauseItem: NSMenuItem!
    private var menuLangItem: NSMenuItem!
    private var menuRestartItem: NSMenuItem!
    private var menuQuitItem: NSMenuItem!

    private let httpPort: UInt16 = 8765
    private let wsPort: UInt16 = 8766

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        borderWindow = RegionBorderWindow()

        let initialScreen = primaryCocoaScreen()
        currentCocoaRegion = initialScreen.frame
        let initialCG = InputInjector.cocoaRectToCGRect(currentCocoaRegion, primaryScreenHeight: primaryScreenHeight())

        injector = InputInjector(activeRegion: initialCG)
        injector.onTelemetryUpdate = { [weak self] count, summary in
            self?.updateTelemetryUI(count: count, summary: summary)
        }
        injector.onInputActivity = { [weak self] in
            self?.activateHighPerfWindow()
        }

        server = PenPadServer(httpPort: httpPort, wsPort: wsPort, injector: injector, initialRegion: initialCG)
        server.onClientCountChanged = { [weak self] count in
            self?.updateConnectionState(count: count)
        }
        server.onServerError = { [weak self] msg in
            self?.showErrorBanner(msg)
        }
        server.onRequestFullScreenRegion = { [weak self] in
            self?.fullScreenRegionClicked()
        }

        setupStatusItem()
        setupControlWindow()
        refreshInterfaces(force: true)
        refreshScreens()
        updateTrustUI()
        updateRegionUI()
        updateTelemetryUI(count: 0, summary: "—")

        server.start()
        startNetworkMonitor()

        // Prompt accessibility gently if not yet trusted
        if !InputInjector.isAccessibilityTrusted(prompt: false) {
            _ = InputInjector.isAccessibilityTrusted(prompt: true)
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeAppDidChange),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        showControlWindow()
    }

    @objc private func activeAppDidChange() {
        if clientCount > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.server.broadcastFocusStatus()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopTrustTimer()
        releaseHighPerfWindow()
        pathMonitor?.cancel()
        pathMonitor = nil
        server?.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showControlWindow()
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        stopTrustTimer()
        sender.orderOut(nil)
        return false
    }

    // MARK: - Demand-Driven Power & Network Monitoring

    private func activateHighPerfWindow() {
        guard !isPaused && clientCount > 0 else { return }
        if activityToken == nil {
            activityToken = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .latencyCritical],
                reason: "PenPad active stylus input"
            )
            updateTelemetryUI(count: lastEventCount, summary: lastEventSummary)
        }
        idlePowerTimer?.invalidate()
        idlePowerTimer = Timer.scheduledTimer(withTimeInterval: 25.0, repeats: false) { [weak self] _ in
            self?.releaseHighPerfWindow()
        }
    }

    private func releaseHighPerfWindow() {
        idlePowerTimer?.invalidate()
        idlePowerTimer = nil
        if let token = activityToken {
            ProcessInfo.processInfo.endActivity(token)
            activityToken = nil
            updateTelemetryUI(count: lastEventCount, summary: lastEventSummary)
        }
    }

    private func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.refreshInterfaces(force: false)
            }
        }
        monitor.start(queue: pathQueue)
        pathMonitor = monitor
    }

    private func updateTrustTimerState() {
        let trusted = InputInjector.isAccessibilityTrusted(prompt: false)
        if !trusted && controlWindow.isVisible {
            if trustTimer == nil {
                trustTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
                    self?.updateTrustUI()
                }
            }
        } else {
            stopTrustTimer()
        }
    }

    private func stopTrustTimer() {
        trustTimer?.invalidate()
        trustTimer = nil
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
        menuStatusItem = NSMenuItem(title: L10n.menuWaiting, action: nil, keyEquivalent: "")
        menuStatusItem.isEnabled = false
        menu.addItem(menuStatusItem)
        menu.addItem(NSMenuItem.separator())

        menuOpenItem = NSMenuItem(title: L10n.menuOpenWindow, action: #selector(showControlWindow), keyEquivalent: "")
        menu.addItem(menuOpenItem)
        menuAirDropItem = NSMenuItem(title: L10n.menuAirDrop, action: #selector(airdropURLClicked), keyEquivalent: "")
        menu.addItem(menuAirDropItem)
        menuRegionItem = NSMenuItem(title: L10n.menuSelectRegion, action: #selector(selectRegionClicked), keyEquivalent: "")
        menu.addItem(menuRegionItem)
        menuTestItem = NSMenuItem(title: L10n.menuTestCursor, action: #selector(testCursorClicked), keyEquivalent: "")
        menu.addItem(menuTestItem)
        menuPauseItem = NSMenuItem(title: L10n.menuPause, action: #selector(togglePauseClicked), keyEquivalent: "")
        menu.addItem(menuPauseItem)

        menu.addItem(NSMenuItem.separator())
        menuLangItem = NSMenuItem(title: L10n.menuLangSwitch, action: #selector(toggleLanguageClicked), keyEquivalent: "")
        menu.addItem(menuLangItem)
        menuRestartItem = NSMenuItem(title: L10n.menuRestart, action: #selector(restartClicked), keyEquivalent: "")
        menu.addItem(menuRestartItem)
        menuQuitItem = NSMenuItem(title: L10n.menuQuit, action: #selector(quitClicked), keyEquivalent: "q")
        menu.addItem(menuQuitItem)

        for item in menu.items where item.action != nil {
            item.target = self
        }
        statusItem.menu = menu
    }

    // MARK: - Control Window

    private func setupControlWindow() {
        let width: CGFloat = 390
        let height: CGFloat = 716
        controlWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        controlWindow.title = L10n.windowTitle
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
        titleLabel.frame = NSRect(x: 24, y: y, width: 110, height: 28)
        root.addSubview(titleLabel)

        langButton = NSButton(title: L10n.langToggleButton, target: self, action: #selector(toggleLanguageClicked))
        langButton.bezelStyle = .rounded
        langButton.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        langButton.frame = NSRect(x: 116, y: y + 3, width: 58, height: 22)
        root.addSubview(langButton)

        subtitleLabel = NSTextField(labelWithString: L10n.subtitle)
        subtitleLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        subtitleLabel.textColor = NSColor(white: 0.68, alpha: 1.0)
        subtitleLabel.frame = NSRect(x: 24, y: y + 27, width: 210, height: 18)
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

        statusLabel = NSTextField(labelWithString: L10n.statusWaiting)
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

        telemetryLabel = NSTextField(labelWithString: L10n.telemetryEmpty)
        telemetryLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        telemetryLabel.textColor = NSColor(white: 0.80, alpha: 1.0)
        telemetryLabel.alignment = .right
        telemetryLabel.frame = NSRect(x: 172, y: 5, width: width - 224, height: 16)
        telemetryBar.addSubview(telemetryLabel)

        accessLabel = NSTextField(labelWithString: L10n.accessInactive)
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

        trustText = NSTextField(wrappingLabelWithString: L10n.trustBannerText)
        trustText.font = NSFont.systemFont(ofSize: 10.6, weight: .medium)
        trustText.textColor = NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.62, alpha: 1.0)
        trustText.alignment = AppLanguage.current.isRTL ? .right : .left
        trustText.frame = NSRect(x: 118, y: 8, width: width - 168, height: 62)
        trustBanner.addSubview(trustText)

        trustBtn = NSButton(title: L10n.openSettings, target: self, action: #selector(openAccessibilitySettings))
        trustBtn.bezelStyle = .rounded
        trustBtn.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        trustBtn.frame = NSRect(x: 8, y: 10, width: 104, height: 26)
        trustBanner.addSubview(trustBtn)

        restartBannerBtn = NSButton(title: L10n.restartPenPad, target: self, action: #selector(restartClicked))
        restartBannerBtn.bezelStyle = .rounded
        restartBannerBtn.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        restartBannerBtn.frame = NSRect(x: 8, y: 40, width: 104, height: 26)
        trustBanner.addSubview(restartBannerBtn)

        y += 88

        // QR Card
        let qrCard = NSView(frame: NSRect(x: 20, y: y, width: width - 40, height: 304))
        qrCard.wantsLayer = true
        qrCard.layer?.backgroundColor = NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.20, alpha: 1.0).cgColor
        qrCard.layer?.cornerRadius = 14
        qrCard.layer?.borderWidth = 1
        qrCard.layer?.borderColor = NSColor(white: 1.0, alpha: 0.08).cgColor
        root.addSubview(qrCard)

        qrHint = NSTextField(labelWithString: L10n.qrHint)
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
        urlField.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
        urlField.alignment = .center
        urlField.wantsLayer = true
        urlField.layer?.cornerRadius = 6
        urlField.frame = NSRect(x: 14, y: 209, width: width - 130, height: 24)
        qrCard.addSubview(urlField)

        copyBtn = NSButton(title: L10n.copy, target: self, action: #selector(copyURLClicked))
        copyBtn.bezelStyle = .rounded
        copyBtn.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        copyBtn.frame = NSRect(x: width - 108, y: 207, width: 54, height: 28)
        qrCard.addSubview(copyBtn)

        ipPopup = NSPopUpButton(frame: NSRect(x: 14, y: 237, width: width - 130, height: 22), pullsDown: false)
        ipPopup.font = NSFont.systemFont(ofSize: 11)
        ipPopup.target = self
        ipPopup.action = #selector(ipSelectionChanged)
        qrCard.addSubview(ipPopup)

        refreshBtn = NSButton(title: "↻", target: self, action: #selector(refreshIPClicked))
        refreshBtn.bezelStyle = .rounded
        refreshBtn.frame = NSRect(x: width - 108, y: 235, width: 54, height: 24)
        refreshBtn.toolTip = L10n.refreshIPTooltip
        qrCard.addSubview(refreshBtn)

        airdropBtn = NSButton(title: L10n.airdropBtn, target: self, action: #selector(airdropURLClicked))
        airdropBtn.bezelStyle = .rounded
        airdropBtn.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        if let sym = NSImage(systemSymbolName: "paperplane.fill", accessibilityDescription: "AirDrop") {
            sym.isTemplate = true
            airdropBtn.image = sym
            airdropBtn.imagePosition = .imageLeading
        }
        airdropBtn.frame = NSRect(x: 14, y: 266, width: width - 68, height: 28)
        qrCard.addSubview(airdropBtn)

        y += 314

        // Region card
        let regionCard = NSView(frame: NSRect(x: 20, y: y, width: width - 40, height: 134))
        regionCard.wantsLayer = true
        regionCard.layer?.backgroundColor = NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.20, alpha: 1.0).cgColor
        regionCard.layer?.cornerRadius = 14
        regionCard.layer?.borderWidth = 1
        regionCard.layer?.borderColor = NSColor(white: 1.0, alpha: 0.08).cgColor
        root.addSubview(regionCard)

        regionTitle = NSTextField(labelWithString: L10n.regionTitle)
        regionTitle.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        regionTitle.textColor = .white
        regionTitle.alignment = AppLanguage.current.isRTL ? .right : .left
        regionTitle.frame = NSRect(x: width - 210, y: 11, width: 154, height: 18)
        regionCard.addSubview(regionTitle)

        regionInfoLabel = NSTextField(labelWithString: "")
        regionInfoLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        regionInfoLabel.textColor = NSColor(white: 0.65, alpha: 1.0)
        regionInfoLabel.frame = NSRect(x: 16, y: 12, width: 165, height: 16)
        regionCard.addSubview(regionInfoLabel)

        screenPopup = NSPopUpButton(frame: NSRect(x: 14, y: 34, width: width - 68, height: 26), pullsDown: false)
        screenPopup.target = self
        screenPopup.action = #selector(screenSelectionChanged)
        regionCard.addSubview(screenPopup)

        selectBtn = NSButton(title: L10n.regionSelectBtn, target: self, action: #selector(selectRegionClicked))
        selectBtn.bezelStyle = .rounded
        selectBtn.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        selectBtn.frame = NSRect(x: 14, y: 66, width: 210, height: 30)
        regionCard.addSubview(selectBtn)

        fullBtn = NSButton(title: L10n.regionFullBtn, target: self, action: #selector(fullScreenRegionClicked))
        fullBtn.bezelStyle = .rounded
        fullBtn.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        fullBtn.frame = NSRect(x: 232, y: 66, width: 104, height: 30)
        regionCard.addSubview(fullBtn)

        borderCheckbox = NSButton(checkboxWithTitle: L10n.borderCheckbox, target: self, action: #selector(toggleBorderClicked))
        borderCheckbox.font = NSFont.systemFont(ofSize: 12)
        borderCheckbox.frame = NSRect(x: 18, y: 103, width: width - 76, height: 22)
        regionCard.addSubview(borderCheckbox)

        y += 144

        // Bottom controls
        testBtn = NSButton(title: L10n.testCursorBtn, target: self, action: #selector(testCursorClicked))
        testBtn.bezelStyle = .rounded
        testBtn.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        testBtn.frame = NSRect(x: 20, y: y, width: 118, height: 32)
        root.addSubview(testBtn)

        pauseButton = NSButton(title: L10n.pauseBtn, target: self, action: #selector(togglePauseClicked))
        pauseButton.bezelStyle = .rounded
        pauseButton.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        pauseButton.frame = NSRect(x: 144, y: y, width: 142, height: 32)
        root.addSubview(pauseButton)

        quitBtn = NSButton(title: L10n.quitBtn, target: self, action: #selector(quitClicked))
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
        updateTrustUI()
        updateTrustTimerState()
    }

    @objc private func openAccessibilitySettings() {
        _ = InputInjector.isAccessibilityTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLanguageClicked() {
        AppLanguage.toggle()
        applyLanguage()
    }

    private func applyLanguage() {
        controlWindow.title = L10n.windowTitle
        subtitleLabel.stringValue = L10n.subtitle
        langButton.title = L10n.langToggleButton
        trustText.stringValue = L10n.trustBannerText
        trustText.alignment = AppLanguage.current.isRTL ? .right : .left
        trustBtn.title = L10n.openSettings
        restartBannerBtn.title = L10n.restartPenPad
        qrHint.stringValue = L10n.qrHint
        copyBtn.title = L10n.copy
        airdropBtn.title = L10n.airdropBtn
        refreshBtn.toolTip = L10n.refreshIPTooltip
        regionTitle.stringValue = L10n.regionTitle
        regionTitle.alignment = AppLanguage.current.isRTL ? .right : .left
        selectBtn.title = L10n.regionSelectBtn
        fullBtn.title = L10n.regionFullBtn
        borderCheckbox.title = L10n.borderCheckbox
        testBtn.title = L10n.testCursorBtn
        pauseButton.title = isPaused ? L10n.resumeBtn : L10n.pauseBtn
        quitBtn.title = L10n.quitBtn

        menuOpenItem.title = L10n.menuOpenWindow
        menuAirDropItem.title = L10n.menuAirDrop
        menuRegionItem.title = L10n.menuSelectRegion
        menuTestItem.title = L10n.menuTestCursor
        menuPauseItem.title = isPaused ? L10n.menuResume : L10n.menuPause
        menuLangItem.title = L10n.menuLangSwitch
        menuRestartItem.title = L10n.menuRestart
        menuQuitItem.title = L10n.menuQuit

        refreshScreens()
        updateTrustUI()
        updateRegionUI()
        updateTelemetryUI(count: lastEventCount, summary: lastEventSummary)
        updateConnectionState(count: clientCount)
        refreshInterfaces(force: true)
    }

    @objc private func airdropURLClicked() {
        var host = selectedIP
        if host == "127.0.0.1" {
            if let bonjour = NetworkUtils.localBonjourHost(), !interfaces.isEmpty {
                host = bonjour
            } else {
                testFeedbackLabel.textColor = NSColor.systemOrange
                testFeedbackLabel.stringValue = L10n.airdropNoNetwork
                return
            }
        }
        guard let url = URL(string: "http://\(host):\(httpPort)"),
              let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: [url]) else {
            testFeedbackLabel.textColor = NSColor.systemOrange
            testFeedbackLabel.stringValue = L10n.airdropUnavailable
            return
        }
        service.perform(withItems: [url])
        testFeedbackLabel.textColor = NSColor.systemCyan
        testFeedbackLabel.stringValue = L10n.airdropOpened
    }

    @objc private func copyURLClicked() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(urlField.stringValue, forType: .string)
        testFeedbackLabel.textColor = NSColor.systemCyan
        testFeedbackLabel.stringValue = L10n.copied(urlField.stringValue)
    }

    @objc private func refreshIPClicked() {
        refreshInterfaces(force: true)
    }

    @objc private func ipSelectionChanged() {
        let idx = ipPopup.indexOfSelectedItem
        if idx >= 0 && idx < ipOptions.count {
            selectedIP = ipOptions[idx].host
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
            self?.selectorController.beginSelection(instruction: L10n.regionSelectInstruction) { [weak self] selectedRect in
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
            testFeedbackLabel.stringValue = L10n.testFeedbackOK
        } else {
            testFeedbackLabel.textColor = NSColor.systemOrange
            testFeedbackLabel.stringValue = L10n.testFeedbackBlocked
        }
    }

    @objc private func togglePauseClicked() {
        isPaused.toggle()
        injector.isPaused = isPaused
        if isPaused {
            releaseHighPerfWindow()
            pauseButton.title = L10n.resumeBtn
            menuPauseItem.title = L10n.menuResume
            statusDotView.layer?.backgroundColor = NSColor.systemYellow.cgColor
            statusLabel.stringValue = L10n.statusPaused
        } else {
            pauseButton.title = L10n.pauseBtn
            menuPauseItem.title = L10n.menuPause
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
        let mode = isCustomRegion ? L10n.regionCustomTag : L10n.regionFullTag
        regionInfoLabel.stringValue = "\(w)×\(h)  •  \(mode)"
    }

    private func refreshScreens() {
        let prevIdx = screenPopup.indexOfSelectedItem
        screenPopup.removeAllItems()
        for (i, screen) in NSScreen.screens.enumerated() {
            let w = Int(screen.frame.width.rounded())
            let h = Int(screen.frame.height.rounded())
            let name = screen.localizedName
            screenPopup.addItem(withTitle: L10n.screenItem(index: i + 1, name: name, w: w, h: h))
        }
        if prevIdx >= 0 && prevIdx < screenPopup.numberOfItems {
            screenPopup.selectItem(at: prevIdx)
        }
    }

    private func refreshInterfaces(force: Bool) {
        let prevHadUSB = interfaces.contains(where: { $0.isUSB })
        let latest = NetworkUtils.localIPv4Addresses()
        if !force && latest == interfaces {
            return
        }
        interfaces = latest
        let nowHasUSB = interfaces.contains(where: { $0.isUSB })
        let bonjourHost = NetworkUtils.localBonjourHost()

        ipOptions.removeAll()
        ipPopup.removeAllItems()
        if interfaces.isEmpty {
            selectedIP = "127.0.0.1"
            ipOptions.append(IPOption(host: "127.0.0.1", isUSB: false, isBonjour: false))
            ipPopup.addItem(withTitle: L10n.noWifi)
            if let bonjour = bonjourHost {
                ipOptions.append(IPOption(host: bonjour, isUSB: false, isBonjour: true))
                ipPopup.addItem(withTitle: L10n.bonjourLabel(bonjour))
            }
        } else {
            for iface in interfaces {
                ipOptions.append(IPOption(host: iface.address, isUSB: iface.isUSB, isBonjour: false))
                ipPopup.addItem(withTitle: iface.displayLabel)
            }
            if let bonjour = bonjourHost {
                ipOptions.append(IPOption(host: bonjour, isUSB: false, isBonjour: true))
                ipPopup.addItem(withTitle: L10n.bonjourLabel(bonjour))
            }
            // Auto-switch to USB-C as soon as an iPad cable interface appears
            if !prevHadUSB && nowHasUSB, let usb = interfaces.first(where: { $0.isUSB }) {
                selectedIP = usb.address
            } else if !ipOptions.contains(where: { $0.host == selectedIP }) {
                selectedIP = ipOptions[0].host
            }
            if let idx = ipOptions.firstIndex(where: { $0.host == selectedIP }) {
                ipPopup.selectItem(at: idx)
            }
        }
        updateQRAndURL()
    }

    private func updateQRAndURL() {
        let url = "http://\(selectedIP):\(httpPort)"
        urlField.stringValue = url
        qrImageView.image = makeQRCode(for: url, size: 300)
        if let opt = ipOptions.first(where: { $0.host == selectedIP }) {
            if opt.isUSB {
                qrHint.stringValue = L10n.qrHintUSB
            } else if opt.isBonjour {
                qrHint.stringValue = L10n.qrHintBonjour
            } else {
                qrHint.stringValue = L10n.qrHint
            }
        } else {
            qrHint.stringValue = L10n.qrHint
        }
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
            accessLabel.stringValue = L10n.accessActive
            stopTrustTimer()
        } else {
            accessLabel.textColor = NSColor.systemOrange
            accessLabel.stringValue = L10n.accessInactive
        }
    }

    private func updateTelemetryUI(count: Int, summary: String) {
        lastEventCount = count
        lastEventSummary = summary
        let powerTag = activityToken != nil ? L10n.powerActive : L10n.powerIdle
        if summary == "—" {
            telemetryLabel.stringValue = "\(L10n.telemetryEmpty)  •  \(powerTag)"
        } else {
            telemetryLabel.stringValue = "\(L10n.telemetryCount(count, summary: summary))  •  \(powerTag)"
        }
    }

    private func updateConnectionState(count: Int) {
        let prev = clientCount
        clientCount = count
        if count == 0 {
            releaseHighPerfWindow()
        } else if prev == 0 && !isPaused {
            activateHighPerfWindow()
        }
        if isPaused { return }
        if count > 0 {
            statusDotView.layer?.backgroundColor = NSColor.systemGreen.cgColor
            statusLabel.stringValue = L10n.statusConnected(count)
            menuStatusItem.title = L10n.menuConnected(count)
        } else {
            statusDotView.layer?.backgroundColor = NSColor.systemOrange.cgColor
            statusLabel.stringValue = L10n.statusWaiting
            menuStatusItem.title = L10n.menuWaiting
        }
    }

    private func showErrorBanner(_ message: String) {
        let alert = NSAlert()
        alert.messageText = L10n.serverErrorTitle
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.ok)
        alert.runModal()
    }
}
