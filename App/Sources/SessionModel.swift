import Foundation
import ScrivnerCore
import SwiftUI
import UIKit

/// One open session, as the screens see it. Everything that decides anything is in
/// `SessionController`; this republishes what it says and passes on what the owner does.
@MainActor
final class SessionModel: ObservableObject, Identifiable {
    let id = UUID()
    let style: ClockStyle

    @Published private(set) var page: Page
    /// The page's rows, without the note that is being written.
    @Published private(set) var rows: [PageRow] = []
    @Published private(set) var isRecording = false
    /// What the recorder is doing: recording, paused, interrupted (and why), or stopped.
    @Published private(set) var recorder: RecorderState = .paused
    /// True while the latest save has failed.
    @Published private(set) var hasUnsavedChanges = false
    @Published private(set) var isFinished = false
    @Published private(set) var counter = "0:00"
    @Published private(set) var isLocationOn = false
    @Published private(set) var participants = ""
    @Published private(set) var startedLine = ""
    /// The title as the owner typed it: empty for a session that has not been named.
    @Published private(set) var titleAsTyped = ""
    @Published private(set) var notices: [SessionNotice] = []
    /// The note being written. It is shown in the note field, so its row is left off the page.
    @Published private(set) var draft = ""
    /// The clock time the note being written began, or empty.
    @Published private(set) var draftTime = ""
    /// How long the video clip being recorded has run, as "0:23". Nil when no clip is recording.
    @Published private(set) var clipCounter: String?
    /// False while a clip is recording but nothing the microphone hears may go into it: the clip
    /// began while recording was paused, or recording is paused or interrupted now.
    @Published private(set) var clipSoundIsLive = false
    /// Whether the screen is being kept awake. Shown to the automatic walkthrough only.
    @Published private(set) var screenIsKeptAwake = false
    /// Whether the clip being recorded has a readable video sample. Shown to the walkthrough only.
    @Published private(set) var clipIsOnDisk = false
    #if targetEnvironment(simulator)
    private var checkingClipFile = false
    #endif
    /// The clock time the handwriting block being written began, or empty until it has a stroke.
    @Published private(set) var inkTime = ""
    /// The block on the page that is open to be changed, if one is. Its row stays where it is.
    @Published private(set) var changingInkId: String?
    /// Goes up whenever handwriting is written to disk or a block is closed, so that the picture
    /// of a block that was changed is read again.
    @Published private(set) var inkVersion = 0

    /// The handwriting being written or changed, and the tool in hand.
    private(set) lazy var ink: InkModel = InkModel(controller: controller, sessionChanged: { [weak self] in self?.inkChanged() })

    /// Writing by hand is offered on an iPad. An iPhone shows handwriting and offers none.
    var offersHandwriting: Bool { ink.offersHandwriting }

    private let controller: SessionController
    private var timer: Timer?
    /// True for a session that has just been started: its screen opens with the keyboard up.
    var isNew = false

    /// The camera, while a clip is being made, and what Core handed it.
    private var camera: StandInVideo?
    private var clipRequest: ClipRequest?
    /// The one ending of a clip that is under way, including when the camera stopped on its own.
    /// Stop and leaving the app wait for the same file, which is finished only once.
    private var clipEnding: Task<Bool, Never>?
    /// When a clip last started or ended, on the device's running clock: a second tap within a
    /// second of that is taken to be the same tap.
    private var clipChangedAt: TimeInterval = -.infinity
    /// True just after a clip starts or ends, until the app has caught up with what was tapped
    /// meanwhile. Starting the camera can hold the app for a moment; a second tap made in that
    /// moment arrives late, and must still be taken to be the same tap.
    private var clipIsSettling = false
    private var lastVideoTapAt: TimeInterval = -.infinity
    /// The walkthrough can ask for a camera that stops by itself (simulator only).
    private let clipBreaksItself: Bool
    private var backgroundObserver: NSObjectProtocol?

