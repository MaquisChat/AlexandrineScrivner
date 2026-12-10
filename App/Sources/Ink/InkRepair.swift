import Foundation
import PencilKit
import ScrivnerCore

/// The one way a session that is on disk is opened: by the list, when a session is tapped, and
/// when the app opens, for a session that was cut off. Both come through here, so that
/// media is put right the same way whichever of them gets to a session first.
@MainActor
enum InkRepair {
    /// Opens a session from its folder. Put handwriting pictures and an interrupted clip's
    /// header in order before the session controller repairs and checksums the files.
    static func open(_ folder: SessionFolder, locationOn: Bool, location: any LocationProviding,
                     inkFileNumbers: InkFileNumbers = InkFileNumbers()) throws -> SessionController {
        // A session whose record cannot be read is left for the controller to refuse, in its own words.
        if let manifest = try? SessionStore.load(folder), !SessionCheck.isFinished(manifest) {
            redrawPictures(in: folder, manifest: manifest)
            alignUnfinishedMovieDates(in: folder, manifest: manifest)
        }
        return try SessionController.open(
            folder, locationOn: locationOn, clock: SystemClock(), audio: StandInAudio(), location: location,
            ids: RandomIdSource(), inkFileNumbers: inkFileNumbers, audioLength: { StandInAudio.length(of: $0) },
            clipLength: { StandInVideo.length(of: $0) },
            rebuildInkPicture: { files, began, offset in
                guard let drawing = InkPicture.drawing(at: folder.url(forRelativePath: files.data)),
                      let picture = InkPicture.png(of: drawing, at: began, offset: offset) else { return false }
                do {
                    try InkPicture.replace([(picture, folder.url(forRelativePath: files.picture))])
                    return true
                } catch {
                    return false
                }
            }, inkStrokes: { InkPicture.found(at: $0) })
    }

    /// A first block may be on disk even when all the files in the saved record have checksums.
    static func hasUnlistedInk(in folder: SessionFolder, manifest: Manifest) -> Bool {
        SessionStore.unlistedInk(in: folder, manifest: manifest).contains { files in
            guard let drawing = InkPicture.found(at: folder.url(forRelativePath: files.data)),
                  !drawing.isEmpty else { return false }
            return drawing.allSatisfy { $0.bounds.count == 4 && $0.bounds.allSatisfy(\.isFinite) }
        }
    }

    /// A clip cut off during writing, even just after Stop, may have missed the writer's
    /// finish step. Correct its stand-in movie header before Core takes its checksum.
    private static func alignUnfinishedMovieDates(in folder: SessionFolder, manifest: Manifest) {
        let root = folder.url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let stopped = SessionController.stoppedClipFilesAwaitingChecksums(in: manifest).last
        for item in manifest.items {
            guard case .video(let placement, _, let reason, _, let file, nil, _) = item,
                  reason == nil || (reason == .stop && file == stopped),
                  Manifest.isTidyRelativePath(file) else { continue }
            let url = folder.url(forRelativePath: file).standardizedFileURL.resolvingSymlinksInPath()
            let components = url.pathComponents
            guard components.count > root.count, components.starts(with: root) else { continue }
            StandInVideo.alignMovieHeader(in: url, to: placement.at)
        }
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
