import ImageIO
import ScrivnerCore
import SwiftUI
import UIKit

/// One row of the page in the margin layout: its clock time in the margin, then what it is.
struct MarginRow: View {
    let row: PageRow
    @ObservedObject var session: SessionModel
    let onEdit: (PageRow) -> Void
    let onPlay: (PageRow) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(row.time)
                .font(Theme.ui(12))
                .monospacedDigit()
                .foregroundStyle(Theme.secondary)
                .frame(width: MarginRow.marginWidth(for: session.style), alignment: .trailing)
                .padding(.top, timeInset)
                .accessibilityLabel("At \(row.time)")
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The margin is a little wider when times carry "am" or "pm".
    static func marginWidth(for style: ClockStyle) -> CGFloat {
        // Grows with the text size, up to a point: at the very largest sizes the times wrap instead.
        min(Theme.scaled(style == .twelveHour ? 66 : 58), 110)
    }

    /// Sets the small time level with the first line of what is beside it.
    private var timeInset: CGFloat {
        switch row.content {
        case .text: return 5
        case .photo: return 2
        case .marker, .video, .ink: return 0
        }
    }

    @ViewBuilder
    private var content: some View {
        switch row.content {
        case .marker(let text):
            MarkerLine(text: text, type: row.markerType)
        case .text(let text, let edited):
            NoteText(text: text, edited: edited, size: 18) { onEdit(row) }
        case .photo(let file):
            PhotoThumbnail(url: session.url(for: file), side: 132)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel("Photo taken at \(row.time)")
                .accessibilityIdentifier("photo-row")
        case .video(_, let length, let note):
            ClipRow(row: row, length: length, note: note) { onPlay(row) }
        case .ink(let file, let width, let height):
            InkRowPicture(url: session.url(for: file), width: width, height: height)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel("Handwriting from \(row.time)")
                .accessibilityIdentifier("ink-row")
        }
    }
}

/// A note on the page. Tapping it opens it for editing.
struct NoteText: View {
    let text: String
    let edited: Bool
    let size: CGFloat
    let onEdit: () -> Void

    var body: some View {
        Button(action: onEdit) {
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(Theme.note(size))
                    .lineSpacing(4)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if edited {
                    Text("edited")
                        .font(Theme.ui(11))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("note")
        .accessibilityHint("Opens the note for editing")
    }
}

/// A line the recorder wrote itself: "Recording started · local time, UTC+5:45".
struct MarkerLine: View {
    let text: String
    let type: MarkerType?

    /// Lines about the recording itself are drawn in the recording red with a dot. Lines about
    /// location, or about a clip that ended, are not: the audio carried on through those.
    private var isAboutRecording: Bool {
        switch type {
        case .recordingStarted?, .paused?, .resumed?, .stopped?, .interrupted?: return true
        case .locationOff?, .locationOn?, .clipEnded?, nil: return false
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            if isAboutRecording {
                Circle()
                    .fill(Theme.recording)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(Theme.ui(12, .semibold))
                .foregroundStyle(isAboutRecording ? Theme.recording : Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                // The words come first; the rule takes what is left of the line.
                .layoutPriority(1)
                .accessibilityIdentifier("marker")
            Rectangle()
                .fill(Theme.rule)
                .frame(height: 1)
                .accessibilityHidden(true)
        }
    }
}

/// A photo from the session folder, shown small. Decoded once, at the size it is shown.
struct PhotoThumbnail: View {
    let url: URL
    let side: CGFloat
    var square = false

    var body: some View {
        Group {
            if let image = ThumbnailCache.image(for: url, side: side) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Theme.thumbnail
                    .overlay(Image(systemName: "photo").foregroundStyle(Theme.secondary))
            }
        }
        .frame(width: side, height: square ? side : side * 0.75)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.rule))
    }
}

/// A handwriting block on the page: its picture, dark ink on a white card in both appearances,
/// at the size it was written and never wider than the page.
struct InkRowPicture: View {
    let url: URL
    let width: Double
    let height: Double

    var body: some View {
        Group {
            if let image = InkPictureCache.image(for: url) {
                Image(uiImage: image)
                    .resizable()
            } else {
                Color.white
                    .overlay(Image(systemName: "pencil.tip").foregroundStyle(Color.gray))
            }
        }
        .aspectRatio(CGSize(width: max(width, 1), height: max(height, 1)), contentMode: .fit)
        .frame(maxWidth: width, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.rule))
    }
}

/// The pictures of handwriting blocks, kept in memory while the page is open. A block that is
/// changed has its picture replaced on disk under the same name, so a picture is remembered
/// together with when its file was last written.
enum InkPictureCache {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(for url: URL) -> UIImage? {
        let written = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
        guard let written else { return nil }
        let key = "\(url.path)#\(written.timeIntervalSince1970)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

/// Small versions of photos, kept in memory while the page is open.
enum ThumbnailCache {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(for url: URL, side: CGFloat) -> UIImage? {
        let key = "\(url.path)#\(Int(side))" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(side * 3),
        ]
        guard let pixels = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: pixels)
        cache.setObject(image, forKey: key)
        return image
    }
}
