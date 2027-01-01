import Foundation
import SwiftUI

enum PadLanguage: String, CaseIterable {
    case en
    case fa

    var isRTL: Bool { self == .fa }
}

final class PadSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var lang: PadLanguage { didSet { defaults.set(lang.rawValue, forKey: "pp_lang") } }
    @Published var inputMode: InputMode { didSet { defaults.set(inputMode.rawValue, forKey: "pp_input") } }
    @Published var mappingMode: MappingMode { didSet { defaults.set(mappingMode.rawValue, forKey: "pp_mapping") } }
    @Published var showMacCursor: Bool { didSet { defaults.set(showMacCursor, forKey: "pp_show_cursor") } }
    @Published var relativeSpeed: Double { didSet { defaults.set(relativeSpeed, forKey: "pp_rel_speed") } }
    @Published var relativeSmartAccel: Bool { didSet { defaults.set(relativeSmartAccel, forKey: "pp_rel_accel") } }
    @Published var areaScale: Int { didSet { defaults.set(areaScale, forKey: "pp_area_scale") } }
    @Published var offsetX: Double { didSet { defaults.set(offsetX, forKey: "pp_offset_x") } }
    @Published var offsetY: Double { didSet { defaults.set(offsetY, forKey: "pp_offset_y") } }
    @Published var smoothing: SmoothingPreset { didSet { defaults.set(smoothing.rawValue, forKey: "pp_smooth") } }
    @Published var ghostInk: GhostInkMode { didSet { defaults.set(ghostInk.rawValue, forKey: "pp_ghost") } }
    @Published var batterySaver: Bool { didSet { defaults.set(batterySaver, forKey: "pp_battery") } }
    @Published var theme: CanvasTheme { didSet { defaults.set(theme.rawValue, forKey: "pp_theme") } }
    @Published var sidebarLeft: Bool { didSet { defaults.set(sidebarLeft, forKey: "pp_side_left") } }
    @Published var scribbleScript: ScribbleScript { didSet { defaults.set(scribbleScript.rawValue, forKey: "pp_scr_script") } }
    @Published var scribbleAutoCommit: Bool { didSet { defaults.set(scribbleAutoCommit, forKey: "pp_scr_auto") } }
    @Published var scribbleAutoSpace: Bool { didSet { defaults.set(scribbleAutoSpace, forKey: "pp_scr_space") } }
    @Published var manualHost: String { didSet { defaults.set(manualHost, forKey: "pp_manual_host") } }
    @Published var manualPort: Int { didSet { defaults.set(manualPort, forKey: "pp_manual_port") } }

    init() {
        let preferredFA = Locale.preferredLanguages.first?.lowercased().hasPrefix("fa") == true
        self.lang = PadLanguage(rawValue: defaults.string(forKey: "pp_lang") ?? "") ?? (preferredFA ? .fa : .en)
        self.inputMode = InputMode(rawValue: defaults.string(forKey: "pp_input") ?? "") ?? .auto
        self.mappingMode = MappingMode(rawValue: defaults.string(forKey: "pp_mapping") ?? "") ?? .auto
        self.showMacCursor = defaults.object(forKey: "pp_show_cursor") as? Bool ?? true
        let spd = defaults.double(forKey: "pp_rel_speed")
        self.relativeSpeed = spd > 0.1 ? spd : 0.8
        self.relativeSmartAccel = defaults.bool(forKey: "pp_rel_accel")
        let sc = defaults.integer(forKey: "pp_area_scale")
        self.areaScale = [100, 75, 60, 50].contains(sc) ? sc : 100
        self.offsetX = defaults.double(forKey: "pp_offset_x")
        self.offsetY = defaults.double(forKey: "pp_offset_y")
        self.smoothing = SmoothingPreset(rawValue: defaults.string(forKey: "pp_smooth") ?? "") ?? .mild
        self.ghostInk = GhostInkMode(rawValue: defaults.string(forKey: "pp_ghost") ?? "") ?? .stay
        self.batterySaver = defaults.bool(forKey: "pp_battery")
        self.theme = CanvasTheme(rawValue: defaults.string(forKey: "pp_theme") ?? "") ?? .ruledDark
        self.sidebarLeft = defaults.bool(forKey: "pp_side_left")
        self.scribbleScript = ScribbleScript(rawValue: defaults.string(forKey: "pp_scr_script") ?? "") ?? .fa
        self.scribbleAutoCommit = defaults.object(forKey: "pp_scr_auto") as? Bool ?? true
        self.scribbleAutoSpace = defaults.object(forKey: "pp_scr_space") as? Bool ?? true
        self.manualHost = defaults.string(forKey: "pp_manual_host") ?? ""
        let mp = defaults.integer(forKey: "pp_manual_port")
        self.manualPort = (mp > 0 && mp <= 65535) ? mp : 8766
    }

    func resetCalibration() {
        relativeSpeed = 0.8
        relativeSmartAccel = false
        areaScale = 100
        offsetX = 0
        offsetY = 0
    }

    func s(_ en: String, _ fa: String) -> String {
        return lang == .fa ? fa : en
    }

    var layoutDirection: LayoutDirection {
        lang.isRTL ? .rightToLeft : .leftToRight
    }
}
