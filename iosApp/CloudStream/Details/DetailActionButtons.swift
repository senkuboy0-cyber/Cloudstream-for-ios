import SwiftUI
import UIKit

// Action row under the hero: a full-width pill for play plus circular icon
// actions that fan out of a trailing "more" button with an animated reveal.
// Haptic feedback fires on every icon tap.

/// One circular secondary action.
struct DetailSecondaryAction: Identifiable {
    let label: String
    let icon: String       // SF Symbol name
    let active: Bool
    let onClick: () -> Void
    let onLongClick: (() -> Void)?

    init(label: String, icon: String, active: Bool = false,
         onClick: @escaping () -> Void, onLongClick: (() -> Void)? = nil) {
        self.label = label
        self.icon = icon
        self.active = active
        self.onClick = onClick
        self.onLongClick = onLongClick
    }

    var id: String { label }
}

struct DetailActionButtons: View {
    @EnvironmentObject var theme: ThemeManager
    let playLabel: String
    let playEnabled: Bool
    let secondaryActions: [DetailSecondaryAction]
    var onPlayClick: () -> Void

    /// 0 = collapsed, 1 = fully expanded; drives the reveal animation.
    @State private var expanded = false
    private let buttonHeight: CGFloat = 52

    var body: some View {
        HStack(spacing: 0) {
            playPill

            ForEach(Array(secondaryActions.enumerated()), id: \.element.id) { _, action in
                let progress = menuProgress
                Spacer().frame(width: 12 * progress)
                Box(width: buttonHeight * progress, height: buttonHeight) {
                    if progress > 0.01 {
                        DetailIconAction(
                            icon: action.icon,
                            active: action.active,
                            progress: progress,
                            size: buttonHeight
                        ) {
                            action.onClick()
                        } onLongClick: {
                            action.onLongClick?()
                        }
                    }
                }
            }

            if !secondaryActions.isEmpty {
                Spacer().frame(width: 12 * menuProgress)
                moreButton
            }
        }
        .frame(maxWidth: 420)
        .frame(height: buttonHeight)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.24), value: expanded)
    }

    private var menuProgress: CGFloat { expanded ? 1 : 0 }

    // The play pill: white in dark themes (on-background), disabled state
    // dims it and the label. Long-press is not offered.
    private var playPill: some View {
        Button(action: onPlayClick) {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                Text(playLabel)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity)
            .frame(height: buttonHeight)
        }
        .foregroundColor(playEnabled
            ? theme.scheme.blackBackground
            : theme.scheme.textColor.opacity(0.38))
        .background(playEnabled
            ? theme.scheme.textColor
            : DetailPalette.surfaceVariant(theme.scheme))
        .clipShape(Capsule())
        .disabled(!playEnabled)
        .accessibilityLabel(playLabel)
    }

    // The trailing circle that fans the secondary actions in and out.
    private var moreButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            expanded.toggle()
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 24, weight: .semibold))
                .rotationEffect(.degrees(90 * menuProgress))
                .foregroundColor(expanded
                    ? theme.scheme.blackBackground
                    : theme.scheme.textColor)
                .frame(width: buttonHeight, height: buttonHeight)
                .background(expanded
                    ? theme.scheme.textColor
                    : DetailPalette.surfaceVariant(theme.scheme).opacity(0.82))
                .clipShape(Circle())
        }
        .accessibilityLabel("More actions")
    }
}

/// One circular icon action with a scale-in reveal driven by the menu's
/// progress. Active actions invert the colors.
private struct DetailIconAction: View {
    @EnvironmentObject var theme: ThemeManager
    let icon: String
    let active: Bool
    let progress: CGFloat
    let size: CGFloat
    let onClick: () -> Void
    let onLongClick: (() -> Void)?

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onClick()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 21))
                .foregroundColor(active
                    ? theme.scheme.blackBackground
                    : theme.scheme.textColor)
                .frame(width: size, height: size)
                .background(active
                    ? theme.scheme.textColor
                    : DetailPalette.surfaceVariant(theme.scheme))
                .clipShape(Circle())
        }
        .scaleEffect(0.86 + 0.14 * progress)
        .opacity(progress)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4).onEnded { _ in
                if let onLongClick {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    onLongClick()
                }
            }
        )
        .accessibilityLabel(icon)
    }
}

/// Minimal fixed-size box so collapsed items leave no hit-test area.
private struct Box<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .frame(width: width, height: height)
            .clipped()
    }
}

// MARK: - High-level action set

/// The standard set: play pill + shuffle + watched toggle + library toggle.
struct DetailActions: View {
    @EnvironmentObject var theme: ThemeManager
    let playLabel: String
    let isSaved: Bool
    let isWatched: Bool
    let shuffleActive: Bool
    let onPlayClick: () -> Void
    let onShuffleClick: (() -> Void)?
    let onWatchedClick: () -> Void
    let onSaveClick: () -> Void
    let onSaveLongClick: (() -> Void)?

    var body: some View {
        DetailActionButtons(
            playLabel: playLabel,
            playEnabled: true,
            secondaryActions: {
                var actions: [DetailSecondaryAction] = []
                if let onShuffleClick {
                    actions.append(
                        DetailSecondaryAction(
                            label: shuffleActive ? "Stop shuffle" : "Random episode",
                            icon: "shuffle",
                            active: shuffleActive,
                            onClick: onShuffleClick
                        )
                    )
                }
                actions.append(
                    DetailSecondaryAction(
                        label: isWatched ? "Mark unwatched" : "Mark watched",
                        icon: isWatched ? "checkmark.circle.fill" : "checkmark.circle",
                        active: isWatched,
                        onClick: onWatchedClick
                    )
                )
                actions.append(
                    DetailSecondaryAction(
                        label: isSaved ? "Remove from library" : "Add to library",
                        icon: isSaved ? "checkmark" : "plus",
                        active: isSaved,
                        onClick: onSaveClick,
                        onLongClick: onSaveLongClick
                    )
                )
                return actions
            }(),
            onPlayClick: onPlayClick
        )
    }
}
