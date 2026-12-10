import Foundation

/// Something the owner should be told. The screen shows these and clears them.
public enum SessionNotice: Equatable, Sendable {
    /// The last save failed. It is tried again on the next change.
    case couldNotSave(String)
    /// The microphone could not be had. Recording starts as soon as it can.
    case couldNotRecord(String)
    case couldNotTakePhoto(String)
    /// The session was cut off last time. These files never reached the disk and were taken off the page.
    case recovered(dropped: [String])
    /// A video clip was cut off while the microphone was idle. These files could not be kept.
    case clipRecovered(dropped: [String])
    /// Files the session listed are no longer in its folder. They were taken off the page.
    case filesMissing([String])
    /// Files in the session's folder that its page does not list: written just before the app was
    /// closed, and never recorded. They are left where they are.
    case filesNotListed([String])
    /// A video clip ended without the owner asking: the app left the screen, the screen locked, or
    /// something interrupted it. It is on the page, and was not started again.
    case clipEnded(ClipEnd)
    /// A video clip could not be saved. It is not on the page.
    case clipNotSaved
    /// A video clip stopped because of a problem. What was recorded before that has been kept,
    /// but it may not play.
    case clipCutShort
    /// The app was closed while handwriting was being saved. This many blocks had their list of
    /// strokes brought back in line with their drawing.
    case inkRepaired(Int)
    /// Handwriting could not be written to the session's folder. It is tried again at the next stroke.
    case inkNotSaved
}

/// What the recorder is doing, for the screen to show.
public enum RecorderState: Equatable, Sendable {
    case recording
    /// The owner paused it. Nothing is recorded until the owner resumes.
    case paused
    /// Recording stopped for a reason the owner did not choose (a phone call, no microphone), and
    /// will start again as soon as it can.
    case interrupted(String)
    /// The session was stopped.
    case stopped
}

public enum SessionControllerError: Error, Equatable {
    case notASession(String)
}

/// Runs one session: owns its timeline and its folder, and is the only thing the screens call.
///
/// It reaches the device through `SessionClock`, `AudioRecording` and `LocationProviding`. The
/// camera is driven by the screen, in two steps: `preparePhoto()` when the shutter is pressed, then
/// `photoSaved` or `photoFailed` when the camera has finished. A video clip is the same with one
/// step more: `prepareClip()` at the tap, `clipStarted` when the camera has begun writing, then
/// `clipEnded` or `clipFailed`, which may come late. Use it from one thread.
public final class SessionController {
    private var timeline: SessionTimeline
    private var writer = NoteWriter()
    private let clock: any SessionClock
    private let audio: any AudioRecording
    private let location: any LocationProviding

    public private(set) var folder: SessionFolder
    public private(set) var isLocationOn: Bool
    public private(set) var notices: [SessionNotice] = []

    /// True from the moment recording is asked for until the owner pauses or stops. While it is
    /// true and nothing is recording, recording starts again as soon as it can.
    private var wantsToRecord = false
    /// Why recording stopped, when it was not the owner's doing.
    private var interruptionReason: String?
    /// Where the session began can be set only by the run that started it, with location on.
    private var canSetStartLocation = false
    private var needsSave = false
    private var lastSaveFailed = false
    private var lastSaveHost: Double = -.infinity
    /// Photos handed to the camera and not yet reported back.
    private var photosInFlight = Set<String>()
    /// The highest photo number ever handed out in this run, so a number is never used twice.
    private var highestPhotoNumber = 0
    /// The same for video clips.
    private var highestClipNumber = 0

    /// The one clip being made, from the tap until the camera has answered.
    private struct ClipInFlight {
        let request: ClipRequest
        /// Its id on the page, once the camera has begun and it is listed.
        var itemId: String?
        /// Stop came while it was being made. The clip is closed on the page as ended by Stop,
        /// whatever the camera says later, and nothing more is written about how it ended.
        var closedByStop = false
        /// The session is to be made complete when the camera answers: it was finished when the
        /// clip was asked for, or Stop is waiting for the clip's file. Cleared if recording is
        /// resumed meanwhile.
        var finishAfter: Bool
    }
    private var clipInFlight: ClipInFlight?

    /// The handwriting block being written or changed, from `prepareInk` or `reopenInk` until `closeInk`.
    private struct InkInFlight {
        let files: InkFiles
        /// Its id on the page, once it has a stroke and is listed.
        var itemId: String?
        /// The session was finished when the block was opened. It is made complete again when the
        /// block is closed, unless recording has started meanwhile.
        var finishAfter: Bool
        /// A clip's answer came in while this block was open, and the session was to be finished
        /// then. It is finished when the block closes instead: a checksum is never worked out
        /// for a file that is still being written.
        var owesFinish = false
    }
    private var inkInFlight: InkInFlight?
    private let inkFileNumbers: InkFileNumbers

    /// The app's setting was off when this session was opened, although the session itself last
    /// said location was on. The page gets its "Location off" line as soon as something is added
    /// that could have carried a place (recording starts again, or a photo is taken); until then
    /// nothing is written.
    private var owesLocationOffLine = false

    /// Typing is saved at most this often; everything else is saved as it happens.
    static let typingSaveInterval: Double = 2
    /// A first location reading later than this after the start is no longer where the session began.
    static let startLocationWindowMs: Int64 = 120_000

    public var manifest: Manifest { timeline.manifest }
    public var isRecording: Bool { timeline.isRecording }

    /// No span is open, no clip or deferred handwriting write is pending and every file has its
    /// checksum: the session can be shared as it stands.
    public var isFinished: Bool {
        clipInFlight == nil && inkInFlight?.owesFinish != true && SessionCheck.isFinished(manifest)
    }

    /// True from the moment the camera began a clip until it has answered, whether or not Stop
    /// has come in between.
    public var isClipRecording: Bool { clipInFlight?.itemId != nil }

    /// How long the clip on the page has been running. Nil when none is.
    public var clipElapsedMilliseconds: Int? { timeline.openClipElapsedMs(at: clock.now()) }

