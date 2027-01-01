import Foundation

enum AppLanguage: String, CaseIterable {
    case en
    case fa

    private static let defaultsKey = "PenPadLanguage"

    static var current: AppLanguage = {
        if let saved = UserDefaults.standard.string(forKey: defaultsKey),
           let lang = AppLanguage(rawValue: saved) {
            return lang
        }
        if let preferred = Locale.preferredLanguages.first?.lowercased(), preferred.hasPrefix("fa") {
            return .fa
        }
        return .en
    }() {
        didSet {
            UserDefaults.standard.set(current.rawValue, forKey: defaultsKey)
        }
    }

    static func toggle() {
        current = (current == .en) ? .fa : .en
    }

    var isRTL: Bool { self == .fa }
}

enum L10n {
    private static func s(en: String, fa: String) -> String {
        return AppLanguage.current == .fa ? fa : en
    }

    static var windowTitle: String { s(en: "PenPad — iPad Drawing Tablet", fa: "PenPad — قلم نوری آیپد") }
    static var subtitle: String { s(en: "Turn your iPad into a Mac stylus tablet", fa: "تبدیل آیپد به قلم نوری مک") }
    static var langToggleButton: String { s(en: "فارسی", fa: "EN") }
    static var menuLangSwitch: String { s(en: "زبان: فارسی (Persian)", fa: "Language: English") }

    static var statusWaiting: String { s(en: "Waiting for iPad", fa: "در انتظار آیپد") }
    static var statusPaused: String { s(en: "Paused", fa: "متوقف شده") }
    static func statusConnected(_ count: Int) -> String {
        if count == 1 { return s(en: "iPad connected", fa: "آیپد متصل است") }
        return s(en: "\(count) connected", fa: "\(count) دستگاه متصل")
    }
    static var menuWaiting: String { s(en: "Waiting for iPad connection...", fa: "در انتظار اتصال آیپد...") }
    static func menuConnected(_ count: Int) -> String {
        s(en: "Connected (\(count))", fa: "متصل (\(count) دستگاه)")
    }

    static var menuOpenWindow: String { s(en: "Open PenPad Window", fa: "باز کردن پنجره PenPad") }
    static var menuAirDrop: String { s(en: "Share Link via AirDrop", fa: "ارسال لینک با AirDrop") }
    static var menuSelectRegion: String { s(en: "Select Writing Region", fa: "انتخاب کادر نوشتن روی مک") }
    static var menuTestCursor: String { s(en: "Test Cursor Movement", fa: "تست حرکت موس") }
    static var menuPause: String { s(en: "Pause Input", fa: "توقف موقت (Pause)") }
    static var menuResume: String { s(en: "Resume Input", fa: "ادامه نوشتن (Resume)") }
    static var menuRestart: String { s(en: "Restart PenPad", fa: "ریستارت PenPad") }
    static var menuQuit: String { s(en: "Quit PenPad", fa: "خروج از PenPad") }

    static var telemetryEmpty: String { s(en: "Received: 0 events", fa: "دریافتی از آیپد: 0 رویداد") }
    static func telemetryCount(_ count: Int, summary: String) -> String {
        s(en: "Rx: \(count) (\(summary))", fa: "دریافتی: \(count) رویداد (\(summary))")
    }

    static var accessActive: String { s(en: "Cursor Access: ON ✓", fa: "دسترسی موس: فعال ✓") }
    static var accessInactive: String { s(en: "Cursor Access: OFF ✕", fa: "دسترسی موس: غیرفعال ✕") }
    static var trustBannerText: String {
        s(
            en: "Cursor control is disabled. Enable PenPad in Accessibility (after a rebuild, remove the old entry with - and re-add it), then click Restart.",
            fa: "دسترسی کنترل موس غیرفعال است. در Accessibility تیک PenPad را روشن کنید (یا بعد از آپدیت، مورد قبلی را با - حذف و دوباره اضافه کنید) و ریستارت بزنید."
        )
    }
    static var openSettings: String { s(en: "Open Settings", fa: "باز کردن تنظیمات") }
    static var restartPenPad: String { s(en: "Restart PenPad", fa: "ریستارت PenPad") }

