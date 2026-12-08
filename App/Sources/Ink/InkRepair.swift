import Foundation
import PencilKit
import ScrivnerCore

/// The one way a session that is on disk is opened: by the list, when a session is tapped, and
/// when the app opens, for a session that was cut off. Both come through here, so that
/// handwriting is put right the same way whichever of them gets to a session first.
@MainActor
enum InkRepair {
    /// Opens a session from its folder. One that was not finished first has the pictures of its
    /// handwriting drawn again from their drawing data; then the session controller brings each
    /// block's list of strokes back in line with the same data.
    static func open(_ folder: SessionFolder, locationOn: Bool, location: any LocationProviding) throws -> SessionController {
        // A session whose record cannot be read is left for the controller to refuse, in its own words.
        if let manifest = try? SessionStore.load(folder), !SessionCheck.isFinished(manifest) {
            redrawPictures(in: folder, manifest: manifest)
        }
        return try SessionController.open(
            folder, locationOn: locationOn, clock: SystemClock(), audio: StandInAudio(), location: location,
            ids: RandomIdSource(), audioLength: { StandInAudio.length(of: $0) },
            clipLength: { StandInVideo.length(of: $0) }, inkStrokes: { InkPicture.found(at: $0) })
    }

    /// Draws each handwriting block's picture again from its drawing data.
    ///
    /// The app writes a block's drawing data first and its picture second. If it is closed between
    /// the two, the picture shows less than the drawing holds, or more, after an erasure; and the
    /// drawing is what counts. A block whose drawing cannot be read, or holds no stroke, is left
    /// alone: the session controller deals with it. So is a block whose two files still match
    /// their checksums: nothing has touched them since the session was last finished. A picture
    /// that cannot be drawn or put in place is passed over, and the rest go on.
    ///
    /// Not for a finished session: its files have checksums and are never written again.
    static func redrawPictures(in folder: SessionFolder, manifest: Manifest) {
        for item in manifest.items {
            guard case .ink(let placement, _, let file, let sha256, let data, let dataSha256, _) = item,
                  Manifest.isTidyRelativePath(file), Manifest.isTidyRelativePath(data) else { continue }
            let pictureURL = folder.url(forRelativePath: file)
            let dataURL = folder.url(forRelativePath: data)
            if let sha256, let dataSha256,
               (try? SHA256Hex.ofFile(at: pictureURL)) == sha256, (try? SHA256Hex.ofFile(at: dataURL)) == dataSha256 {
                continue
            }
            guard let drawing = InkPicture.drawing(at: dataURL), !drawing.strokes.isEmpty else { continue }
            guard let picture = InkPicture.png(of: drawing, at: placement.at, offset: placement.utcOffset) else {
                Trace.note("ink: the picture " + file + " could not be drawn again")
                continue
            }
            do {
                // In one step: there is never a moment when the picture is missing or half written.
                try InkPicture.replace([(picture, pictureURL)])
                Trace.note("ink: drew the picture " + file + " again from its drawing (\(drawing.strokes.count) strokes)")
            } catch {
                Trace.note("ink: the picture " + file + " was drawn again but could not be put in place")
            }
        }
    }
}
