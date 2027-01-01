import SwiftUI

struct ContentView: View {
    @StateObject private var settings = PadSettings()
    @StateObject private var client = PeerClient()
    @StateObject private var padController = PadCanvasController()

    @State private var padMode: PadMode = .pointer
    @State private var scribbleMode = false
    @State private var auxHeld = false
    @State private var tapDragActive = false
    @State private var shiftActive = false
    @State private var showSettings = false
    @State private var hudText = ""
    @State private var showHud = false
    @State private var hudWork: DispatchWorkItem?
    @State private var scribblePreview = ""
    @State private var countdownProgress: CGFloat = 0

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.05, blue: 0.07).ignoresSafeArea()

            HStack(spacing: 0) {
                if settings.sidebarLeft {
                    sidebarView
                    Divider().background(Color.white.opacity(0.08))
                    stageView
                } else {
                    stageView
                    Divider().background(Color.white.opacity(0.08))
                    sidebarView
                }
            }
        }
        .environment(\.layoutDirection, settings.layoutDirection)
        .sheet(isPresented: $showSettings) {
            SettingsSheet(settings: settings, client: client) {
                padController.clearInk()
                padController.clearScribble()
            }
        }
        .onAppear {
            padController.onHudMessage = { msg, duration in
                presentHud(msg, duration: duration)
            }
            padController.onScribbleCountdown = { duration in
                if duration <= 0 {
                    withAnimation(.linear(duration: 0.05)) { countdownProgress = 0 }
                } else {
                    countdownProgress = 1
                    withAnimation(.linear(duration: duration)) { countdownProgress = 0 }
                }
            }
            client.onCursorUpdated = { _ in
                padController.canvasView?.renderCursorOverlay()
            }
            client.onRegionUpdated = { _, _ in
                padController.canvasView?.renderCursorOverlay()
            }
            client.start()
        }
        .onChange(of: client.isConnected) { connected in
            UIApplication.shared.isIdleTimerDisabled = connected
            if connected {
                presentHud(settings.s("Connected (\(client.transportBadge))", "متصل شد (\(client.transportBadge))"), duration: 1.4)
            }
        }
        .onChange(of: client.lastScribbleText) { txt in
            scribblePreview = txt
            if !txt.isEmpty { presentHud("✓ \(txt)", duration: 1.4) }
        }
    }

    // MARK: - Stage

    private var stageView: some View {
        VStack(spacing: 6) {
            if scribbleMode {
                scribbleBarView
            } else {
                notesBarView
            }

            GeometryReader { geo in
                let padSize = computePadSize(container: geo.size)
                ZStack {
                    TouchPadView(
                        settings: settings,
                        client: client,
                        controller: padController,
                        padMode: padMode,
                        scribbleMode: scribbleMode,
                        auxHeld: auxHeld,
                        onTapDragChanged: { tapDragActive = $0 }
                    )
                    .frame(width: padSize.width, height: padSize.height)
                    .shadow(color: .black.opacity(0.55), radius: 18, y: 8)

                    if showHud && !hudText.isEmpty {
                        VStack {
                            Text(hudText)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.9)))
                                .overlay(Capsule().stroke(Color.white.opacity(0.14)))
                                .padding(.top, 14)
                            Spacer()
                        }
                        .allowsHitTesting(false)
                    }

                    VStack {
                        Spacer()
                        HStack {
                            Text(debugBadge)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(client.isConnected ? Color.green.opacity(0.9) : Color.red.opacity(0.85))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.55)))
                            Spacer()
                        }
                        .padding(10)
                    }
                    .allowsHitTesting(false)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .padding(.vertical, 6)
        .background(
            RadialGradient(
                colors: [Color(red: 0.075, green: 0.09, blue: 0.13), Color(red: 0.04, green: 0.05, blue: 0.07)],
                center: .center,
                startRadius: 20,
                endRadius: 680
            )
        )
    }

    private func computePadSize(container: CGSize) -> CGSize {
        let availW = max(120, container.width - 20)
        let availH = max(120, container.height - 20)
        if scribbleMode {
            return CGSize(width: availW, height: availH)
        }
        let targetRatio = client.macRegionW / max(1, client.macRegionH)
        let availRatio = availW / availH
        if availRatio > targetRatio {
            return CGSize(width: availH * targetRatio, height: availH)
        } else {
            return CGSize(width: availW, height: availW / targetRatio)
        }
    }

    private var debugBadge: String {
        if !client.isConnected {
            return client.statusText
        }
        let eff = PadMath.effectiveMapping(setting: settings.mappingMode, padMode: padMode, scribbleMode: scribbleMode)
        let modeStr = scribbleMode ? "SCRIBBLE" : (padMode == .pointer ? (tapDragActive || auxHeld ? "SELECT" : "CURSOR") : (auxHeld ? "HOVER" : "WRITE"))
        let mapStr = eff == .relative ? "REL" : "ABS"
        let curStr = client.macCursor.visible ? "Mac(\(client.macCursor.x),\(client.macCursor.y))" : "Mac(—)"
        return "\(client.transportBadge) • \(modeStr):\(mapStr) • \(curStr) • tx:\(client.txCount)"
    }

    // MARK: - Quick Notes Bar

    private var notesBarView: some View {
        HStack(spacing: 6) {
            pillButton(mappingPillTitle, accent: true) {
                let all = MappingMode.allCases
                if let idx = all.firstIndex(of: settings.mappingMode) {
                    settings.mappingMode = all[(idx + 1) % all.count]
                }
            }

            if padMode == .write {
                pillButton(settings.areaScale == 60 ? "60% (1:1)" : "\(settings.areaScale)%") {
                    let presets = [100, 75, 60, 50]
                    if let idx = presets.firstIndex(of: settings.areaScale) {
                        settings.areaScale = presets[(idx + 1) % presets.count]
                    }
                }
                pillButton(themeShortName) {
                    let all = CanvasTheme.allCases
                    if let idx = all.firstIndex(of: settings.theme) {
                        settings.theme = all[(idx + 1) % all.count]
                    }
                }
                pillButton(ghostShortName) {
                    let all = GhostInkMode.allCases
                    if let idx = all.firstIndex(of: settings.ghostInk) {
                        settings.ghostInk = all[(idx + 1) % all.count]
                    }
                }
                Divider().frame(height: 16).background(Color.white.opacity(0.2))
                pillButton("↑") { client.send("s|0|180") }
                pillButton("↓") { client.send("s|0|-180") }
                pillButton(settings.s("↓ Next Page", "↓ صفحه بعد"), green: true) {
                    client.send("s|0|-380")
                    padController.clearInk()
                    presentHud(settings.s("Next page", "صفحه بعد"), duration: 1.0)
                }
            } else {
                pillButton(settings.s("◎ Center", "◎ مرکز")) {
                    client.send("cmd|center_cursor")
                    presentHud(settings.s("Centered", "کرسر وسط آمد"), duration: 0.9)
                }
                Text(client.macCursor.visible ? "Mac(\(client.macCursor.x),\(client.macCursor.y))" : "Mac(—)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(client.macCursor.inRegion ? Color.cyan : Color.orange)
                    .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.06, green: 0.08, blue: 0.13).opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.cyan.opacity(0.25)))
    }

    // MARK: - Scribble Bar

    private var scribbleBarView: some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                ForEach([ScribbleScript.fa, .en, .auto], id: \.self) { script in
                    let label = script == .fa ? "فارسی" : (script == .en ? "EN" : settings.s("Mixed", "ترکیبی"))
                    pillButton(label, purple: settings.scribbleScript == script) {
                        settings.scribbleScript = script
                    }
                }
                Divider().frame(height: 16).background(Color.white.opacity(0.2))
                pillButton(settings.scribbleAutoCommit ? settings.s("Auto 0.6s", "خودکار ۰.۶ث") : settings.s("Manual", "دستی"), purple: settings.scribbleAutoCommit) {
                    settings.scribbleAutoCommit.toggle()
                }
                pillButton(settings.s("Auto ␣", "␣ خودکار"), purple: settings.scribbleAutoSpace) {
                    settings.scribbleAutoSpace.toggle()
                }
                pillButton(settings.s("Full", "تمام")) {
                    client.send("cmd|fullscreen_region")
                }
                pillButton(settings.s("✓ Send", "✓ ارسال"), accent: true) {
                    padController.commitScribbleNow()
                }
                pillButton("␣") { client.send("cmd|space") }
                pillButton("⌫") { client.send("cmd|backspace") }
                pillButton("↵") { client.send("cmd|enter") }
                pillButton("🧹") { padController.clearScribble() }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.06, green: 0.08, blue: 0.13).opacity(0.92)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.purple.opacity(0.4)))

            GeometryReader { barGeo in
                Rectangle()
                    .fill(LinearGradient(colors: [.cyan, .purple], startPoint: .leading, endPoint: .trailing))
                    .frame(width: barGeo.size.width * countdownProgress, height: 3)
            }
            .frame(maxWidth: 460, maxHeight: 3)

            HStack(spacing: 6) {
                Button(action: { client.send("focus_check") }) {
                    Text(client.focusState.editable
                         ? settings.s("✓ Ready (\(client.focusState.app))", "✓ آماده (\(client.focusState.app))")
                         : settings.s("Tap Mac field", "روی فیلد مک بزنید"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(client.focusState.editable ? Color.green : Color.orange)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 7).fill(client.focusState.editable ? Color.green.opacity(0.18) : Color.orange.opacity(0.18)))
                }
                TextField("...", text: $scribblePreview)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .frame(width: 190)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.08)))
                pillButton("↻") {
                    if !scribblePreview.isEmpty {
                        client.send("text|\(scribblePreview)")
                    }
                }
                pillButton("↩︎", red: true) {
                    if client.lastTypedLength > 0 {
                        client.send("cmd|del|\(client.lastTypedLength)")
                        client.clearLastTypedLength()
                        scribblePreview = ""
                    } else {
                        client.send("cmd|backspace")
                    }
                }
                if !client.scribbleStatusText.isEmpty {
                    Text(client.scribbleStatusText)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.purple)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 0.06, green: 0.08, blue: 0.13).opacity(0.88)))
        }
    }

    // MARK: - Sidebar

    private var sidebarView: some View {
        VStack(spacing: 8) {
            Button(action: { showSettings = true }) {
                VStack(spacing: 3) {
                    Circle()
                        .fill(client.isConnected ? Color.green : Color.orange)
                        .frame(width: 9, height: 9)
                    Text(client.isConnected ? settings.s("Online", "متصل") : settings.s("Search", "جستجو"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                }
                .frame(width: 58, height: 42)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
            }

            // Hold button (Drag in Cursor, Hover in Write, Cursor in Scribble)
            Text(scribbleMode
                 ? "🖱️\n\(settings.s("Cursor", "اشاره‌گر"))"
                 : (padMode == .pointer ? "✏️\n\(settings.s("Drag", "انتخاب"))" : "✋\nHover"))
                .multilineTextAlignment(.center)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 58, height: 58)
                .background(RoundedRectangle(cornerRadius: 12).fill(auxHeld ? Color.cyan.opacity(0.45) : Color.white.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(auxHeld ? Color.cyan : Color.white.opacity(0.16)))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in auxHeld = true }
                        .onEnded { _ in auxHeld = false }
                )

            sideButton(icon: padMode == .pointer ? "🖱️" : "✏️", title: padMode == .pointer ? settings.s("Cursor", "اشاره‌گر") : settings.s("Write", "نوشتن"), active: padMode == .pointer && !scribbleMode) {
                padMode = (padMode == .pointer) ? .write : .pointer
                presentHud(padMode == .pointer ? settings.s("Cursor mode", "حالت اشاره‌گر") : settings.s("Write mode", "حالت نوشتن"), duration: 1.1)
            }

            sideButton(icon: "📝", title: settings.s("Scribble", "تایپ"), active: scribbleMode, purple: true) {
                scribbleMode.toggle()
                if scribbleMode {
                    padController.clearInk()
                    padController.clearScribble()
                    client.send("scribble_warmup")
                } else {
                    padController.clearScribble()
                }
            }

            Spacer()

            sideButton(icon: "↩️", title: "Undo") { client.send("cmd|undo") }
            sideButton(icon: "↪️", title: "Redo") { client.send("cmd|redo") }
            sideButton(icon: "⇧", title: "Shift", active: shiftActive) {
                shiftActive.toggle()
                client.send("mod|shift|\(shiftActive ? "1" : "0")")
            }
            sideButton(icon: "🖱️", title: settings.s("Right", "راست")) { client.send("rc") }
            sideButton(icon: "🧹", title: settings.s("Clear", "پاک")) {
                if scribbleMode { padController.clearScribble() } else { padController.clearInk() }
            }
            sideButton(icon: "⚙️", title: settings.s("Setup", "تنظیم")) { showSettings = true }
            Button(action: {
                settings.lang = (settings.lang == .en) ? .fa : .en
            }) {
                Text(settings.lang == .en ? "FA" : "EN")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 58, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .frame(width: 72)
        .background(Color(red: 0.06, green: 0.07, blue: 0.10))
    }

    // MARK: - Helpers

    private func sideButton(icon: String, title: String, active: Bool = false, purple: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(icon).font(.system(size: 14))
                Text(title).font(.system(size: 9, weight: .semibold)).foregroundColor(.white.opacity(0.9))
            }
            .frame(width: 58, height: 42)
            .background(RoundedRectangle(cornerRadius: 10).fill(active ? (purple ? Color.purple.opacity(0.35) : Color.cyan.opacity(0.28)) : Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? (purple ? Color.purple : Color.cyan) : Color.white.opacity(0.1)))
        }
    }

    private func pillButton(_ label: String, accent: Bool = false, green: Bool = false, purple: Bool = false, red: Bool = false, action: @escaping () -> Void) -> some View {
        let bg: Color = purple ? .purple.opacity(0.45) : (accent ? .cyan.opacity(0.30) : (green ? .green.opacity(0.28) : (red ? .red.opacity(0.28) : .white.opacity(0.08))))
        let br: Color = purple ? .purple : (accent ? .cyan : (green ? .green : (red ? .red : .white.opacity(0.14))))
        return Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8).fill(bg))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(br))
        }
    }

    private var mappingPillTitle: String {
        switch settings.mappingMode {
        case .auto:
            return padMode == .pointer
                ? settings.s("⚡ Smart: Mouse", "⚡ هوشمند: موس")
                : settings.s("⚡ Smart: Tablet", "⚡ هوشمند: قلم")
        case .relative:
            return settings.s("🖱️ Mouse", "🖱️ موس نسبی")
        case .absolute:
            return settings.s("✍️ Tablet", "✍️ قلم مطلق")
        }
    }

    private var themeShortName: String {
        switch settings.theme {
        case .ruledDark: return settings.s("Ruled", "خط‌دار")
        case .gridDark: return settings.s("Dots", "شطرنجی")
        case .paperLight: return settings.s("Paper", "کاغذ")
        case .black: return settings.s("Black", "سیاه")
        }
    }

    private var ghostShortName: String {
        switch settings.ghostInk {
        case .stay: return settings.s("Stay", "بماند")
        case .fade: return settings.s("Fade", "محو ۵ث")
        case .off: return settings.s("Off", "خاموش")
        }
    }

    private func presentHud(_ text: String, duration: TimeInterval) {
        hudWork?.cancel()
        hudText = text
        showHud = true
        if duration > 0 {
            let work = DispatchWorkItem { showHud = false }
            hudWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
        }
    }
}

