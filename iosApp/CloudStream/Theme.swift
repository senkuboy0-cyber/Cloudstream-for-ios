import SwiftUI

// Exact port of the CloudStream theme system (colors.xml + shared Palette.kt).
// UI/UX must stay identical to the Android app.

enum CloudStreamThemeMode: String, CaseIterable, Identifiable {
    case dark = "Dark"
    case black = "Black"
    case amoled = "Amoled"
    case amoledLight = "Amoled Light"
    case light = "Light"
    case dracula = "Dracula"
    case lavender = "Lavender"
    case silentBlue = "Silent Blue"

    var id: String { rawValue }
}

struct CloudStreamColorScheme {
    let primaryGrayBackground: Color
    let blackBackground: Color
    let iconGrayBackground: Color
    let boxItemBackground: Color
    let textColor: Color
    let grayTextColor: Color
    let searchBarBackground: Color
    let accent: Color
}

enum CloudStreamTheme {
    // Primary accent palette — exact hex values from the Android app
    // (shared/theme/Palette.kt, CloudStreamPrimaryColor).
    static let primaryColors: [(name: String, hex: UInt32)] = [
        ("Normal", 0x3D50FA),
        ("Blue", 0x5664B7),
        ("Purple", 0x6200EA),
        ("Green", 0x00BFA5),
        ("Green Apple", 0x48E484),
        ("Red", 0xD50000),
        ("Banana", 0xE4D448),
        ("Party", 0xEA596E),
        ("Pink", 0xFF1493),
        ("Carnation Pink", 0xBD5DA5),
        ("Maroon", 0x451010),
        ("Dark Green", 0x004500),
        ("Navy Blue", 0x000080),
        ("Grey", 0x515151),
        ("White", 0xFFFFFF),
        ("Brown", 0x622C00),
        ("Orange", 0xCE8500),
        ("Dandelion Yellow", 0xF5BB00),
        ("Cool Blue", 0x408CAC),
        ("Lavender", 0x6F55AF),
    ]