    private init(controller: SessionController, style: ClockStyle, clipBreaksItself: Bool) {
        self.controller = controller
        self.style = style
        self.clipBreaksItself = clipBreaksItself
        page = controller.page(style: style)
        publish()
        // A clip cannot go on once the app has left the front: the camera stops there. It is ended
        // cleanly at that moment, and is not started again.
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appLeftTheFront() }
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    static func start(in root: URL, locationOn: Bool, standInLocation: Bool, style: ClockStyle,
                      inkFileNumbers: InkFileNumbers, clipBreaksItself: Bool = false) throws -> SessionModel {
        let controller = try SessionController.start(
            title: nil, participants: [], researcher: nil, device: ThisDevice.info, locationOn: locationOn, in: root,
            clock: SystemClock(), audio: StandInAudio(), location: StandInLocation(isOn: standInLocation),
            ids: RandomIdSource(), inkFileNumbers: inkFileNumbers)
        let model = SessionModel(controller: controller, style: style, clipBreaksItself: clipBreaksItself)
        model.isNew = true
        return model
    }

    static func open(_ folder: SessionFolder, locationOn: Bool, standInLocation: Bool, style: ClockStyle,
                     inkFileNumbers: InkFileNumbers, clipBreaksItself: Bool = false) throws -> SessionModel {
        let controller = try InkRepair.open(folder, locationOn: locationOn, location: StandInLocation(isOn: standInLocation),
                                            inkFileNumbers: inkFileNumbers)
        return SessionModel(controller: controller, style: style, clipBreaksItself: clipBreaksItself)
    }

    /// One word for what the recorder is doing.
    var stateWord: String {
        switch recorder {
        case .recording: return "Recording"
        case .paused: return "Paused"
        case .interrupted: return "Interrupted"
        case .stopped: return "Stopped"
        }
    }

    /// The same, and while a clip is recording whether it has sound: "Recording · with video",
    /// "Paused · video without sound".
    var stateLine: String {
        guard clipCounter != nil else { return stateWord }
        return stateWord + (clipSoundIsLive ? " · with video" : " · video without sound")
    }

    var isClipRecording: Bool { clipCounter != nil }

    // MARK: - What the owner does

    func pause() {
        ink.flush()
        controller.pause()
        publish()
    }

    /// Chooses the keyboard or a tool that writes on the page. A note being typed is finished
    /// first, so that it is on the page before the writing area takes the note field's place.
    func choose(_ tool: WritingTool) {
        if tool.draws {
            controller.finishNote()
            draft = ""
        }
        ink.choose(tool)
        publish()
    }

    /// A handwriting block on the page is opened to be added to or erased from. That is done in
    /// the writing area at the foot of the page; the block keeps its place and its time.
    func changeInk(id: String) {
        guard offersHandwriting, ink.changingId != id else { return }
        controller.finishNote()
        draft = ""
        ink.open(id: id)
        publish()
    }

    /// Closes the handwriting block that is open, if one is: the layout is about to change.
    func closeInk() -> Bool {
        ink.close()
    }

    func resume() {
        // Handwriting begun during the pause is on the page above "Resumed", not below it.
        ink.flush()
        controller.resume()
        publish()
    }

    /// Ends the session and gives every file its checksum. The audio stops, and "Stopped" is
    /// written, at once; a clip that is recording is then finished off, and the session is
    /// complete when the clip and any pending handwriting are saved. Returns true if the clip
    /// ending produced a failure notice.
    func stop() async -> Bool {
        Trace.note("stop: asked (clip in hand: \(clipRequest != nil))")
        draft = ""
        controller.stop(keepingInkOpen: ink.hasPendingWrite)
        let ending = beginEndingClip(by: .stop)
        ink.close()
        Trace.note("stop: the recorder has stopped (finished: \(controller.isFinished))")
        publish()
        let clipFailed = await ending?.value ?? false
        publish()
        Trace.note("stop: done (finished: \(controller.isFinished), notices: \(controller.notices.count))")
        return clipFailed
    }

    // MARK: - Video clips