struct SettingsSheet: View {
    @ObservedObject var settings: PadSettings
    @ObservedObject var client: PeerClient
    let onClear: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section(settings.s("Direct AWDL / Nearby Macs", "اتصال مستقیم شبیه AirDrop (AWDL)")) {
                    HStack {
                        Circle().fill(client.isConnected ? Color.green : Color.orange).frame(width: 10, height: 10)
                        Text(client.isConnected ? "\(client.activeMacName) • \(client.transportBadge)" : client.statusText)
                            .font(.subheadline)
                    }
                    ForEach(client.discoveredMacs) { mac in
                        Button(action: { client.selectMac(mac) }) {
                            HStack {
                                Text(mac.name)
                                Spacer()
                                if client.activeMacName == mac.name && client.isConnected {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                }
                            }
                        }
                    }
                    Button(settings.s("↻ Rescan Nearby Macs", "↻ جستجوی مجدد مک‌های اطراف")) {
                        client.refreshDiscovery()
                    }
                    HStack {
                        TextField(settings.s("Manual IP (optional)", "IP دستی (اختیاری)"), text: $settings.manualHost)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button(settings.s("Connect", "اتصال")) {
                            client.connectManual(host: settings.manualHost, port: settings.manualPort)
                        }
                    }
                }

                Section(settings.s("Language / زبان", "زبان / Language")) {
                    Picker("", selection: $settings.lang) {
                        Text("English").tag(PadLanguage.en)
                        Text("فارسی").tag(PadLanguage.fa)
                    }.pickerStyle(.segmented)
                }