    /// True only while a clip that began with sound is recording and audio is being recorded now.
    /// While recording is paused or interrupted nothing the microphone hears may go into a clip:
    /// the screen says so from this, and the owner of the microphone obeys it.
    public var clipSoundIsLive: Bool {
        guard let clip = clipInFlight, clip.itemId != nil, !clip.closedByStop else { return false }
        return clip.request.sound && isRecording
    }

    public var recorderState: RecorderState {
        if isRecording { return .recording }
        if wantsToRecord { return .interrupted(interruptionReason ?? "the microphone is not available") }
        return lastRecordingMarker == .stopped ? .stopped : .paused
    }

    /// True while the latest save has failed. Unlike the notice, it stays true until a save works.
    public var hasUnsavedChanges: Bool { lastSaveFailed }

    /// The id of the note being written, if one is open. Its row is on the page like any other;
    /// a screen that shows the note in its own field leaves that row out.
    public var openNoteId: String? { writer.openNoteId }

    /// The words of the note being written, if one is open.
    public var openNoteText: String? {
        guard let open = writer.openNoteId else { return nil }
        for item in manifest.items {
            if case .text(let placement, let text, _) = item, placement.id == open { return text }
        }
        return nil
    }

    private init(timeline: SessionTimeline, folder: SessionFolder, locationOn: Bool,
                 clock: any SessionClock, audio: any AudioRecording, location: any LocationProviding,
                 inkFileNumbers: InkFileNumbers) {
        self.timeline = timeline
        self.folder = folder
        self.isLocationOn = locationOn
        self.clock = clock
        self.audio = audio
        self.location = location
        self.inkFileNumbers = inkFileNumbers
    }

    // MARK: - Starting and opening

    /// Starts a new session and starts recording at once. A blank title leaves the session untitled.
    /// If the microphone cannot be had, the session still exists, and recording starts when it can.
    public static func start(title: String?, participants: [String], researcher: String?, device: DeviceInfo,
                             locationOn: Bool, in root: URL, clock: any SessionClock, audio: any AudioRecording,
                             location: any LocationProviding, ids: any IdSource,
                             inkFileNumbers: InkFileNumbers = InkFileNumbers()) throws -> SessionController {
        let now = clock.now()
        let timeline = SessionTimeline(title: tidy(title ?? ""), participants: participants, researcher: researcher,
                                       device: device,
                                       startLocation: Place.stamp(from: location.latest, enabled: locationOn, now: now.wall),
                                       at: now, ids: ids)
        let folder = try SessionStore.create(timeline.manifest, in: root)
        let controller = SessionController(timeline: timeline, folder: folder, locationOn: locationOn,
                                           clock: clock, audio: audio, location: location, inkFileNumbers: inkFileNumbers)
        controller.canSetStartLocation = locationOn
        controller.wantsToRecord = true
        controller.beginSpan()
        if !locationOn {
            // Said on the page, so a reader can tell "off" from "no place was available".
            controller.attempt { try controller.timeline.setLocation(enabled: false, at: clock.now()) }
        }
        controller.save()
        return controller
    }

    /// A cut-off session, or one stopped while the camera was still finishing its clip.
    public static func needsRepairOnOpen(_ manifest: Manifest) -> Bool {
        manifest.hasOpenClip || manifest.spans.contains { $0.endedBy == nil } ||
            !stoppedClipFilesAwaitingChecksums(in: manifest).isEmpty
    }

    /// The stopped video files that still need checksums, in page order. The last one may have
    /// been waiting for the camera to finish writing when the app was closed.
    public static func stoppedClipFilesAwaitingChecksums(in manifest: Manifest) -> [String] {
        guard lastRecordingMarker(in: manifest) == .stopped, !manifest.hasOpenClip,
              !manifest.spans.contains(where: { $0.endedBy == nil }) else { return [] }
        return manifest.items.compactMap { item in
            guard case .video(_, _, .stop?, _, let file, nil, _) = item,
                  Manifest.isTidyRelativePath(file) else { return nil }
            return file
        }
    }

