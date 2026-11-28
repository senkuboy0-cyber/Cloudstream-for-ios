import SwiftUI

// Cast rail: circular avatars with initials fallback, name and role beneath.

struct DetailCastSection: View {
    @EnvironmentObject var theme: ThemeManager
    let cast: [MetaPerson]

    private let avatarSize: CGFloat = 80
    private let itemWidth: CGFloat = 92
    private let gap: CGFloat = 16

    var body: some View {
        DetailSection(title: "Cast") {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: gap) {
                    ForEach(cast) { person in
                        CastItem(person: person, avatarSize: avatarSize, itemWidth: itemWidth)
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }
}

/// One cast entry: 80pt circle, initials drawn when no photo exists, one
/// line each for name and role.
private struct CastItem: View {
    @EnvironmentObject var theme: ThemeManager
    let person: MetaPerson
    let avatarSize: CGFloat
    let itemWidth: CGFloat

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(DetailPalette.surfaceVariant(theme.scheme))

                if person.photo.isNilOrEmpty {
                    Text(person.initials)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(DetailPalette.onSurfaceVariant(theme.scheme))
                } else {
                    AsyncPosterImage(url: person.photo)
                }
            }
            .frame(width: avatarSize, height: avatarSize)
            .clipShape(Circle())

            Text(person.name)
                .font(.system(size: 14))
                .foregroundColor(DetailPalette.onBackground(theme.scheme))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: itemWidth)

            if let role = person.role, !role.isEmpty {
                Text(role)
                    .font(.system(size: 12))
                    .foregroundColor(DetailPalette.onSurfaceVariant(theme.scheme))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: itemWidth)
            }
        }
    }
}

private extension Optional where Wrapped == String {
    var isNilOrEmpty: Bool {
        switch self {
        case .none: return true
        case .some(let value): return value.isEmpty
        }
    }
}