                Section(settings.s("Mapping & Cursor", "حالت حرکت و کرسر")) {
                    Picker(settings.s("Mapping", "حالت حرکت"), selection: $settings.mappingMode) {
                        Text(settings.s("Smart", "هوشمند")).tag(MappingMode.auto)
                        Text(settings.s("Mouse", "موس نسبی")).tag(MappingMode.relative)
                        Text(settings.s("Tablet", "قلم مطلق")).tag(MappingMode.absolute)
                    }.pickerStyle(.segmented)

                    Toggle(settings.s("Show live Mac cursor on iPad", "نمایش زنده کرسر مک روی آیپد"), isOn: $settings.showMacCursor)

                    HStack {
                        Text(settings.s("Relative Speed", "سرعت نسبی"))
                        Slider(value: $settings.relativeSpeed, in: 0.4...2.5, step: 0.05)
                        Text(String(format: "%.2f×", settings.relativeSpeed)).font(.caption.monospaced())
                    }
                    Toggle(settings.s("Smart Acceleration", "شتاب هوشمند"), isOn: $settings.relativeSmartAccel)

                    Picker(settings.s("Active Mac Area", "اندازه ناحیه مک"), selection: $settings.areaScale) {
                        Text("100%").tag(100)
                        Text("75%").tag(75)
                        Text("60% (1:1)").tag(60)
                        Text("50%").tag(50)
                    }.pickerStyle(.segmented)
                }