    /// Opens an existing session to read it, add to it, or resume recording.
    ///
    /// If it was cut off (the app was closed mid-recording) it is repaired first, and left
    /// complete: its files get their checksums, with no "Stopped" line, since the owner did not
    /// stop it. Anything it lists whose file is gone is taken off the page. A notice says what was done.
    /// If Stop was recorded while the camera was still finishing a clip, the session is also finished here.
    ///
    /// Location is off if the session was switched off when it was last open, or if `locationOn`
    /// (the app's setting) is off now. A session that is only opened and read is left exactly as
    /// it was, so that reading it never makes it look changed since it was shared. `audioLength` reads an audio file's own length in
    /// milliseconds, or nil if it cannot.
    ///
    /// `clipLength` does the same for a video clip that was still recording when the app was cut
    /// off. Such a clip is kept if its file holds anything; the owner is told when its length
    /// cannot be read, since it may then not play.
    /// `rebuildInkPicture` puts a picture in place for a readable drawing whose row was never saved.
    public static func open(_ folder: SessionFolder, locationOn: Bool, clock: any SessionClock,
                            audio: any AudioRecording, location: any LocationProviding, ids: any IdSource,
                            inkFileNumbers: InkFileNumbers = InkFileNumbers(),
                            audioLength: (URL) -> Int?,
                            clipLength: (URL) -> Int? = { _ in nil },
                            rebuildInkPicture: (InkFiles, Instant, UTCOffset) -> Bool = { _, _, _ in false },
                            inkStrokes: (URL) -> [InkFound]? = { _ in nil }) throws -> SessionController {
        guard FileManager.default.fileExists(atPath: folder.sessionJSON.path) else {
            throw SessionControllerError.notASession(folder.url.lastPathComponent)
        }
        let loaded = try SessionStore.load(folder)
        let repaired = SessionStore.droppingMissingFiles(from: loaded, in: folder)
        removeEmptyClipFiles(repaired.dropped, in: folder)
        let audioWasCutOff = loaded.spans.contains { $0.endedBy == nil }
        let wasCutOff = audioWasCutOff || loaded.hasOpenClip
        let pendingStoppedClip = stoppedClipFilesAwaitingChecksums(in: loaded).last
        let wasFinished = SessionCheck.isFinished(loaded)
        var timeline = SessionTimeline(resuming: repaired.manifest, ids: ids)
        var notices: [SessionNotice] = []

        // Restore a first block before marking the crash, so its time can inform the marker.
        var restoredInk = Set<String>()
        var restoredChecksums: [String: String] = [:]
        for files in SessionStore.unlistedInk(in: folder, manifest: loaded) {
            let data = folder.url(forRelativePath: files.data)
            let picture = folder.url(forRelativePath: files.picture)
            guard let drawing = inkStrokes(data),
                  let began = drawing.map(\.at).min(),
                  drawing.allSatisfy({ $0.bounds.count == 4 && $0.bounds.allSatisfy(\.isFinite) }) else { continue }
            // PencilKit saves the instant. Use the last recorded offset before that stroke.
            let offset = loaded.items.last { $0.placement.at <= began }?.placement.utcOffset ?? loaded.utcOffset
            guard rebuildInkPicture(files, began, offset), holdsSomething(picture) else { continue }
            if wasFinished {
                // Keep the earlier checksums. They still describe what was last saved there.
                guard let pictureSum = try? SHA256Hex.ofFile(at: picture),
                      let dataSum = try? SHA256Hex.ofFile(at: data) else { continue }
                restoredChecksums[files.picture] = pictureSum
                restoredChecksums[files.data] = dataSum
            }
            timeline.restoreInk(files: files, drawing: drawing, at: began, utcOffset: offset)
            restoredInk.insert(files.data)
        }
        if !restoredChecksums.isEmpty { timeline.setChecksums(restoredChecksums) }

        if wasCutOff {
            notices.append(audioWasCutOff ? .recovered(dropped: repaired.dropped) : .clipRecovered(dropped: repaired.dropped))
            // Close what was left open, at the audio's own length.
            if timeline.needsRecovery {
                let openAudio = repaired.manifest.spans.last { $0.endedBy == nil }.map { folder.url(forRelativePath: $0.file) }
                // A clip cut off with it: its length is whatever its file can still say.
                var clipLengths: [String: Int] = [:]
                var clipMayNotPlay = false
                for item in repaired.manifest.items {
                    guard case .video(_, _, nil, _, let file, _, _) = item else { continue }
                    if let length = clipLength(folder.url(forRelativePath: file)), length > 0 {
                        clipLengths[file] = length
                    } else {
                        clipMayNotPlay = true
                    }
                }
                try timeline.recoverAfterCrash(spanDurationMs: openAudio.flatMap(audioLength), clipDurationsMs: clipLengths,
                                               at: clock.now(), audioWasCutOff: audioWasCutOff)
                if clipMayNotPlay {
                    notices.append(.clipCutShort)
                }
            } else {
                // Everything that was open was among the files that never reached the disk.
                timeline.addCrashMarker(audioWasCutOff: audioWasCutOff)
            }
        } else if !repaired.dropped.isEmpty {
            notices.append(.filesMissing(repaired.dropped))
        }

        if let pending = pendingStoppedClip {
            for case let .video(placement, _, _, _, file, _, _) in timeline.manifest.items where file == pending {
                let duration = clipLength(folder.url(forRelativePath: file))
                if let duration, duration > 0 {
                    try timeline.setClip(id: placement.id, length: .file(duration))
                } else {
                    try timeline.setClip(id: placement.id, length: .unknown)
                    notices.append(.clipCutShort)
                }
            }
        }
        if wasCutOff || pendingStoppedClip != nil {
            let unlisted = unlistedMedia(in: folder, manifest: timeline.manifest)
            if !unlisted.isEmpty {
                notices.append(.filesNotListed(unlisted))
            }
        }

        // Handwriting: a block's files are written before the session lists what they hold, so a
        // session that was not finished may list strokes its drawing no longer has, or miss some.
        // A finished session's listed blocks were closed properly and are left alone.
        let mended = wasFinished ? 0 : try bringInkIntoLine(&timeline, in: folder, excluding: restoredInk, reading: inkStrokes)
        if mended + restoredInk.count > 0 {
            notices.append(.inkRepaired(mended + restoredInk.count))
        }

        // Location: what the session itself last said, unless the app's setting has been turned off since.
        var sessionSaysOn = true
        for item in timeline.manifest.items {
            if case .marker(_, let type, _) = item {
                if type == .locationOff { sessionSaysOn = false }
                if type == .locationOn { sessionSaysOn = true }
            }
        }
        let controller = SessionController(timeline: timeline, folder: folder, locationOn: sessionSaysOn && locationOn,
                                           clock: clock, audio: audio, location: location, inkFileNumbers: inkFileNumbers)
        controller.notices = notices
        let changed = !notices.isEmpty
        // The page is told when something is next added, not now: see `owesLocationOffLine`.
        controller.owesLocationOffLine = sessionSaysOn && !locationOn
        if wasCutOff || pendingStoppedClip != nil {
            // Everything is closed now, so the session is made complete as it stands: it can be
            // copied out and checked without anyone having to open it and press Stop. The owner can
            // still resume it; that makes it unfinished again until the next Stop.
            controller.renameFolderIfNeeded()
            controller.finish()
        } else if !restoredInk.isEmpty && !wasFinished && lastRecordingMarker(in: loaded) == .stopped {
            controller.finish()
        } else if changed {
            controller.save()
        }
        return controller
    }

    // MARK: - Recording

    public func pause() {
        wantsToRecord = false
        interruptionReason = nil
        guard isRecording else { return }
        endSpan(by: .pause, detail: nil)
        renameFolderIfNeeded()
        save()
    }

    /// Starts recording again, into a new audio file. If the microphone cannot be had just now,
    /// recording starts as soon as it can (see `interruptionEnded`).
    public func resume() {
        guard !isRecording else { return }
        writeLocationOffLineIfOwed()
        wantsToRecord = true
        beginSpan()
        save()
    }

    // MARK: - Video clips