    // Exact hex values from the Android app colors.xml.
    static func scheme(for mode: String) -> CloudStreamColorScheme {
        switch mode.lowercased() {
        case "amoled":
            return CloudStreamColorScheme(
                primaryGrayBackground: Color(hex: 0x121212),
                blackBackground: Color(hex: 0x000000),
                iconGrayBackground: Color(hex: 0x121212),
                boxItemBackground: Color(hex: 0x161616),
                textColor: Color(hex: 0xE9EAEE),
                grayTextColor: Color(hex: 0x9BA0A4),
                searchBarBackground: Color(hex: 0x303135),
                accent: accentColor(for: mode)
            )
        case "amoled light", "amoledlight":
            return CloudStreamColorScheme(
                primaryGrayBackground: Color(hex: 0x121213),
                blackBackground: Color(hex: 0x000000),
                iconGrayBackground: Color(hex: 0x121213),
                boxItemBackground: Color(hex: 0x1A1A1B),
                textColor: Color(hex: 0xE9EAEE),
                grayTextColor: Color(hex: 0x9BA0A4),
                searchBarBackground: Color(hex: 0x303135),
                accent: accentColor(for: mode)
            )
        case "light":
            return CloudStreamColorScheme(
                primaryGrayBackground: Color(hex: 0xF1F1F1),
                blackBackground: Color(hex: 0xFFFFFF),
                iconGrayBackground: Color(hex: 0xEEEEEE),
                boxItemBackground: Color(hex: 0xEEEEEE),
                textColor: Color(hex: 0x202125),
                grayTextColor: Color(hex: 0x5F6267),
                searchBarBackground: Color(hex: 0xD8D8D8),
                accent: accentColor(for: mode)
            )
        case "dracula":
            return CloudStreamColorScheme(
                primaryGrayBackground: Color(hex: 0x414450),
                blackBackground: Color(hex: 0x282A36),
                iconGrayBackground: Color(hex: 0x44475A),
                boxItemBackground: Color(hex: 0x373844),
                textColor: Color(hex: 0xF8F8F2),
                grayTextColor: Color(hex: 0x6272A4),
                searchBarBackground: Color(hex: 0x44475A),
                accent: accentColor(for: mode)
            )
        case "lavender":
            return CloudStreamColorScheme(
                primaryGrayBackground: Color(hex: 0xF7EEFC),
                blackBackground: Color(hex: 0xFDF0FB),
                iconGrayBackground: Color(hex: 0xB794F6),
                boxItemBackground: Color(hex: 0xF8F5FF),
                textColor: Color(hex: 0x2D1B47),
                grayTextColor: Color(hex: 0x9AB3FF),
                searchBarBackground: Color(hex: 0xEDE0F7),
                accent: accentColor(for: mode)
            )
        case "silent blue", "silentblue":
            return CloudStreamColorScheme(
                primaryGrayBackground: Color(hex: 0x282F49),
                blackBackground: Color(hex: 0x151A30),
                iconGrayBackground: Color(hex: 0x3A446A),
                boxItemBackground: Color(hex: 0x3A446A),
                textColor: Color(hex: 0xE0E1F3),
                grayTextColor: Color(hex: 0x7B83B0),
                searchBarBackground: Color(hex: 0x3A446A),
                accent: accentColor(for: mode)
            )
        case "black":
            return CloudStreamColorScheme(
                primaryGrayBackground: Color(hex: 0x0D0D0D),
                blackBackground: Color(hex: 0x000000),
                iconGrayBackground: Color(hex: 0x141414),
                boxItemBackground: Color(hex: 0x161616),
                textColor: Color(hex: 0xE9EAEE),
                grayTextColor: Color(hex: 0x9BA0A4),
                searchBarBackground: Color(hex: 0x252528),
                accent: accentColor(for: mode)
            )
        default: // Dark (AppTheme / Black #111111)
            return CloudStreamColorScheme(
                primaryGrayBackground: Color(hex: 0x2B2C30),
                blackBackground: Color(hex: 0x111111),
                iconGrayBackground: Color(hex: 0x1C1C20),
                boxItemBackground: Color(hex: 0x161616),
                textColor: Color(hex: 0xE9EAEE),
                grayTextColor: Color(hex: 0x9BA0A4),
                searchBarBackground: Color(hex: 0x303135),
                accent: accentColor(for: mode)
            )
        }
    }

    private static func accentColor(for mode: String) -> Color {
        let rawIndex = Int(Kotlin.shared.api.settings.primaryColorIndex)
        let index = max(0, rawIndex)
        return Color(hex: primaryColors[index].hex)
    }

    /// Ongoing / subscribe red — colorOngoing #F53B66
    static let ongoing = Color(hex: 0xF53B66)
    /// Dub color background — #3B65F5
    static let dub = Color(hex: 0x3B65F5)
    /// Sub color background — #F53B66
    static let sub = Color(hex: 0xF53B66)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }
}

/// Observable theme holder so setting changes re-render the whole app.
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()

    @Published var mode: String
    @Published var primaryColorIndex: Int

    private init() {
        let api = Kotlin.shared.api
        mode = api.settings.appTheme
        primaryColorIndex = Int(api.settings.primaryColorIndex)
    }

    var scheme: CloudStreamColorScheme {
        var s = CloudStreamTheme.scheme(for: mode)
        s = CloudStreamColorScheme(
            primaryGrayBackground: s.primaryGrayBackground,
            blackBackground: s.blackBackground,
            iconGrayBackground: s.iconGrayBackground,
            boxItemBackground: s.boxItemBackground,
            textColor: s.textColor,
            grayTextColor: s.grayTextColor,
            searchBarBackground: s.searchBarBackground,
            accent: Color(hex: CloudStreamTheme.primaryColors[max(0, primaryColorIndex)].hex)
        )
        return s
    }

    func save() {
        let api = Kotlin.shared.api
        api.settings.appTheme = mode
        api.settings.primaryColorIndex = Int32(primaryColorIndex)
    }
}
