import ScrivnerCore
import SwiftUI
import UIKit

/// A handwriting block on the page: its picture, at the size it was written. On an iPad, tapping
/// it opens it in the writing area at the foot of the page, to be added to or erased from; the
/// row stays where it is, and says so, until that is done. An iPhone shows it and no more.
struct InkRow: View {
    let row: PageRow
    @ObservedObject var session: SessionModel

    var body: some View {
        if case .ink(let file, let width, let height) = row.content {
            let changing = session.changingInkId == row.id
            let picture = InkPictureView(url: session.url(for: file), width: width, height: height,
                                         version: session.inkVersion, note: changing ? "Being changed below" : nil)
            if session.offersHandwriting {
                Button {
                    session.changeInk(id: row.id)
                } label: {
                    picture
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Handwriting made at \(row.time)")
                .accessibilityValue(changing ? "being changed" : "")
                .accessibilityHint(changing ? "" : "Opens it to change it")
                .accessibilityIdentifier("ink-row")
            } else {
                picture
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel("Handwriting made at \(row.time)")
                    .accessibilityIdentifier("ink-row")
            }
        }
    }
}

/// A block's picture: dark ink on a white card in both appearances, at the size it was written,
/// made smaller only where the page is narrower than the block, and never cut off.
struct InkPictureView: View {
    let url: URL
    let width: Double
    let height: Double
    /// Goes up whenever handwriting is written to disk, so that a block that was changed is read again.
    let version: Int
    /// A few words laid over the top left corner: that the block is being changed.
    var note: String?

    var body: some View {
        // A white card of the row's size, with the picture fitted whole inside it. While a block is
        // being changed its row keeps the size it had, and the picture may already be another shape.
        Color.white
            .aspectRatio(CGSize(width: max(width, 1), height: max(height, 1)), contentMode: .fit)
            .frame(maxWidth: CGFloat(width), alignment: .leading)
            .overlay(alignment: .topLeading) {
                if let image = InkPictureCache.image(for: url) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "pencil.tip")
                        .foregroundStyle(Color.gray)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(note == nil ? Theme.rule : Theme.accent, lineWidth: note == nil ? 1 : 2))
            // The words keep their own size and begin at the picture's left edge, so that on a
            // small block they run out over the empty page to its right and are never squeezed.
            .overlay(alignment: .topLeading) {
                if let note {
                    Text(note)
                        .font(Theme.ui(11, .semibold))
                        .foregroundStyle(Theme.onInk)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.accent)
                        .clipShape(Capsule())
                        .padding(6)
                }
            }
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