    /// Call when the owner taps Video. Gives the camera where to write the clip, the moment and
    /// place to write inside it, and whether it may have sound. Nothing is listed until
    /// `clipStarted`. Nil if a clip is already being made: one at a time.
    ///
    /// Every request must be answered with exactly one `clipEnded` or `clipFailed`.
    public func prepareClip() -> ClipRequest? {
        guard clipInFlight == nil else { return nil }
        // The page stays in the order things were made: the handwriting before the clip is closed first.
        closeInk()
        let wasFinished = isFinished
        writeLocationOffLineIfOwed()
        let now = clock.now()
        // Counting what is listed and what is already on disk; then never below a number handed out before.
        let free = SessionStore.nextFile(.video, ext: "mov", in: manifest, onDiskIn: folder)
        let digits = free.dropFirst("video/clip-".count).prefix { $0.isNumber }
        let number = max(Int(digits) ?? 1, highestClipNumber + 1)
        highestClipNumber = number
        let name = String(number)
        let file = "video/clip-" + String(repeating: "0", count: max(0, 4 - name.count)) + name + ".mov"
        ensureSubfolder(of: file)
        let request = ClipRequest(file: file, url: folder.url(forRelativePath: file), moment: now,
                                  place: Place.stamp(from: location.latest, enabled: isLocationOn, now: now.wall),
                                  sound: isRecording)
        clipInFlight = ClipInFlight(request: request, finishAfter: wasFinished)
        return request
    }

    /// The camera has begun writing the clip. It goes on the page, as still recording, at the
    /// moment the camera says its first frame was taken, or else at the moment it was asked for.
    public func clipStarted(_ request: ClipRequest, at began: Moment? = nil) {
        guard var clip = clipInFlight, clip.request == request, clip.itemId == nil else { return }
        guard let id = list(request, at: began ?? request.moment) else { return }
        clip.itemId = id
        if clip.closedByStop {
            // Stop came before the camera had begun: the clip is closed as soon as it is on the page.
            attempt { try timeline.endClip(id: id, by: .stop, at: clock.now()) }
        }
        clipInFlight = clip
        save()
    }

    /// The camera has finished the clip's file. `reason` is why it ended, `fileLengthMs` the
    /// file's own length when the camera knows it, and `ended` the moment it really ended. That
    /// moment is used for the line on the page and when the file's length is unknown.
    public func clipEnded(_ request: ClipRequest, by reason: ClipEnd, fileLengthMs: Int? = nil, at ended: Moment? = nil) {
        guard let clip = clipInFlight, clip.request == request else { return }      // answered already, or not ours
        clipInFlight = nil
        let end = ended ?? clock.now()
        guard Self.holdsSomething(request.url) else {
            clipWasNotSaved(clip, at: end)
            return
        }
        let length: ClipLength = fileLengthMs.map { .file($0) } ?? .byTheClock
        if let id = clip.itemId {
            if clip.closedByStop {
                // Already closed, as ended by Stop. Only the file's own length is news.
                if let fileLengthMs {
                    attempt { try timeline.setClip(id: id, length: .file(fileLengthMs)) }
                }
            } else {
                attempt { try timeline.endClip(id: id, by: reason, length: length, at: end) }
                sayWhyItEnded(reason, at: end)
            }
        } else if let id = list(request, at: request.moment) {
            // The camera never said it had begun, but the file is there: it is listed, and closed, now.
            attempt { try timeline.endClip(id: id, by: clip.closedByStop ? .stop : reason, length: length, at: end) }
            if !clip.closedByStop {
                sayWhyItEnded(reason, at: end)
            }
        }
        settle(after: clip)
    }

    /// The camera could not start, stopped by itself, or could not finish the file. Whatever it
    /// left on disk is kept and listed, marked as cut short; if it left nothing, the clip is
    /// taken off the page. Either way the owner is told.
    public func clipFailed(_ request: ClipRequest, fileLengthMs: Int? = nil, at ended: Moment? = nil) {
        guard let clip = clipInFlight, clip.request == request else { return }
        clipInFlight = nil
        let end = ended ?? clock.now()
        guard Self.holdsSomething(request.url) else {
            clipWasNotSaved(clip, at: end)
            return
        }
        let length: ClipLength = fileLengthMs.map { .file($0) } ?? .unknown
        if let id = clip.itemId {
            if clip.closedByStop {
                attempt { try timeline.setClip(id: id, length: length) }
            } else {
                attempt { try timeline.endClip(id: id, by: .interruption, length: length, at: end) }
                attempt { try timeline.addMarker(.clipEnded, detail: ClipEnd.interruption.rawValue, at: end) }
            }
        } else if let id = list(request, at: request.moment) {
            // It was never on the page, so the page needs no line saying it ended: the clip's own row says so.
            attempt { try timeline.endClip(id: id, by: clip.closedByStop ? .stop : .interruption, length: length, at: end) }
        }
        notices.append(.clipCutShort)
        settle(after: clip)
    }

    /// Puts a clip on the page. Nil, with a notice, if the timeline refuses.
    private func list(_ request: ClipRequest, at moment: Moment) -> String? {
        do {
            return try timeline.startClip(file: request.file, gps: request.place, sound: request.sound, at: moment)
        } catch {
            notices.append(.couldNotSave(Self.plain(error)))
            return nil
        }
    }

    /// A clip that ended without the owner asking leaves a line on the page where it ended, and
    /// the owner is told. A clip the owner ended, or that ended with the session, needs neither.
    private func sayWhyItEnded(_ reason: ClipEnd, at ended: Moment) {
        guard reason != .user, reason != .stop else { return }
        attempt { try timeline.addMarker(.clipEnded, detail: reason.rawValue, at: ended) }
        notices.append(.clipEnded(reason))
    }

    /// The camera answered, but nothing is on disk, or only an empty file.
    private func clipWasNotSaved(_ clip: ClipInFlight, at ended: Moment) {
        // An empty file holds nothing, and left in the folder it would be picked up as a video.
        if FileManager.default.fileExists(atPath: clip.request.url.path) {
            try? FileManager.default.removeItem(at: clip.request.url)
        }
        if let id = clip.itemId {
            attempt { try timeline.removeItem(id: id) }
            if !clip.closedByStop {
                attempt { try timeline.addMarker(.clipEnded, detail: "not-saved", at: ended) }
            }
        }
        notices.append(.clipNotSaved)
        settle(after: clip)
    }

