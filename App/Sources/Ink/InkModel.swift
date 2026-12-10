import Foundation
import PencilKit
import ScrivnerCore
import SwiftUI

/// The tool in hand on an iPad: the keyboard, or one of three that write on the page.
enum WritingTool: String, CaseIterable {
    case keyboard, pen, highlighter, eraser

    /// True for the tools that write on the canvas.
    var draws: Bool { self != .keyboard }
}

/// The handwriting block being written or changed, between the canvas and the session.
///
/// The canvas tells it whenever the drawing changes. It writes the block's two files (the picture
/// and the drawing data) and then tells the session which strokes they hold. The first stroke
/// and erasures are written at once. Other changes are grouped for up to two seconds.
@MainActor
final class InkModel: ObservableObject {
    struct CouldNotWrite: Error {}

    /// The tool in hand. Remembered on this device; typing the first time (and always on an iPhone).
    @Published private(set) var tool: WritingTool
    /// Changes whenever this model, and not the canvas, has set the drawing: the canvas then takes it.
    @Published private(set) var loaded = 0
    /// How high the writing area is, in points.
    @Published private(set) var height: Double = InkArea.firstHeight
    /// How many strokes the canvas holds.
    @Published private(set) var strokeCount = 0
    /// How many of the strokes last written could be read back from the drawing data and paired
    /// with the session's list. Worked out in the simulator only, for the automatic walkthrough.
    @Published private(set) var matchedOnDisk: Int?
    /// The block on the page that is being changed, or nil while a new block is being written.
    @Published private(set) var changingId: String?
    /// How wide the block being changed is, in points. Nothing (zero) for a new block, which is
    /// as wide as the page. A block written on a wider page than this one is shown smaller, to fit.
    @Published private(set) var ownWidth: Double = 0

    /// Writing by hand is offered on an iPad. An iPhone shows handwriting and offers none.
    let offersHandwriting: Bool

    /// What the canvas shows.
    private(set) var drawing = PKDrawing()

    private let controller: SessionController
    private let clock = SystemClock()
    /// Called after the session has been told something, so that the page is drawn again.
    private let sessionChanged: () -> Void
    private var needsWriting = false
    private var scheduledWrite: Task<Void, Never>?
    private var closeWhenSaved = false
    /// The times of the strokes a block already had when it was opened to be changed. A stroke
    /// with one of these times was not made now, and gets no place on the audio from now.
    private var hadWhenOpened = Set<Int64>()
    /// True from when the canvas says a tool has begun a stroke until it says the tool has ended.
    /// Also made false whenever no stroke can be under way any more: a canvas made or taken away,
    /// the block closed, another tool taken up.
    private var strokeUnderWay = false
    /// When a stroke last stopped being under way, on the device's running clock.
    private var liftedAt: TimeInterval = -.infinity
    /// True when the area became full while the next stroke was already under way: the block is
    /// closed once that stroke has been lifted, not under it.
    private var closeWhenLifted = false

    init(controller: SessionController, sessionChanged: @escaping () -> Void) {
        self.controller = controller
        self.sessionChanged = sessionChanged
        let offers = UIDevice.current.userInterfaceIdiom == .pad
        offersHandwriting = offers
        let remembered = UserDefaults.standard.string(forKey: "tool").flatMap(WritingTool.init(rawValue:))
        // A session opens with the tool last used here; one that was left on the eraser opens with the pen.
        let opening = remembered == .eraser ? WritingTool.pen : (remembered ?? .keyboard)
        tool = offers ? opening : .keyboard
    }

    /// What the writing area says to the walkthrough and to VoiceOver.
    var says: String {
        let strokes = strokeCount == 1 ? "1 stroke" : "\(strokeCount) strokes"
        guard let matchedOnDisk else { return strokes }
        return "\(strokes), \(matchedOnDisk) matched"
    }

    /// True while there is a block to be done with: one that has been given its files, or strokes
    /// that are about to be.
    var hasBlock: Bool { controller.openInkFiles != nil || strokeCount > 0 }

    var hasPendingWrite: Bool { needsWriting }

    // MARK: - What the owner does

