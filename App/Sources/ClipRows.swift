import ScrivnerCore
import SwiftUI

/// What a clip's row says aloud and to the walkthrough, the same in both layouts: when it was
/// made and anything worth knowing about it as its label, and its length as its value.
enum ClipWords {
    static func label(time: String, note: String?, isStillRecording: Bool) -> String {
        if isStillRecording {
            // Core's note for a clip that has not ended is "still recording", with "no sound" before it if so.
            let silent = note?.contains("no sound") ?? false
            return "Video clip recording since \(time)" + (silent ? ", no sound" : "")
        }
        return "Video clip made at \(time)" + (note.map { ", \($0)" } ?? "")
    }
}

/// A video clip in the margin layout: a dark box with a play button and its length once it is
/// finished, or an outlined box that says it is recording.
struct ClipRow: View {
    let row: PageRow
    let length: String?
    let note: String?
    let onPlay: () -> Void

    var body: some View {
        if row.isStillRecording {
            HStack(spacing: 8) {
                Circle()
                    .fill(Theme.recording)
                    .frame(width: 8, height: 8)
                Text(note?.contains("no sound") ?? false ? "Video clip recording · no sound" : "Video clip recording")
                    .font(Theme.ui(13, .semibold))
                    .foregroundStyle(Theme.recording)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.recording, lineWidth: 1))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ClipWords.label(time: row.time, note: note, isStillRecording: true))
            .accessibilityIdentifier("clip-row")
        } else {
            Button(action: onPlay) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 12) {
                        Image(systemName: "play.circle")
                            .font(.system(size: 30))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Video clip")
                                .font(Theme.ui(15, .semibold))
                            if let length {
                                Text(length)
                                    .font(Theme.ui(13))
                                    .monospacedDigit()
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 84)
                    .background(Color(red: 0.11, green: 0.106, blue: 0.098))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.rule))
                    if let note {
                        Text(note)
                            .font(Theme.ui(12))
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ClipWords.label(time: row.time, note: note, isStillRecording: false))
            .accessibilityValue(length ?? "")
            .accessibilityHint("Plays the clip")
            .accessibilityIdentifier("clip-row")
        }
    }
}

/// A video clip in the plain layout: a small dark square beside the text, with its time, its
/// length and anything worth knowing about it underneath.
struct ClipThumbnail: View {
    let row: PageRow
    let length: String?
    let note: String?
    let onPlay: () -> Void

    var body: some View {
        if row.isStillRecording {
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Theme.recording, lineWidth: 1)
                    .frame(width: 76, height: 76)
                    .overlay(Circle().fill(Theme.recording).frame(width: 10, height: 10))
                caption(note?.contains("no sound") ?? false ? "recording, no sound" : "recording", colour: Theme.recording)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ClipWords.label(time: row.time, note: note, isStillRecording: true))
            .accessibilityIdentifier("clip-row")
        } else {
            Button(action: onPlay) {
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(red: 0.11, green: 0.106, blue: 0.098))
                        .frame(width: 76, height: 76)
                        .overlay(Image(systemName: "play.fill").foregroundStyle(Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.rule))
                    caption([row.time, length].compactMap { $0 }.joined(separator: " · "), colour: Theme.secondary)
                    if let note {
                        caption(note, colour: Theme.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ClipWords.label(time: row.time, note: note, isStillRecording: false))
            .accessibilityValue(length ?? "")
            .accessibilityHint("Plays the clip")
            .accessibilityIdentifier("clip-row")
        }
    }

    private func caption(_ text: String, colour: Color) -> some View {
        Text(text)
            .font(Theme.ui(12))
            .monospacedDigit()
            .foregroundStyle(colour)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 110)
    }
}
