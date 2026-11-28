import SwiftUI

// Plot text that collapses to a fixed number of lines with a "Show more"
// toggle, only shown when the text actually overflows. An invisible
// full-height copy measures the ideal text height to detect the overflow.

struct ExpandableDescription: View {
    @EnvironmentObject var theme: ThemeManager
    let text: String
    var collapsedMaxLines: Int = 3
    var font: Font = .system(size: 14)
    var lineHeight: CGFloat = 22
    var textColor: Color?

    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var collapsedHeight: CGFloat = 0

    private var canExpand: Bool { fullHeight > collapsedHeight + 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(font)
                .foregroundColor(textColor ?? DetailPalette.onSurfaceVariant(theme.scheme))
                .lineSpacing(lineSpacing)
                .lineLimit(expanded ? nil : collapsedMaxLines)
                .background(measuredCollapsed)
                .background(measuredFull)

            if canExpand {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        expanded.toggle()
                    }
                } label: {
                    Text(expanded ? "Show less" : "Show more")
                        .font(.system(size: 14))
                        .foregroundColor(DetailPalette.onSurfaceVariant(theme.scheme))
                }
                .buttonStyle(.plain)
            }
        }
        .onChange(of: text) { _ in
            expanded = false
            fullHeight = 0
            collapsedHeight = 0
        }
    }

    private var lineSpacing: CGFloat { max(0, lineHeight - 14) }

    // Invisible unconstrained copy: reports the height the text really needs.
    private var measuredFull: some View {
        Text(text)
            .font(font)
            .lineSpacing(lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .background(GeometryReader { geo in
                Color.clear.preference(key: DescriptionFullHeightKey.self, value: geo.size.height)
            })
            .onPreferenceChange(DescriptionFullHeightKey.self) { fullHeight = $0 }
    }

    // The collapsed copy reports what the limited height is.
    private var measuredCollapsed: some View {
        Text(text)
            .font(font)
            .lineSpacing(lineSpacing)
            .lineLimit(collapsedMaxLines)
            .hidden()
            .background(GeometryReader { geo in
                Color.clear.preference(key: DescriptionCollapsedHeightKey.self, value: geo.size.height)
            })
            .onPreferenceChange(DescriptionCollapsedHeightKey.self) { collapsedHeight = $0 }
    }
}

private struct DescriptionFullHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct DescriptionCollapsedHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