    /// Chooses a tool. Going back to the keyboard closes the block being written.
    func choose(_ new: WritingTool) {
        guard offersHandwriting, new != tool else { return }
        if !new.draws, !close() { return }
        // Whatever the tool put down was doing, it is not doing it now.
        stroke(underWay: false)
        tool = new
        UserDefaults.standard.set(new.rawValue, forKey: "tool")
    }

    /// The canvas says a tool has begun a stroke (true) or has ended it (false). False is also
    /// said for a canvas that has just been made or is being taken away.
    func stroke(underWay: Bool) {
        if strokeUnderWay, !underWay {
            liftedAt = ProcessInfo.processInfo.systemUptime
        }
        strokeUnderWay = underWay
    }

    /// The canvas says the drawing has changed.
    func changed(_ new: PKDrawing) {
        let before = InkPicture.found(in: drawing)
        let after = InkPicture.found(in: new)
        // The canvas also says so when it is handed a drawing. Nothing has changed then.
        guard after != before else { return }
        drawing = new
        strokeCount = after.count
        let inkBottom = InkArea.inkBottom(strokes: after.map(\.bounds))
        height = InkArea.height(now: height, inkBottom: inkBottom)
        needsWriting = true
        #if targetEnvironment(simulator)
        let had = Set(before.map(\.at.millisecondsSince1970))
        for stroke in after where !had.contains(stroke.at.millisecondsSince1970) {
            let lasted = (stroke.ended?.millisecondsSince1970 ?? stroke.at.millisecondsSince1970) - stroke.at.millisecondsSince1970
            Trace.note("ink: a stroke whose own time is \(Trace.clock(ms: stroke.at.millisecondsSince1970)), lasting \(lasted) ms, box \(stroke.bounds)")
        }
        #endif
        let still = Set(after.map(\.at.millisecondsSince1970))
        let erased = before.contains { !still.contains($0.at.millisecondsSince1970) }
        if erased || controller.openInkFiles == nil {
            write()
        } else {
            scheduleWrite()
        }
        // A new block that has reached its greatest height is closed, and a fresh area stands in
        // its place for what comes next. A block being changed stays open until the owner is done.
        // The canvas says a stroke is there a little after the hand lifts, and by then the next
        // stroke may be under way. The area is not emptied under that stroke: the block is closed
        // once it has been lifted, and it goes into this block. This is worked out afresh every
        // time, so erasing enough to make room takes the closing back.
        let full = changingId == nil && InkArea.isFull(height: height, inkBottom: inkBottom)
        closeWhenLifted = full && strokeUnderWay
        if full, !strokeUnderWay, !closeWhenSaved {
            Trace.note("ink: the area is full, so the block is closed")
            close()
        }
    }

    /// Once a second, from the session's own timer.
    func tick() {
        guard !strokeUnderWay, ProcessInfo.processInfo.systemUptime - liftedAt >= 1 else { return }
        if closeWhenSaved {
            if !needsWriting { finishClose() }
            return
        }
        // A full area that was waiting for a stroke to be lifted is closed here if the canvas has
        // said nothing more for a second after the lift. (It usually does say more, the lifted
        // stroke itself, and the block is then closed above with that stroke in it.)
        if closeWhenLifted {
            Trace.note("ink: the area is full and the hand has lifted, so the block is closed")
            close()
        }
    }

    /// Writes what is waiting, now: before the app leaves the front, the page is hidden, or recording pauses.
    func flush() {
        if needsWriting {
            write()
        }
    }

    /// Closes the block if its files can be saved. Keeps the drawing open for a retry otherwise.
    @discardableResult
    func close() -> Bool {
        flush()
        guard !needsWriting else {
            closeWhenSaved = true
            return false
        }
        finishClose()
        return true
    }

    private func finishClose() {
        controller.closeInk()
        drawing = PKDrawing()
        loaded += 1
        strokeCount = 0
        height = InkArea.firstHeight
        matchedOnDisk = nil
        hadWhenOpened = []
        needsWriting = false
        closeWhenSaved = false
        // The canvas is emptied: whatever was under way on it is not part of what comes next.
        closeWhenLifted = false
        stroke(underWay: false)
        changingId = nil
        ownWidth = 0
        sessionChanged()
    }

