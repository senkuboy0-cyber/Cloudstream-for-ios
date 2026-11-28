import SwiftUI

// Metadata block under the action row: release line, runtime, age badge and
// the score in one wrapping row, followed by the expandable plot text.

struct DetailMetaInfo: View {
    @EnvironmentObject var theme: ThemeManager
    let meta: MetaDetails

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            metaRow
            if let description = meta.descriptionText, !description.isEmpty {
                ExpandableDescription(
                    text: description,
                    collapsedMaxLines: 3,
                    font: .system(size: 14),
                    lineHeight: 22,
                    textColor: DetailPalette.onBackground(theme.scheme)
                )
            }
        }
        .padding(.horizontal, 18)
    }

    private var hasMetaRow: Bool {
        releaseLine != nil || runtimeText != nil || ageBadge != nil || scoreText != nil
    }

    private var releaseLine: String? {
        DetailsFormat.releaseLine(releaseInfo: meta.releaseInfo, isEnded: meta.isEnded, isSeries: meta.isSeries)
    }

    private var runtimeText: String? {
        DetailsFormat.runtime(fromMinutes: meta.runtimeMinutes)
    }

    private var ageBadge: String? {
        let value = meta.ageRating?.trimmingCharacters(in: .whitespaces) ?? ""
        return value.isEmpty ? nil : value
    }

    private var scoreText: String? {
        DetailsFormat.scoreLabel(meta.score)
    }

    // A wrapping row is emulated with two stacked lines: the primary facts
    // first, the score second, keeping the 14pt gutters between chips.
    @ViewBuilder
    private var metaRow: some View {
        if hasMetaRow {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    if let releaseLine {
                        Text(releaseLine)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(DetailPalette.onBackground(theme.scheme))
                    }
                    if let runtimeText {
                        Text(runtimeText)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(DetailPalette.onBackground(theme.scheme))
                    }
                    if let ageBadge {
                        DetailMetaBadge(text: ageBadge)
                    }
                }

                if let scoreText {
                    HStack(spacing: 5) {
                        Text("IMDb")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(DetailPalette.onSurfaceVariant(theme.scheme))
                        Text(scoreText)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(DetailPalette.ratingYellow)
                    }
                }
            }
        }
    }
}

/// Small outlined pill used for age ratings; an optional secondary segment
/// splits the pill with a hairline divider.
struct DetailMetaBadge: View {
    @EnvironmentObject var theme: ThemeManager
    let text: String
    var secondaryText: String? = nil

    private var borderColor: Color {
        DetailPalette.onSurfaceVariant(theme.scheme).opacity(0.55)
    }

    var body: some View {
        HStack(spacing: 8) {
            badgeText(text)
            if let secondaryText {
                Rectangle()
                    .fill(borderColor)
                    .frame(width: 1, height: 12)
                badgeText(secondaryText)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(borderColor, lineWidth: 1)
        )
    }

    private func badgeText(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(DetailPalette.onSurfaceVariant(theme.scheme))
            .lineLimit(1)
    }
}