    static var qrHint: String { s(en: "Scan QR or send via AirDrop (same Wi-Fi / hotspot)", fa: "QR کد را اسکن کنید یا با AirDrop به آیپد بفرستید") }
    static var qrHintUSB: String { s(en: "🔌 USB-C detected! If VPN is ON, bypass 169.254.0.0/16", fa: "🔌 کابل USB-C شناسایی شد! اگر VPN روشن است 169.254.0.0/16 را Direct کنید") }
    static var qrHintBonjour: String { s(en: "🌐 Bonjour (.local) — stable URL even if IP changes", fa: "🌐 آدرس ثابت Bonjour (.local) — حتی با تغییر IP") }
    static func bonjourLabel(_ host: String) -> String {
        s(en: "🌐 Bonjour (.local) — \(host)", fa: "🌐 ثابت (.local) — \(host)")
    }
    static var airdropBtn: String { s(en: "Send Link via AirDrop to iPad", fa: "ارسال لینک با AirDrop به آیپد") }
    static var airdropOpened: String { s(en: "AirDrop sheet opened — tap your iPad to launch Safari.", fa: "پنجره AirDrop باز شد — روی آیپد بزنید تا در Safari باز شود.") }
    static var airdropUnavailable: String { s(en: "AirDrop unavailable — connect Wi-Fi/Hotspot or scan QR.", fa: "AirDrop در دسترس نیست — Wi-Fi/هات‌اسپات را روشن کنید یا QR بزنید.") }
    static var airdropNoNetwork: String { s(en: "Connect Wi-Fi, Hotspot, or USB-C before AirDropping the link.", fa: "قبل از AirDrop، مک و آیپد را به Wi-Fi یا هات‌اسپات وصل کنید.") }
    static var copy: String { s(en: "Copy", fa: "کپی") }
    static func copied(_ url: String) -> String { s(en: "Copied: \(url)", fa: "آدرس کپی شد: \(url)") }
    static var refreshIPTooltip: String { s(en: "Refresh local IP", fa: "بروزرسانی IP") }
    static var noWifi: String { s(en: "Local (127.0.0.1) — No Wi-Fi", fa: "لوکال (127.0.0.1) — Wi-Fi وصل نیست") }

    static var regionTitle: String { s(en: "Active Region on Mac", fa: "محدوده نوشتن روی مک") }
    static var regionSelectBtn: String { s(en: "Select Writing Region", fa: "انتخاب کادر نوشتن روی مک") }
    static var regionFullBtn: String { s(en: "Full Screen", fa: "تمام صفحه") }
    static var regionCustomTag: String { s(en: "Custom Region", fa: "کادر انتخابی") }
    static var regionFullTag: String { s(en: "Full Screen", fa: "تمام صفحه") }
    static var borderCheckbox: String { s(en: "Show guide border on Mac screen", fa: "نمایش کادر راهنما روی صفحه مک") }
    static func screenItem(index: Int, name: String, w: Int, h: Int) -> String {
        s(en: "Display \(index): \(name) (\(w)×\(h))", fa: "نمایشگر \(index): \(name) (\(w)×\(h))")
    }
    static var regionSelectInstruction: String {
        s(en: "Drag to select writing area — Esc to cancel", fa: "کادر محدوده نوشتن را با موس بکشید — Esc برای لغو")
    }

    static var testCursorBtn: String { s(en: "Test Cursor", fa: "تست حرکت موس") }
    static var pauseBtn: String { s(en: "Pause", fa: "توقف موقت") }
    static var resumeBtn: String { s(en: "Resume", fa: "ادامه نوشتن") }
    static var quitBtn: String { s(en: "Quit", fa: "خروج") }

    static var testFeedbackOK: String {
        s(en: "Test sent — if the cursor nudged right and back, access works.", fa: "تست ارسال شد — اگر موس تکان خورد یعنی دسترسی مک کامل است.")
    }
    static var testFeedbackBlocked: String {
        s(en: "Accessibility is OFF — enable PenPad and click Restart.", fa: "دسترسی Accessibility فعال نیست — تیک PenPad را روشن و ریستارت کنید.")
    }

    static var powerIdle: String { s(en: "Power: Idle", fa: "مصرف بهینه (آیدل)") }
    static var powerActive: String { s(en: "Power: Active", fa: "حالت فعال") }

    static var serverErrorTitle: String { s(en: "PenPad Server Error", fa: "خطای سرور PenPad") }
    static var ok: String { s(en: "OK", fa: "باشه") }
}
