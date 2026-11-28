import SwiftUI

// Brown "unavailable" flag for episodes that have not aired yet.

struct EpisodeAvailabilityBadge: View {
    /// Air date in epoch milliseconds; nil means no date was given.
    let releasedMs: Double?
    let available: Bool

    /// An entry is flagged when the source marked it unavailable or its air
    /// date is still in the future.
    private var shouldShow: Bool {
        if !available { return true }
        guard let releasedMs else { return false }
        return releasedMs > Date().timeIntervalSince1970 * 1000
    }

    var body: some View {
        if shouldShow {
            Text("UNAVAILABLE")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(DetailPalette.unavailableBackground)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .lineLimit(1)
        }
    }
}
