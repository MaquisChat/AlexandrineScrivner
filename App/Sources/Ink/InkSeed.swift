import Foundation
import PencilKit
import ScrivnerCore
import UIKit

#if targetEnvironment(simulator)
/// A session that already holds handwriting, made by code. An iPhone shows handwriting but offers
/// no way to make any, so the automatic walkthrough that looks at handwriting on an iPhone needs
/// a session with some in it. Simulator builds only: on a real iPhone or iPad there is nothing here.
@MainActor
enum InkSeed {
    /// Makes a session for a walk. With `drawingOnly`, the first drawing reaches disk before the
    /// app has written a picture or listed the block. A failed setup leaves no session behind.
    static func makeSession(in root: URL, drawingOnly: Bool = false) {
        let clock = SystemClock()
        let title = drawingOnly ? "Handwriting saved before its page" : "Seeded handwriting"
        let controller: SessionController
        do {
            controller = try SessionController.start(
                title: title, participants: [], researcher: nil, device: ThisDevice.info, locationOn: false,
                in: root, clock: clock, audio: StandInAudio(), location: StandInLocation(isOn: false), ids: RandomIdSource())
        } catch {
            Trace.note("seeded ink: no session was made, because one could not be started")
            return
        }
        if let failure = fill(controller, clock: clock, drawingOnly: drawingOnly) {
            // Nothing half made is left where the list, or the checker, would find it.
            try? FileManager.default.removeItem(at: controller.folder.url)
            Trace.note("seeded ink: no session was left, because " + failure)
        } else {
            Trace.note(drawingOnly ? "seeded ink: saved only the drawing" : "seeded ink: saved a finished block")
        }
    }

    /// Writes the notes and the block, then stops the session. Nil when all of it worked;
    /// otherwise what did not, in a few words.
    private static func fill(_ controller: SessionController, clock: SystemClock, drawingOnly: Bool) -> String? {
        controller.typing("Before the handwriting")
        controller.finishNote()
        if drawingOnly { controller.stop() }

        // Give the strokes their own times after the note. In the drawing-only case they come
        // after Stop. This runs once, as the app opens, in the simulator only.
        Thread.sleep(forTimeInterval: 0.8)
        let drawing = threeStrokes(madeBy: Date())
        let strokes = InkPicture.found(in: drawing)

        // From here to the block's closing: what InkModel does when it writes a block, in the same order.
        let files = controller.prepareInk()
        if drawingOnly {
            do {
                let data = controller.folder.url(forRelativePath: files.data)
                try InkPicture.replace([(drawing.dataRepresentation(), data)])
                return nil
            } catch {
                return "the drawing file could not be put in place"
            }
        }
        let now = clock.now()
        guard let began = strokes.map(\.at).min(),
              let picture = InkPicture.png(of: drawing, at: began, offset: now.utcOffset) else {
            return "the picture could not be drawn"
        }
        do {
            // Both are made ready before either is put in place: the drawing data first, then the picture.
            try InkPicture.replace([(drawing.dataRepresentation(), controller.folder.url(forRelativePath: files.data)),
                                    (picture, controller.folder.url(forRelativePath: files.picture))])
        } catch {
            return "the block's two files could not be put in place"
        }
        let marks = InkMatch.marks(drawing: strokes, listed: []) { stroke in
            Moment.earlier(at: stroke.at, readingNow: now)
        }
        controller.inkWritten(marks, endedAt: strokes.compactMap(\.ended).max())
        guard controller.openInkId != nil else {
            return "the session did not list the block"
        }
        controller.closeInk()

        controller.typing("After the handwriting")
        controller.finishNote()
        controller.stop()
        let holdsTheBlock = controller.manifest.items.contains { item in
            if case .ink = item { return true }
            return false
        }
        guard controller.isFinished, holdsTheBlock else {
            return "the session could not be finished with the block in it"
        }
        return nil
    }

    /// Three strokes that can be told apart in a picture: a zigzag, a straight line under it, and
    /// a loop to their right, all inside the box from 20, 20 to 420, 180. Each has its own
    /// beginning: 0.6, 0.4 and 0.2 seconds before `made`. Each lasts a tenth of a second.
    private static func threeStrokes(madeBy made: Date) -> PKDrawing {
        // The pen's own ink and width, as InkCanvas gives them to the canvas.
        let ink = PKInk(.pen, color: UIColor(red: 0.11, green: 0.106, blue: 0.098, alpha: 1))
        let zigzag = along([CGPoint(x: 30, y: 90), CGPoint(x: 70, y: 30), CGPoint(x: 110, y: 90), CGPoint(x: 150, y: 30),
                            CGPoint(x: 190, y: 90), CGPoint(x: 230, y: 30), CGPoint(x: 270, y: 90)])
        let line = along([CGPoint(x: 30, y: 130), CGPoint(x: 270, y: 130)])
        let loop = (0...48).map { index -> CGPoint in
            let angle = Double(index) / 48 * 2 * Double.pi
            return CGPoint(x: 350 + 50 * cos(angle), y: 90 + 50 * sin(angle))
        }
        return PKDrawing(strokes: [
            stroke(zigzag, began: made.addingTimeInterval(-0.6), ink: ink),
            stroke(line, began: made.addingTimeInterval(-0.4), ink: ink),
            stroke(loop, began: made.addingTimeInterval(-0.2), ink: ink),
        ])
    }

    /// One stroke through `points`, begun at `began` and drawn at an even pace for a tenth of a second.
    private static func stroke(_ points: [CGPoint], began: Date, ink: PKInk) -> PKStroke {
        let last = Double(max(1, points.count - 1))
        var controlPoints: [PKStrokePoint] = []
        for (index, location) in points.enumerated() {
            controlPoints.append(PKStrokePoint(location: location, timeOffset: 0.1 * Double(index) / last,
                                               size: CGSize(width: 3, height: 3), opacity: 1, force: 1,
                                               azimuth: 0, altitude: .pi / 2))
        }
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: controlPoints, creationDate: began),
                        transform: .identity, mask: nil)
    }

    /// Points six points apart, or less, along the straight lines that join `corners`. PencilKit
    /// draws a smooth curve through a stroke's points; with the points this close the curve
    /// keeps to the lines, and a corner stays a corner.
    private static func along(_ corners: [CGPoint]) -> [CGPoint] {
        var points: [CGPoint] = []
        for (from, to) in zip(corners, corners.dropFirst()) {
            let length = hypot(Double(to.x - from.x), Double(to.y - from.y))
            let steps = max(1, Int((length / 6).rounded(.up)))
            for step in 0..<steps {
                let part = CGFloat(step) / CGFloat(steps)
                points.append(CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
            }
        }
        if let end = corners.last {
            points.append(end)
        }
        return points
    }
}
#endif
