import SwiftUI

// Section wrapper: a large title above body content, matching the details
// screen's typographic scale (20pt semibold on narrow widths).

/// Shared design tokens for the details screen, resolved from the app theme.
enum DetailPalette {
    /// Material "on background" — main text color.
    static func onBackground(_ scheme: CloudStreamColorScheme) -> Color {
        scheme.textColor
    }

    /// Material "on surface variant" — secondary text color.
    static func onSurfaceVariant(_ scheme: CloudStreamColorScheme) -> Color {
        scheme.grayTextColor
    }

    /// Material "surface variant" — subtle card/chip backgrounds.
    static func surfaceVariant(_ scheme: CloudStreamColorScheme) -> Color {
        scheme.iconGrayBackground
    }

    /// The yellow used by the rating store's score text.
    static let ratingYellow = Color(hex: 0xF5C518)
    /// Warm brown pill behind the "unavailable" flag.
    static let unavailableBackground = Color(hex: 0x5D4037, alpha: 0.8)
}

extension Color {
    init(hex: UInt32, alpha: Double) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

/// A titled section with consistent spacing between header and content.
struct DetailSection<Content: View>: View {
    let title: String
    var showHeader: Bool = true
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showHeader {
                DetailSectionTitle(title: title)
            }
            content()
        }
    }
}

/// The section header text itself, reusable on its own.
struct DetailSectionTitle: View {
    @EnvironmentObject var theme: ThemeManager
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: UIScreen.main.bounds.width >= 720 ? 22 : 20, weight: .semibold))
            .foregroundColor(DetailPalette.onBackground(theme.scheme))
    }
}