                Section(settings.s("Stylus & Rendering", "قلم و نمایش")) {
                    Picker(settings.s("Input", "تشخیص قلم"), selection: $settings.inputMode) {
                        Text(settings.s("Auto", "خودکار")).tag(InputMode.auto)
                        Text(settings.s("Pen Only", "فقط قلم")).tag(InputMode.pen)
                        Text(settings.s("Pen+Touch", "قلم+لمس")).tag(InputMode.all)
                    }.pickerStyle(.segmented)

                    Picker(settings.s("Smoothing", "نرم‌سازی"), selection: $settings.smoothing) {
                        Text(settings.s("Off", "خاموش")).tag(SmoothingPreset.off)
                        Text(settings.s("Crisp", "ملایم")).tag(SmoothingPreset.mild)
                        Text(settings.s("Strong", "قوی")).tag(SmoothingPreset.strong)
                    }.pickerStyle(.segmented)

                    Picker(settings.s("Ghost Ink", "رد قلم"), selection: $settings.ghostInk) {
                        Text(settings.s("Stay", "بماند")).tag(GhostInkMode.stay)
                        Text(settings.s("Fade 5s", "محو ۵ث")).tag(GhostInkMode.fade)
                        Text(settings.s("Off", "خاموش")).tag(GhostInkMode.off)
                    }.pickerStyle(.segmented)

                    Toggle(settings.s("Battery Saver (60 Hz)", "ذخیره باتری (۶۰ هرتز)"), isOn: $settings.batterySaver)
                    Toggle(settings.s("Sidebar on Left", "نوار ابزار سمت چپ"), isOn: $settings.sidebarLeft)
                }

                Section {
                    Button(settings.s("Clear Ink", "پاک کردن جوهر")) { onClear() }
                    Button(settings.s("Reset Calibration", "بازنشانی کالیبراسیون")) { settings.resetCalibration() }
                }
            }
            .navigationTitle(settings.s("PenPad Settings", "تنظیمات PenPad"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(settings.s("Done", "بستن")) { dismiss() }
                }
            }
        }
        .environment(\.layoutDirection, settings.layoutDirection)
    }
}