    /// The Video button: starts a clip, or ends the one that is recording.
    func toggleClip() {
        let now = ProcessInfo.processInfo.systemUptime
        let sinceTap = now - lastVideoTapAt
        lastVideoTapAt = now
        // Not while a clip is being ended, not until the last start or end has settled, and not
        // within a second after that, so that a double tap starts one clip and does not start
        // and end one.
        guard clipEnding == nil, !clipIsSettling, now - clipChangedAt >= 1 else {
            Trace.note("video tap ignored (\(Self.ms(sinceTap)) after the last tap, \(Self.ms(now - clipChangedAt)) after the last change, settling: \(clipIsSettling), ending: \(clipEnding != nil))")
            return
        }
        let does = clipRequest != nil ? "ends the clip" : "starts a clip"
        Trace.note("video tap taken (\(Self.ms(sinceTap)) after the last tap, \(Self.ms(now - clipChangedAt)) after the last change): " + does)
        if clipRequest != nil {
            beginEndingClip(by: .user)
        } else {
            startClip()
        }
    }

    /// A clip has just started or ended. Taps on the Video button are not taken until the app has
    /// come round a few times since (so that a tap which was waiting behind the change has been
    /// seen, and dropped), and then for a second more.
    private func clipChanged() {
        clipChangedAt = ProcessInfo.processInfo.systemUptime
        clipIsSettling = true
        settle(turnsLeft: 3)
    }

