import SwiftUI

/// The small camera view that floats over the page while a video clip records. In this version
/// there is no camera behind it, so it says what it is; stage 1c puts the live picture here.
struct CameraTile: View {
    static let fullSize = CGSize(width: 118, height: 158)
    /// How far the tile keeps from the edges of the area the page is written in.
    static let inset: CGFloat = 14

    /// The clip's running length, as "0:23".
    let counter: String
    /// False while nothing the microphone hears may go into the clip.
    let soundIsLive: Bool
    let size: CGSize
    /// Whether the clip has anything on disk yet. Told to the automatic walkthrough only.
    var isOnDisk = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(red: 0.11, green: 0.106, blue: 0.098))
            VStack(spacing: 5) {
                Image(systemName: "video")
                    .font(.system(size: size.width < 100 ? 16 : 22))
                Text("Stand-in camera")
                    .font(.system(size: size.width < 100 ? 9 : 11, weight: .semibold))
                Text("Drag to move")
                    .font(.system(size: size.width < 100 ? 8 : 10))
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.white.opacity(0.78))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 4) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 6, height: 6)
                Text(soundIsLive ? counter : "\(counter) · no sound")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(Color.white)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Theme.alarm)
            .clipShape(Capsule())
            .padding(6)
        }
        .frame(width: size.width, height: size.height)
        .shadow(color: Color.black.opacity(0.22), radius: 10, y: 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stand-in camera view, recording \(counter)\(soundIsLive ? "" : ", no sound"). Drag to move.")
        .accessibilityValue(isOnDisk ? "on disk" : "")
        .accessibilityIdentifier("camera-tile")
    }

    /// The tile's size in an area: full size, or two thirds where the area is too low for that.
    static func size(in area: CGRect) -> CGSize {
        area.height < fullSize.height + 2 * inset
            ? CGSize(width: (fullSize.width * 2 / 3).rounded(), height: (fullSize.height * 2 / 3).rounded())
            : fullSize
    }

    /// Where the tile's centre is, for a place given as a unit point inside the area: (1, 0) is
    /// the top right corner, which is where it starts.
    static func centre(for anchor: UnitPoint, in area: CGRect) -> CGPoint {
        let tile = Self.size(in: area)
        let rangeX = max(0, area.width - tile.width - 2 * inset)
        let rangeY = max(0, area.height - tile.height - 2 * inset)
        return CGPoint(x: area.minX + inset + anchor.x * rangeX + tile.width / 2,
                       y: area.minY + inset + anchor.y * rangeY + tile.height / 2)
    }

    /// The place, as a unit point, that puts the tile's centre nearest to `centre` while keeping
    /// the whole tile inside the area.
    static func anchor(forCentre centre: CGPoint, in area: CGRect) -> UnitPoint {
        let tile = Self.size(in: area)
        let rangeX = max(0, area.width - tile.width - 2 * inset)
        let rangeY = max(0, area.height - tile.height - 2 * inset)
        func unit(_ value: CGFloat, _ range: CGFloat) -> CGFloat {
            range > 0 ? min(1, max(0, value / range)) : 0
        }
        return UnitPoint(x: unit(centre.x - area.minX - inset - tile.width / 2, rangeX),
                         y: unit(centre.y - area.minY - inset - tile.height / 2, rangeY))
    }
}

/// The area the page is written in: what is left of the screen below the header and above the
/// keyboard and the buttons. Each layout reports it; the session screen keeps the tile inside it.
struct WritingAreaKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

extension View {
    /// Reports this view's frame, less its own safe-area insets (which is what the keyboard and
    /// a strip of buttons laid over its foot take), as the area the page is written in.
    func reportsWritingArea() -> some View {
        background(GeometryReader { proxy in
            let frame = proxy.frame(in: .named("session"))
            let insets = proxy.safeAreaInsets
            Color.clear.preference(key: WritingAreaKey.self, value: CGRect(
                x: frame.minX + insets.leading, y: frame.minY + insets.top,
                width: max(0, frame.width - insets.leading - insets.trailing),
                height: max(0, frame.height - insets.top - insets.bottom)))
        })
    }
}