    /// After a clip's answer: the session is made complete again if it was complete before the
    /// clip, or if Stop was waiting for the clip's file; the folder may take its new name.
    private func settle(after clip: ClipInFlight) {
        if clip.finishAfter && !isRecording && inkInFlight != nil {
            // A handwriting block is open, and its files may still change. The session is
            // finished when the block closes.
            inkInFlight?.owesFinish = true
            renameFolderIfNeeded()
            save()
        } else if clip.finishAfter && !isRecording {
            renameFolderIfNeeded()
            save()
            finish()
        } else {
            renameFolderIfNeeded()
            save()
        }
    }

    /// True when a file is there and has something in it. For a clip, an empty file is no file.
    private static func holdsSomething(_ url: URL) -> Bool {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber else { return false }
        return size.intValue > 0
    }

    /// Clip files that were dropped from the page because they hold nothing are removed, so that
    /// nothing is left in the folder for the workbench to pick up as a video.
    private static func removeEmptyClipFiles(_ dropped: [String], in folder: SessionFolder) {
        for path in dropped where path.hasPrefix("video/") {
            let url = folder.url(forRelativePath: path)
            if FileManager.default.fileExists(atPath: url.path), !holdsSomething(url) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// Ends the session: closes what is open, then gives every file its checksum. The session can
    /// still be read, added to, or resumed afterwards. Stopping a stopped session changes nothing.
    public func stop() {
        stop(keepingInkOpen: false)
    }

    /// Stops audio and ends any clip on the page immediately. When the app still has ink to write,
    /// finishing waits until it has written its files and closes the block.
    public func stop(keepingInkOpen: Bool) {
        wantsToRecord = false
        interruptionReason = nil
        if !keepingInkOpen { closeInk() }
        finishOpenNote()
        if isRecording {
            endSpan(by: .stop, detail: nil)
        } else if lastRecordingMarker != .stopped {
            attempt { try timeline.addMarker(.stopped, at: clock.now()) }
        }
        if keepingInkOpen {
            if inkInFlight == nil { prepareInk() }
            inkInFlight?.owesFinish = true
        }
        if var clip = clipInFlight {
            // The camera has not answered yet. The clip is closed on the page now, as ended by
            // Stop; the checksums wait for its file, and the session is finished when the answer comes.
            if let id = clip.itemId, !clip.closedByStop {
                attempt { try timeline.endClip(id: id, by: .stop, at: clock.now()) }
            }
            clip.closedByStop = true
            clip.finishAfter = true
            clipInFlight = clip
            save()
            return
        }
        renameFolderIfNeeded()
        // Saved before the files are read through, so being closed during that leaves a session
        // that was plainly stopped, not one that looks cut off.
        save()
        if !keepingInkOpen { finish() }
    }

    /// Something else took the microphone: a phone call, another app.
    public func interruptionBegan(reason: String) {
        if wantsToRecord {
            interruptionReason = reason
        }
        guard isRecording else { return }
        endSpan(by: .interruption, detail: reason)
        save()
    }

    /// The microphone may be free again. Recording starts if it should be running and is not.
    /// Safe to call at any time, and more than once: the app calls it when it is told an
    /// interruption has ended, when it comes back to the front, and on a timer while interrupted.
    public func interruptionEnded() {
        guard wantsToRecord, !isRecording else { return }
        beginSpan()
        save()
    }

    /// Closed spans by their audio's own length, plus the open one so far by the clock.
    public var recordedMilliseconds: Int {
        let closed = manifest.spans.reduce(0) { $0 + ($1.durationMs ?? 0) }
        return closed + (timeline.openSpanElapsedMs(at: clock.now()) ?? 0)
    }

    // MARK: - Notes

    /// The note being written now reads `text`.
    public func typing(_ text: String) {
        let wasOpen = writer.openNoteId
        attempt { try writer.typing(text, at: clock.now(), in: &timeline) }
        needsSave = true
        // A note's first character, and its removal, are saved at once; the rest at most every two seconds.
        if wasOpen != writer.openNoteId || clock.now().host - lastSaveHost >= Self.typingSaveInterval {
            save()
        }
    }

    /// The owner started a new paragraph or moved away from the note.
    public func finishNote() {
        finishOpenNote()
        save()
    }

    /// The owner changed an older note. Blank text removes it. An id that is not a note's does nothing.
    public func revise(noteId: String, text: String) {
        do {
            try writer.revise(id: noteId, text: text, at: clock.now(), in: &timeline)
        } catch TimelineError.noSuchItem {
            return
        } catch {
            notices.append(.couldNotSave(Self.plain(error)))
        }
        save()
    }

    // MARK: - Photos

    /// Call when the shutter is pressed. Gives the camera where to write the photo and what moment
    /// and place to write inside it. Nothing is listed in the session until `photoSaved`. Every
    /// request must be answered with exactly one `photoSaved` or `photoFailed`.
    ///
    /// The camera writes HEIC; `fileExtension` is for a stand-in that can only write something else.
    public func preparePhoto(fileExtension: String = "heic") -> PhotoRequest {
        // The page stays in the order things were made: the handwriting before the photo is closed first.
        closeInk()
        writeLocationOffLineIfOwed()
        let now = clock.now()
        // Counting what is listed and what is already on disk; then never below a number handed out before.
        let free = SessionStore.nextFile(.photo, ext: fileExtension, in: manifest, onDiskIn: folder)
        let digits = free.dropFirst("photos/photo-".count).prefix { $0.isNumber }
        let number = max(Int(digits) ?? 1, highestPhotoNumber + 1)
        highestPhotoNumber = number
        let name = String(number)
        let file = "photos/photo-" + String(repeating: "0", count: max(0, 4 - name.count)) + name + "." + fileExtension
        photosInFlight.insert(file)
        ensureSubfolder(of: file)
        return PhotoRequest(file: file, url: folder.url(forRelativePath: file), moment: now,
                            place: Place.stamp(from: location.latest, enabled: isLocationOn, now: now.wall))
    }

    /// The camera wrote the photo. It is placed where it was taken, even if recording has paused
    /// since. A finished session stays finished: the new photo is given its checksum at once.
    public func photoSaved(_ request: PhotoRequest) {
        guard photosInFlight.remove(request.file) != nil else { return }      // answered already
        guard FileManager.default.fileExists(atPath: folder.url(forRelativePath: request.file).path) else {
            notices.append(.couldNotTakePhoto("The photo was not saved."))
            renameFolderIfNeeded()
            return
        }
        let wasFinished = isFinished
        attempt { _ = try timeline.addPhoto(file: request.file, gps: request.place, at: request.moment) }
        if wasFinished, let sum = try? SHA256Hex.ofFile(at: folder.url(forRelativePath: request.file)) {
            timeline.setChecksums([request.file: sum])
        }
        renameFolderIfNeeded()
        save()
    }

    public func photoFailed(_ request: PhotoRequest, reason: String) {
        guard photosInFlight.remove(request.file) != nil else { return }
        notices.append(.couldNotTakePhoto(reason))
        renameFolderIfNeeded()
    }

    // MARK: - Handwriting

    /// The handwriting block being written or changed, once it has a stroke and is on the page.
    public var openInkId: String? { inkInFlight?.itemId }

    /// The two files of the block being written or changed. The app writes them, resolving each
    /// path against `folder` at every write, and then calls `inkWritten`.
    public var openInkFiles: InkFiles? { inkInFlight?.files }

    /// Call when the owner begins a new handwriting block. Closes a block that is open, finishes
    /// the note being typed, and hands out the block's two file names. Nothing is listed until
    /// `inkWritten` reports a stroke. Ink carries no place, so this never writes a location line.
    @discardableResult
    public func prepareInk() -> InkFiles {
        closeInk()
        if writer.openNoteId != nil {
            finishOpenNote()
            save()
        }
        let wasFinished = isFinished
        // Counting what is listed and what is already on disk; then never below a number handed out before.
        let free = SessionStore.nextFile(.inkPicture, ext: "png", in: manifest, onDiskIn: folder)
        let digits = free.dropFirst("ink/ink-".count).prefix { $0.isNumber }
        let number = inkFileNumbers.takeNext(for: manifest.id, firstFree: Int(digits) ?? 1)
        let name = String(number)
        let stem = "ink/ink-" + String(repeating: "0", count: max(0, 4 - name.count)) + name
        let files = InkFiles(picture: stem + ".png", data: stem + ".drawing")
        ensureSubfolder(of: files.picture)
        inkInFlight = InkInFlight(files: files, itemId: nil, finishAfter: wasFinished)
        return files
    }

    /// Call when a closed block is to be changed. Closes any other block that is open and
    /// finishes the note being typed. Nil, and nothing changes, for an id that is not a
    /// handwriting block's. Reopening the block that is already open changes nothing.
    ///
    /// On a finished session the block's two checksums are taken away, and that is saved, before
    /// the names are handed out: the app replaces the files before it reports them, and a
    /// checksum must never sit beside a file that has changed, even if the app is closed in
    /// between. Closing the block unchanged puts the same checksums back.
    public func reopenInk(id: String) -> InkFiles? {
        if let open = inkInFlight, open.itemId == id { return open.files }
        var found: InkFiles?
        for item in manifest.items {
            if case .ink(let placement, _, let file, _, let data, _, _) = item, placement.id == id {
                found = InkFiles(picture: file, data: data)
            }
        }
        guard let files = found else { return nil }
        closeInk()
        if writer.openNoteId != nil {
            finishOpenNote()
            save()
        }
        ensureSubfolder(of: files.picture)
        let wasFinished = isFinished
        if wasFinished, let block = inkBlock(id: id) {
            attempt { try timeline.setInk(id: id, strokes: block.strokes, endAt: block.endAt) }
            save()
        }
        inkInFlight = InkInFlight(files: files, itemId: id, finishAfter: wasFinished)
        return files
    }

    /// The open block's two files now hold exactly these strokes, in this order; `endedAt` is when
    /// the latest of them ended. The files are written first, so the session never lists a stroke
    /// its files do not have.
    ///
    /// The first report with a stroke puts the block on the page, at its earliest stroke's time.
    /// Every report that changes anything is saved at once: the app already holds back how often
    /// it writes the files, and a stroke that is in the files but not in the saved list would
    /// come back, after the app was closed, with no place on the audio.
    public func inkWritten(_ marks: [InkMark], endedAt: Instant?) {
        guard var ink = inkInFlight else { return }
        let block = ink.itemId.flatMap { inkBlock(id: $0) }
        if ink.itemId != nil, block == nil {
            // Taken off the page by another route (its files went missing). Nothing to add to.
            inkInFlight = nil
            return
        }
        let listed = block?.strokes ?? []
        var strokes: [InkStroke] = []
        // The earliest stroke of all, and the moment it began if the app could give one.
        var earliest: (at: Instant, began: Moment?)?
        for mark in marks {
            switch mark {
            case .kept(let index):
                guard listed.indices.contains(index) else { continue }
                strokes.append(listed[index])
            case .new(let began, let bounds):
                strokes.append(timeline.stroke(at: began, bounds: bounds))
                if earliest.map({ began.wall < $0.at }) ?? true { earliest = (began.wall, began) }
            case .found(let at, let bounds):
                strokes.append(InkStroke(at: at, spanId: nil, offsetMs: nil, bounds: bounds))
                if earliest.map({ at < $0.at }) ?? true { earliest = (at, nil) }
            }
        }
        if let id = ink.itemId, let block {
            // Nothing changed: the block's files are as they were, and so are its checksums.
            guard strokes != listed || endedAt.map({ max($0, block.at) }) != block.endAt else { return }
            attempt { try timeline.setInk(id: id, strokes: strokes, endAt: endedAt) }
            save()
        } else {
            // A block is listed by its first stroke. Until there is one, there is nothing to list.
            guard let earliest else { return }
            do {
                if let began = earliest.began {
                    ink.itemId = try timeline.addInk(file: ink.files.picture, data: ink.files.data, strokes: strokes,
                                                     endAt: endedAt, at: began)
                } else {
                    // The app could give that stroke a time but no moment. The block is listed
                    // all the same, at that time and with no place on the audio: its files hold
                    // handwriting, and a block that is not listed is deleted when it closes.
                    ink.itemId = try timeline.addInk(file: ink.files.picture, data: ink.files.data, strokes: strokes,
                                                     endAt: endedAt, foundAt: earliest.at, utcOffset: clock.now().utcOffset)
                }
                inkInFlight = ink
            } catch {
                notices.append(.couldNotSave(Self.plain(error)))
            }
            save()
        }
        if notices.last == .inkNotSaved {
            notices.removeLast()
        }
    }

    /// The app could not write the open block's files. Said once, until a write succeeds again.
    public func inkCouldNotBeWritten() {
        if notices.last != .inkNotSaved {
            notices.append(.inkNotSaved)
        }
    }

    /// The open block is closed: by Done, by choosing the keyboard, by a photo, a clip, Stop, or
    /// leaving the session. The app writes the block's files and reports them before calling this.
    ///
    /// A block with no stroke left is taken off the page and its two files are deleted, so that
    /// erased handwriting cannot be shared or imported. This is the one case in which the app
    /// deletes a file of a session it is keeping. A session that was finished when the block was
    /// opened is finished again, unless recording has started meanwhile; so is one whose clip
    /// answered while the block was open.
    public func closeInk() {
        guard let ink = inkInFlight else { return }
        inkInFlight = nil
        let block = ink.itemId.flatMap { inkBlock(id: $0) }
        if ink.owesFinish, !isRecording, clipInFlight == nil {
            // The whole session was waiting for this block: every file gets its checksum now.
            if block?.strokes.isEmpty ?? true {
                if let id = ink.itemId, block != nil {
                    attempt { try timeline.removeItem(id: id) }
                }
                Self.removeInkFiles(ink.files, in: folder)
            }
            finish()
            return
        }
        if let block, !block.strokes.isEmpty {
            if ink.finishAfter, !isRecording, !block.hasChecksums {
                var sums: [String: String] = [:]
                for path in [ink.files.picture, ink.files.data] {
                    if let sum = try? SHA256Hex.ofFile(at: folder.url(forRelativePath: path)) {
                        sums[path] = sum
                    }
                }
                if sums.count == 2 {
                    timeline.setChecksums(sums)
                } else {
                    notices.append(.inkNotSaved)
                }
            }
        } else {
            if let id = ink.itemId, block != nil {
                attempt { try timeline.removeItem(id: id) }
            }
            Self.removeInkFiles(ink.files, in: folder)
        }
        save()
    }

    /// What the page lists for a handwriting block, or nil when there is no such block.
    private func inkBlock(id: String) -> (at: Instant, endAt: Instant?, strokes: [InkStroke], hasChecksums: Bool)? {
        for item in manifest.items {
            if case .ink(let placement, let endAt, _, let sha256, _, let dataSha256, let strokes) = item, placement.id == id {
                return (placement.at, endAt, strokes, sha256 != nil && dataSha256 != nil)
            }
        }
        return nil
    }

    private static func removeInkFiles(_ files: InkFiles, in folder: SessionFolder) {
        for path in [files.picture, files.data] {
            let url = folder.url(forRelativePath: path)
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// Brings each block's list of strokes back in line with its drawing data, where `read` can
    /// read the data. Strokes are paired by time: one the drawing no longer has goes; one only the
    /// drawing has is added with its time and no place on the audio. A block whose drawing has no
    /// stroke is taken off the page and its files deleted. Returns how many blocks were changed.
    private static func bringInkIntoLine(_ timeline: inout SessionTimeline, in folder: SessionFolder,
                                         excluding restored: Set<String>,
                                         reading read: (URL) -> [InkFound]?) throws -> Int {
        var changed = 0
        for item in timeline.manifest.items {
            guard case .ink(let placement, let endAt, let file, _, let data, _, let listed) = item,
                  !restored.contains(data),
                  Manifest.isTidyRelativePath(data), Manifest.isTidyRelativePath(file),
                  let drawing = read(folder.url(forRelativePath: data)) else { continue }
            // When the latest stroke still in the drawing ended, where the drawing can say.
            let lastEnded = drawing.compactMap(\.ended).max()
            let strokes: [InkStroke] = InkMatch.marks(drawing: drawing, listed: listed).compactMap { mark in
                switch mark {
                case .kept(let index): return listed[index]
                case .found(let at, let bounds): return InkStroke(at: at, spanId: nil, offsetMs: nil, bounds: bounds)
                case .new: return nil
                }
            }
            if strokes.isEmpty {
                try timeline.removeItem(id: placement.id)
                removeInkFiles(InkFiles(picture: file, data: data), in: folder)
                changed += 1
            } else if strokes != listed {
                // The block ends when its latest stroke ended; where the drawing cannot say, no
                // earlier than that stroke began.
                let latest = strokes.map(\.at).max() ?? placement.at
                try timeline.setInk(id: placement.id, strokes: strokes, endAt: lastEnded ?? max(endAt ?? latest, latest))
                changed += 1
            }
        }
        return changed
    }

    // MARK: - Session details

    /// Switches location stamping. Turning it off stops every further stamp and writes a marker;
    /// nothing already saved is removed.
    public func setLocation(on: Bool) {
        if on && owesLocationOffLine {
            // Nothing was written about it being off, so there is nothing to take back.
            owesLocationOffLine = false
            isLocationOn = true
            return
        }
        guard on != isLocationOn else { return }
        isLocationOn = on
        attempt { try timeline.setLocation(enabled: on, at: clock.now()) }
        save()
    }

    private func writeLocationOffLineIfOwed() {
        guard owesLocationOffLine else { return }
        owesLocationOffLine = false
        attempt { try timeline.setLocation(enabled: false, at: clock.now()) }
        save()
    }

    /// Call when the location chip has a reading. Sets where the session began, once: only in the
    /// run that started the session with location on, and only within two minutes of the start.
    public func locationFixArrived() {
        guard canSetStartLocation, isLocationOn, manifest.startLocation == nil else { return }
        let now = clock.now().wall
        let elapsed = now.millisecondsSince1970 - manifest.createdAt.millisecondsSince1970
        guard (0...Self.startLocationWindowMs).contains(elapsed),
              let place = Place.stamp(from: location.latest, enabled: true, now: now) else { return }
        timeline.setStartLocation(place)
        save()
    }

    /// Renames the session. Its folder follows as soon as nothing is being recorded into it.
    public func setTitle(_ title: String) {
        timeline.setTitle(Self.tidy(title))
        renameFolderIfNeeded()
        save()
    }

    /// Participant codes, typed as one line: separated by commas or spaces.
    public func setParticipants(_ text: String) {
        let codes = text.split { $0 == "," || $0.isWhitespace }.map(String.init)
        timeline.setParticipants(codes)
        save()
    }

    public func page(style: ClockStyle) -> Page {
        Page(manifest, style: style)
    }

    public func clearNotices() {
        notices.removeAll()
    }

    /// Saves anything not yet saved. Call it on a timer and when the app leaves the screen.
    public func saveIfNeeded() {
        if needsSave { save() }
    }

    // MARK: - Inside

    /// One line: blank space at the ends removed, and any run of blank space or new lines inside made one space.
    private static func tidy(_ title: String) -> String {
        title.split { $0.isWhitespace }.joined(separator: " ")
    }

    /// An error as a few plain words. Raw error text is never shown to the owner.
    private static func plain(_ error: Error) -> String {
        if let store = error as? SessionStoreError {
            switch store {
            case .unwritable(let why): return "its record could not be written: \(why)"
            case .missingFile(let file): return "\(file) is missing"
            case .folderExists(let name): return "a folder named \(name) is already there"
            case .inconsistent(let problems):
                return problems.first.map { "\($0.path) \($0.message)" } ?? "its record does not add up"
            }
        }
        if error is TimelineError {
            return "something unexpected happened"
        }
        return "the session's folder could not be written to"
    }

    /// The latest thing the page says about recording.
    private var lastRecordingMarker: MarkerType? {
        Self.lastRecordingMarker(in: manifest)
    }

    private static func lastRecordingMarker(in manifest: Manifest) -> MarkerType? {
        for item in manifest.items.reversed() {
            if case .marker(_, let type, _) = item, type != .locationOff, type != .locationOn, type != .clipEnded {
                return type
            }
        }
        return nil
    }

    /// Media files in the session's own subfolders that the manifest does not list.
    private static func unlistedMedia(in folder: SessionFolder, manifest: Manifest) -> [String] {
        let listed = Set(SessionStore.listedFiles(in: manifest))
        return SessionCheck.filesOnDisk(under: folder.url).filter { path in
            SessionStore.subfolders.contains { path.hasPrefix($0 + "/") } && !listed.contains(path) && !SessionCheck.isMacLitter(path)
        }
    }

    /// Runs a change to the timeline that should not be able to fail here. If it does, the owner is told.
    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            notices.append(.couldNotSave(Self.plain(error)))
        }
    }

    private func ensureSubfolder(of file: String) {
        let directory = folder.url(forRelativePath: file).deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Starts a new audio file and opens a span for it. Returns false, with a notice, if the
    /// microphone cannot be had; `wantsToRecord` is left as it is, so it is tried again.
    @discardableResult
    private func beginSpan() -> Bool {
        let file = SessionStore.nextFile(.audio, ext: "m4a", in: manifest, onDiskIn: folder)
        ensureSubfolder(of: file)
        let began: Moment?
        do {
            began = try audio.start(writingTo: folder.url(forRelativePath: file))
        } catch {
            if notices.last != .couldNotRecord("the microphone is not available") {
                notices.append(.couldNotRecord("the microphone is not available"))
            }
            return false
        }
        // The session is being added to: a checksum must never sit beside a file that may change.
        timeline.clearChecksums()
        // And it is no longer to be made complete when a clip's answer comes in, or a block is closed.
        clipInFlight?.finishAfter = false
        inkInFlight?.finishAfter = false
        inkInFlight?.owesFinish = false
        attempt { _ = try timeline.startRecording(file: file, at: began ?? clock.now()) }
        interruptionReason = nil
        return true
    }

    private func endSpan(by end: SpanEnd, detail: String?) {
        let length = audio.stop()
        attempt { try timeline.endRecording(by: end, detail: detail, audioDurationMs: length, at: clock.now()) }
    }

    private func finishOpenNote() {
        attempt { try writer.finish(in: &timeline) }
        needsSave = true
    }

    /// The folder is named after the title, but is only renamed while nothing is being written into it.
    private func renameFolderIfNeeded() {
        guard !isRecording, photosInFlight.isEmpty, clipInFlight == nil else { return }
        if let renamed = try? SessionStore.renameToMatchTitle(folder, manifest: manifest) {
            folder = renamed
        }
    }

    /// Takes anything whose file has gone off the page, and says so.
    private func dropMissingFiles() {
        guard !isRecording else { return }
        let repaired = SessionStore.droppingMissingFiles(from: manifest, in: folder)
        guard !repaired.dropped.isEmpty else { return }
        Self.removeEmptyClipFiles(repaired.dropped, in: folder)
        attempt { try timeline.adopt(repaired: repaired.manifest) }
        notices.append(.filesMissing(repaired.dropped))
    }

    /// Gives every file its checksum and checks the session is complete. A listed file that has
    /// gone is taken off the page first, so one missing file can never leave a session that cannot
    /// be finished. On any other failure the session stays unfinished and the owner is told.
    private func finish() {
        dropMissingFiles()
        guard !isFinished else {
            save()
            return
        }
        do {
            timeline.setChecksums(try SessionStore.checksums(for: manifest, in: folder))
            if let first = manifest.problems(finished: true).first {
                timeline.clearChecksums()
                notices.append(.couldNotSave("the session could not be finished: \(first.path) \(first.message)"))
            }
        } catch {
            timeline.clearChecksums()
            notices.append(.couldNotSave("the session could not be finished: \(Self.plain(error))"))
        }
        save()
    }

    private func save() {
        do {
            try SessionStore.save(manifest, to: folder)
            needsSave = false
            lastSaveFailed = false
            lastSaveHost = clock.now().host
        } catch {
            needsSave = true
            if !lastSaveFailed {
                notices.append(.couldNotSave(Self.plain(error)))
            }
            lastSaveFailed = true
        }
    }
}