    private func settle(turnsLeft: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if turnsLeft > 1 {
                    self.settle(turnsLeft: turnsLeft - 1)
                } else {
                    self.clipIsSettling = false
                    self.clipChangedAt = ProcessInfo.processInfo.systemUptime
                }
            }
        }
    }

    private static func ms(_ seconds: TimeInterval) -> String {
        seconds.isFinite ? "\(Int((seconds * 1000).rounded())) ms" : "never"
    }

    private func startClip() {
        // A clip closes the handwriting block that is open; what follows begins a new one.
        guard ink.close() else { return }
        guard let request = controller.prepareClip() else { return }
        let asked = ProcessInfo.processInfo.systemUptime
        let camera = StandInVideo(breaksItself: clipBreaksItself)
        camera.onStopping = { [weak self] in
            self?.beginEndingClip(by: .interruption, at: SystemClock().now(), cameraStopped: true)
        }
        do {
            try camera.start(request, style: style)
        } catch {
            Trace.note("clip: the camera could not start (\(error))")
            controller.clipFailed(request)
            clipChanged()
            publish()
            return
        }
        self.camera = camera
        clipRequest = request
        // The clip's time is the moment it was asked for: the same instant that is written inside the file.
        controller.clipStarted(request)
        clipChanged()
        publish()
        Trace.note("clip: started \(request.file) (the camera took \(Self.ms(ProcessInfo.processInfo.systemUptime - asked)) to start)")
    }

    /// Starts finishing the file once, then tells Core what was kept. If it is already being
    /// finished, returns the same task. Its result says whether the clip failed.
    @discardableResult
    private func beginEndingClip(by reason: ClipEnd, at ended: Moment? = nil,
                                 cameraStopped: Bool = false) -> Task<Bool, Never>? {
        if let clipEnding {
            return clipEnding
        }
        guard let request = clipRequest, let camera else { return nil }
        let end = ended ?? SystemClock().now()
        camera.stopTakingPictures()
        Trace.note("clip: ending \(request.file) (\(reason.rawValue))")
        let ending = Task {
            let firstNewNotice: Int
            do {
                let length = try await camera.finish()
                #if targetEnvironment(simulator)
                let arguments = ProcessInfo.processInfo.arguments
                if reason == .stop, arguments.contains("-uiTesting"), arguments.contains("-uiTestingLoseClipAtStop"),
                   (try? FileManager.default.removeItem(at: request.url)) != nil {
                    Trace.note("walk: removed the finished clip at Stop")
                }
                #endif
                firstNewNotice = controller.notices.count
                if cameraStopped {
                    controller.clipFailed(request, fileLengthMs: length, at: end)
                    Trace.note("clip: \(request.file) stopped by itself")
                } else {
                    controller.clipEnded(request, by: reason, fileLengthMs: length, at: end)
                    let said = length.map { String($0) + " ms long" } ?? "length not known"
                    Trace.note("clip: ended " + request.file + ", " + said)
                }
            } catch {
                firstNewNotice = controller.notices.count
                controller.clipFailed(request, at: end)
                Trace.note("clip: \(request.file) could not be finished (\(error))")
            }
            let failed = controller.notices.dropFirst(firstNewNotice).contains(where: \.isClipFailure)
            self.camera = nil
            self.clipRequest = nil
            self.clipEnding = nil
            self.clipChanged()
            self.publish()
            return failed
        }
        clipEnding = ending
        return ending
    }

    /// The app has gone to the background. The moment is noted first, so the page says when the
    /// clip ended and not when the owner came back; the system is asked for the time it takes to
    /// finish the file.
    private func appLeftTheFront() {
        guard clipRequest != nil else { return }
        Trace.note("clip: the app left the front")
        let left = SystemClock().now()
        let time = ClipBackgroundTime()
        guard let ending = beginEndingClip(by: .background, at: left) else {
            time.end()
            return
        }
        Task {
            defer { time.end() }
            _ = await ending.value
        }
    }

    /// The note field's text changed. Pasted text with several paragraphs becomes a note for
    /// each, with the last left in the field to go on writing.
    func noteChanged(_ text: String) {
        guard text.contains("\n") else {
            draft = text
            controller.typing(text)
            publish()
            return
        }
        var paragraphs = text.components(separatedBy: "\n")
        let last = paragraphs.removeLast()
        for paragraph in paragraphs {
            controller.typing(paragraph)
            controller.finishNote()
        }
        draft = last
        controller.typing(last)
        publish()
    }

    /// Return was pressed: the note is finished and the field is empty for the next.
    func noteFinished() {
        controller.finishNote()
        draft = ""
        publish()
    }

    /// An older note was changed. Empty text removes it.
    func revise(noteId: String, text: String) {
        controller.revise(noteId: noteId, text: text)
        publish()
    }

    func setParticipants(_ text: String) {
        controller.setParticipants(text)
        publish()
    }

    /// The app is leaving the front: save what is pending now.
    func saveNow() {
        ink.flush()
        controller.saveIfNeeded()
    }

    func takePhoto() {
        // A photo closes the handwriting block that is open; what follows begins a new one.
        guard ink.close() else { return }
        let request = controller.preparePhoto(fileExtension: StandInCamera.fileExtension)
        do {
            try StandInCamera.capture(request, style: style)
            controller.photoSaved(request)
        } catch {
            controller.photoFailed(request, reason: "The photo could not be saved.")
        }
        publish()
    }

    func setLocation(on: Bool) {
        ink.flush()
        controller.setLocation(on: on)
        publish()
    }

    func setTitle(_ title: String) {
        controller.setTitle(title)
        publish()
    }

    func clearNotices() {
        controller.clearNotices()
        publish()
    }

    /// Where a file listed on the page is on disk.
    func url(for file: String) -> URL {
        controller.folder.url(forRelativePath: file)
    }

    /// The screen is going away: save what is pending and stop the clock.
    func leave() -> Bool {
        guard ink.close() else { return false }
        controller.finishNote()
        controller.saveIfNeeded()
        timer?.invalidate()
        timer = nil
        if let backgroundObserver {
            NotificationCenter.default.removeObserver(backgroundObserver)
        }
        backgroundObserver = nil
        // Whatever happened, the screen is not left awake behind a session that has gone.
        UIApplication.shared.isIdleTimerDisabled = false
        return true
    }

    // MARK: - Inside

    private func tick() {
        // Close a saved handwriting block once the last stroke has been lifted.
        ink.tick()
        controller.saveIfNeeded()
        // While interrupted, keep trying: the system does not always say when the microphone is free again.
        if case .interrupted = controller.recorderState {
            controller.interruptionEnded()
            publish()
            return
        }
        counter = Wording.length(milliseconds: controller.recordedMilliseconds)
        if hasUnsavedChanges != controller.hasUnsavedChanges {
            hasUnsavedChanges = controller.hasUnsavedChanges
        }
        if controller.isClipRecording {
            clipCounter = Wording.length(milliseconds: controller.clipElapsedMilliseconds ?? 0)
        }
        #if targetEnvironment(simulator)
        checkClipFile()
        #endif
    }

    #if targetEnvironment(simulator)
    private func checkClipFile() {
        guard !clipIsOnDisk, !checkingClipFile, let request = clipRequest,
              StandInVideo.holdsSomething(request.url) else { return }
        checkingClipFile = true
        Task { [weak self] in
            let readable = await StandInVideo.hasSavedVideo(at: request.url)
            guard let self else { return }
            self.checkingClipFile = false
            if self.clipRequest == request, readable {
                self.clipIsOnDisk = true
            }
        }
    }
    #endif

    /// The handwriting model has told the session something, or written a block's files.
    private func inkChanged() {
        inkVersion += 1
        publish()
    }

    private func publish() {
        let whole = controller.page(style: style)
        let open = controller.openNoteId
        draftTime = whole.rows.first { $0.id == open }?.time ?? ""
        // A new handwriting block is shown in the writing area until it is closed, so its row is
        // left off too. A block that is being changed keeps its row, which says so.
        let openInk = controller.openInkId
        let changing = openInk != nil && ink.changingId == openInk ? openInk : nil
        inkTime = whole.rows.first { $0.id == openInk }?.time ?? ""
        // While a block is being changed its row keeps the size it had when it was opened: a row
        // that grew or shrank at every write would push the writing area under it up and down
        // beneath the hand. Only a block that was already being changed the last time is held, so
        // the row has its real size when the block is opened and again once it is closed.
        let held = changing != nil && changing == changingInkId ? rows.first(where: { $0.id == changing }) : nil
        rows = whole.rows
            .filter { $0.id != open && ($0.id != openInk || $0.id == changing) }
            .map { $0.id == changing ? (held ?? $0) : $0 }
        if changingInkId != changing {
            changingInkId = changing
        }
        page = whole
        isRecording = controller.isRecording
        recorder = controller.recorderState
        hasUnsavedChanges = controller.hasUnsavedChanges
        isFinished = controller.isFinished
        isLocationOn = controller.isLocationOn
        notices = controller.notices
        counter = Wording.length(milliseconds: controller.recordedMilliseconds)
        // A clip counts as recording here until its file is in, which is also when the screen
        // may dim and lock again. This is the one place that is decided.
        clipCounter = clipRequest != nil && controller.isClipRecording
            ? Wording.length(milliseconds: controller.clipElapsedMilliseconds ?? 0) : nil
        clipSoundIsLive = controller.clipSoundIsLive
        UIApplication.shared.isIdleTimerDisabled = controller.isClipRecording
        #if targetEnvironment(simulator)
        screenIsKeptAwake = UIApplication.shared.isIdleTimerDisabled
        if clipRequest == nil {
            clipIsOnDisk = false
        }
        #endif
        participants = controller.manifest.participants.joined(separator: ", ")
        titleAsTyped = controller.manifest.title
        let manifest = controller.manifest
        startedLine = "Since \(Wording.clock(manifest.createdAt, offset: manifest.utcOffset, style: style)) · \(Wording.zone(manifest.utcOffset))"
    }
}

/// Extra time to finish a clip after leaving the screen. Give it back on expiry even if the
/// writer is still busy, so the system can suspend the app and any saved pieces can be recovered.
@MainActor
private final class ClipBackgroundTime {
    private var task = UIBackgroundTaskIdentifier.invalid

    init() {
        task = UIApplication.shared.beginBackgroundTask(withName: "Finishing a video clip") { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard task != .invalid else { return }
        let granted = task
        task = .invalid
        UIApplication.shared.endBackgroundTask(granted)
    }
}

extension SessionNotice {
    var isClipFailure: Bool {
        self == .clipNotSaved || self == .clipCutShort
    }

    /// True for the notices about a video clip that ended or broke without being asked.
    var isAboutAClip: Bool {
        switch self {
        case .clipEnded, .clipNotSaved, .clipCutShort, .clipRecovered: return true
        default: return false
        }
    }
}