    /// Opens a block that is on the page, to be changed. False if it could not be opened.
    @discardableResult
    func open(id: String) -> Bool {
        guard close() else { return false }
        guard let files = controller.reopenInk(id: id),
              let saved = InkPicture.drawing(at: controller.folder.url(forRelativePath: files.data)) else {
            controller.closeInk()
            sessionChanged()
            return false
        }
        let strokes = InkPicture.found(in: saved)
        drawing = saved
        loaded += 1
        strokeCount = strokes.count
        hadWhenOpened = Set(strokes.map(\.at.millisecondsSince1970))
        height = InkArea.height(now: InkArea.firstHeight, inkBottom: InkArea.inkBottom(strokes: strokes.map(\.bounds)))
        changingId = id
        ownWidth = InkArea.pictureSize(strokes: strokes.map(\.bounds)).width
        // A block is changed with a tool that writes. The keyboard makes way for the pen.
        if !tool.draws {
            tool = .pen
            UserDefaults.standard.set(WritingTool.pen.rawValue, forKey: "tool")
        }
        sessionChanged()
        return true
    }

    // MARK: - Inside

    /// Start the two-second wait with the first pending change. Further strokes do not move it.
    private func scheduleWrite() {
        guard scheduledWrite == nil else { return }
        let deadline = ContinuousClock.now + .seconds(2)
        scheduledWrite = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            self.scheduledWrite = nil
            self.flush()
        }
    }

    /// The block that is open, as the session lists it. Nil until it has a stroke.
    private var listed: (at: Instant, utcOffset: UTCOffset, strokes: [InkStroke])? {
        guard let id = controller.openInkId else { return nil }
        for item in controller.manifest.items {
            if case .ink(let placement, _, _, _, _, _, let strokes) = item, placement.id == id {
                return (placement.at, placement.utcOffset, strokes)
            }
        }
        return nil
    }

    /// Writes the block's two files, then tells the session what they hold.
    private func write() {
        scheduledWrite?.cancel()
        scheduledWrite = nil
        let strokes = InkPicture.found(in: drawing)
        if controller.openInkFiles == nil {
            // Nothing is made, and no name is used up, until there is a stroke.
            guard !strokes.isEmpty else {
                needsWriting = false
                return
            }
            controller.prepareInk()
        }
        guard let files = controller.openInkFiles else {
            couldNotWrite("no files could be prepared")
            return
        }
        let now = clock.now()
        let block = listed
        let began = block?.at ?? strokes.map(\.at).min() ?? now.wall
        guard let picture = InkPicture.png(of: drawing, at: began, offset: block?.utcOffset ?? now.utcOffset) else {
            couldNotWrite("the picture could not be drawn")
            return
        }
        do {
            let data = controller.folder.url(forRelativePath: files.data)
            try FileManager.default.createDirectory(at: data.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Both are made ready before either is put in place: the drawing data first, then the picture.
            try InkPicture.replace([(drawing.dataRepresentation(), data),
                                    (picture, controller.folder.url(forRelativePath: files.picture))])
        } catch {
            couldNotWrite("the files could not be put in place")
            return
        }
        let had = hadWhenOpened
        let marks = InkMatch.marks(drawing: strokes, listed: block?.strokes ?? []) { stroke in
            had.contains(stroke.at.millisecondsSince1970) ? nil : Moment.earlier(at: stroke.at, readingNow: now)
        }
        controller.inkWritten(marks, endedAt: strokes.compactMap(\.ended).max())
        needsWriting = false
        #if targetEnvironment(simulator)
        // For the walkthrough: can what was just written be read back and paired with the list?
        let reread = InkPicture.found(at: controller.folder.url(forRelativePath: files.data)) ?? []
        let paired = InkMatch.marks(drawing: reread, listed: listed?.strokes ?? [])
        matchedOnDisk = paired.filter { if case .kept = $0 { return true } else { return false } }.count
        Trace.note("ink: wrote \(files.picture) with \(strokes.count) strokes (\(picture.count) bytes); read back \(reread.count), paired \(matchedOnDisk ?? -1)")
        #endif
        sessionChanged()
    }

    private func couldNotWrite(_ why: String) {
        Trace.note("ink: not written, " + why)
        controller.inkCouldNotBeWritten()
        scheduleWrite()
        sessionChanged()
    }
}
