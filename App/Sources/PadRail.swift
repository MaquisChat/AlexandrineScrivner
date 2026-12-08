import SwiftUI

/// The capture buttons down the left edge, where the screen is wide enough for them (an iPad
/// held either way): Photo and Video at the top, Hide at the bottom, above the keyboard when it
/// is up. They are the same buttons, with the same names, as at the foot of an iPhone's screen.
struct PadRail: View {
    @ObservedObject var session: SessionModel
    let actions: SessionActions

    static let width: CGFloat = 104

    var body: some View {
        VStack(spacing: 12) {
            RailButton(title: "Photo", systemImage: "camera", identifier: "photo", label: "Take photo") {
                session.takePhoto()
            }
            RailButton(title: session.isClipRecording ? "Stop clip" : "Video",
                       systemImage: session.isClipRecording ? "stop.fill" : "video", identifier: "video",
                       label: session.isClipRecording ? "Stop clip" : "Record video",
                       alarm: session.isClipRecording, action: actions.video)
                .accessibilityValue(session.screenIsKeptAwake ? "screen kept awake" : "")
            Spacer(minLength: 0)
            Button(action: actions.hide) {
                VStack(spacing: 4) {
                    Image(systemName: "eye.slash")
                        .font(Theme.ui(22))
                    Text("Hide")
                        .font(Theme.ui(12, .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(width: 72, height: 72)
                .foregroundStyle(Theme.onInk)
                .background(Theme.ink)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            .accessibilityIdentifier("hide")
            .accessibilityLabel("Hide")
        }
        .padding(.vertical, 16)
        .frame(width: Self.width)
        // Takes the height it is given and no more: where the room above the keyboard is short
        // the buttons keep their size and the 16 points above and below them give way.
        .frame(minHeight: 0, maxHeight: .infinity)
        .background(Theme.strip)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.rule).frame(width: 1) }
    }
}

/// A button on the rail: its symbol over its name.
private struct RailButton: View {
    let title: String
    let systemImage: String
    let identifier: String
    let label: String
    /// Filled in the warning red: the Video button while a clip records.
    var alarm = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(Theme.ui(22))
                Text(title)
                    .font(Theme.ui(12, .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: 72, height: 64)
            .foregroundStyle(alarm ? Color.white : Theme.ink)
            .background(alarm ? Theme.alarm : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(alarm ? Theme.alarm : Theme.outline))
        }
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(label)
    }
}
