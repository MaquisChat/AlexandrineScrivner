import XCTest
@testable import ScrivnerCore

/// A video clip from the tap to the camera's answer: what the page says while it records, how it
/// ends, and what Stop, a crash, a broken clip and a finished session each do with it.
final class SessionClipTests: XCTestCase {
    var root: URL!
    var clock: FakeClock!
    var audio: FakeAudio!
    var location: FakeLocation!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("clips-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        clock = FakeClock(); audio = FakeAudio(); location = FakeLocation()
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    /// Location is on unless a test says otherwise (there is no reading until a test gives one),
    /// so that the page does not begin with a "Location off" line in every test.
    func start(locationOn: Bool = true, title: String? = "Market visit") throws -> SessionController {
        try SessionController.start(title: title, participants: [], researcher: nil,
                                    device: DeviceInfo(model: "iPhone18,1", os: "iOS 27.1", app: "0.1.0"),
                                    locationOn: locationOn, in: root, clock: clock, audio: audio, location: location,
                                    ids: SeededIdSource(seed: 51))
    }
    func reopen(_ folder: SessionFolder, locationOn: Bool = true, clipLength: @escaping (URL) -> Int? = { _ in nil }) throws -> SessionController {
        audio = FakeAudio()
        return try SessionController.open(folder, locationOn: locationOn, clock: clock, audio: audio, location: location,
                                          ids: SeededIdSource(seed: 52), audioLength: { _ in 10_000 }, clipLength: clipLength)
    }
    @discardableResult
    func snap(_ c: SessionController) throws -> PhotoRequest {
        let request = c.preparePhoto()
        try Data("photo".utf8).write(to: request.url)
        c.photoSaved(request)
        return request
    }
    /// Asks for a clip and has the camera begin writing it.
    func begin(_ c: SessionController, line: UInt = #line) throws -> ClipRequest {
        let request = try XCTUnwrap(c.prepareClip(), line: line)
        try Data("clip".utf8).write(to: request.url)
        c.clipStarted(request)
        return request
    }
    func markers(_ c: SessionController) -> [String] {
        c.page(style: .twentyFourHour).rows.compactMap {
            if case .marker(let text) = $0.content { return text.components(separatedBy: " · ").first }
            return nil
        }
    }
    /// Every clip on the page, in order.
    func clips(_ c: SessionController) -> [(file: String, durationMs: Int?, endedBy: ClipEnd?, sound: Bool, sha256: String?, gps: GeoPoint?, placement: Placement)] {
        c.manifest.items.compactMap {
            if case .video(let p, let durationMs, let endedBy, let sound, let file, let sha256, let gps) = $0 {
                return (file, durationMs, endedBy, sound, sha256, gps, p)
            }
            return nil
        }
    }
    func onDisk(_ c: SessionController) throws -> Manifest { try SessionStore.load(c.folder) }
    func exists(_ c: SessionController, _ path: String) -> Bool {
        FileManager.default.fileExists(atPath: c.folder.url(forRelativePath: path).path)
    }
    /// What the checker finds, leaving out the one line that only says the session is still going.
    func faults(_ c: SessionController) -> [CheckFinding] {
        SessionCheck.folder(c.folder).findings.filter { $0.message != SessionCheck.unfinishedMessage }
    }

    // MARK: - The ordinary life of a clip

    func testAClipIsListedWhileItRecordsAndClosedWhenItEnds() throws {
        let c = try start()
        clock.advance(10)
        let request = try XCTUnwrap(c.prepareClip())
        XCTAssertEqual(request.file, "video/clip-0001.mov"); XCTAssertTrue(request.sound)
        XCTAssertEqual(clips(c).count, 0); XCTAssertFalse(c.isClipRecording)          // nothing is listed until the camera has begun
        try Data("clip".utf8).write(to: request.url)
        c.clipStarted(request)
        XCTAssertTrue(c.isClipRecording)
        XCTAssertEqual(c.page(style: .twentyFourHour).rows.last?.isStillRecording, true)
        XCTAssertEqual(clips(c).first?.placement.offsetMs, 10_000)
        XCTAssertEqual(try onDisk(c), c.manifest)                                       // saved as it happens
        clock.advance(7); XCTAssertEqual(c.clipElapsedMilliseconds, 7_000)
        clock.advance(5); c.clipEnded(request, by: .user)
        XCTAssertFalse(c.isClipRecording); XCTAssertNil(c.clipElapsedMilliseconds)
        XCTAssertEqual(clips(c).first?.durationMs, 12_000); XCTAssertEqual(clips(c).first?.endedBy, .user)
        XCTAssertEqual(c.notices, []); XCTAssertEqual(markers(c), ["Recording started"])
        XCTAssertEqual(try onDisk(c), c.manifest); XCTAssertEqual(faults(c), [])
    }
    func testAClipsFileLengthWinsOverTheClock() throws {
        let c = try start()
        try film(c, seconds: 10, clock: clock, fileLengthMs: 9_400)
        XCTAssertEqual(clips(c).first?.durationMs, 9_400)
    }
    func testAClipTakesTheMomentTheCameraSaysItBegan() throws {
        let c = try start()
        clock.advance(10)
        let request = try XCTUnwrap(c.prepareClip())
        try Data("clip".utf8).write(to: request.url)
        clock.advance(0.4); let began = clock.now(); clock.advance(0.3)                // the first frame came 400 ms after the tap; told 300 ms later still
        c.clipStarted(request, at: began)
        XCTAssertEqual(clips(c).first?.placement.at, began.wall); XCTAssertEqual(clips(c).first?.placement.offsetMs, 10_400)
    }
    func testAClipMadeWhilePausedHasNoSoundAndNoPlaceOnTheAudio() throws {
        let c = try start()
        clock.advance(5); c.pause()
        clock.advance(5); let request = try film(c, seconds: 4, clock: clock)
        XCTAssertFalse(request.sound)
        XCTAssertEqual(clips(c).first?.sound, false); XCTAssertNil(clips(c).first?.placement.spanId)
        XCTAssertEqual(c.page(style: .twentyFourHour).rows.last?.content, .video(file: "video/clip-0001.mov", length: "0:04", note: "no sound"))
        XCTAssertEqual(c.page(style: .twentyFourHour).rows.last?.isOnAudio, false)
        clock.advance(5); c.stop()                                                      // and on a session that has been stopped
        clock.advance(5); try film(c, seconds: 3, clock: clock)
        XCTAssertEqual(clips(c).map(\.sound), [false, false]); XCTAssertEqual(faults(c), [])
    }
    func testPausingAndResumingDuringAClipLeavesItOpen() throws {
        let c = try start()
        clock.advance(5); let request = try begin(c)
        clock.advance(5); c.pause()
        XCTAssertTrue(c.isClipRecording); XCTAssertNil(clips(c).first?.endedBy)
        clock.advance(5); c.resume()
        XCTAssertTrue(c.isClipRecording)
        clock.advance(5); c.clipEnded(request, by: .user)
        XCTAssertEqual(clips(c).count, 1); XCTAssertEqual(clips(c).first?.sound, true); XCTAssertEqual(clips(c).first?.durationMs, 15_000)
        XCTAssertEqual(c.manifest.spans.count, 2); XCTAssertEqual(markers(c), ["Recording started", "Paused", "Resumed"])
    }
    func testAnInterruptionDuringAClipLeavesItOpen() throws {
        let c = try start()
        clock.advance(5); let request = try begin(c)
        clock.advance(5); c.interruptionBegan(reason: "a phone call")
        XCTAssertTrue(c.isClipRecording); XCTAssertNil(clips(c).first?.endedBy)
        clock.advance(5); c.interruptionEnded()
        clock.advance(5); c.clipEnded(request, by: .user)
        XCTAssertEqual(clips(c).first?.sound, true); XCTAssertEqual(clips(c).first?.endedBy, .user)
        XCTAssertEqual(c.manifest.spans.count, 2)
    }
    func testPausingBetweenTheTapAndTheCamerasStartKeepsTheSoundAskedFor() throws {
        let c = try start()
        clock.advance(5); let request = try XCTUnwrap(c.prepareClip())                 // asked for with sound
        try Data("clip".utf8).write(to: request.url)
        clock.advance(0.2); c.pause()
        clock.advance(0.2); c.clipStarted(request)
        XCTAssertEqual(clips(c).first?.sound, true)                                    // what the camera was told, so the page and the file agree
        XCTAssertEqual(clips(c).first?.placement.offsetMs, 5_000)                      // and it sits where the tap was, on the audio that was recording then
    }
    func testAClipsSoundIsLiveOnlyWhileAudioIsRecording() throws {
        let c = try start()
        XCTAssertFalse(c.clipSoundIsLive)                                              // no clip
        clock.advance(5); let request = try begin(c)
        XCTAssertTrue(c.clipSoundIsLive)
        clock.advance(5); c.pause(); XCTAssertFalse(c.clipSoundIsLive)                 // off the record: the clip must be quiet too
        clock.advance(5); c.resume(); XCTAssertTrue(c.clipSoundIsLive)
        clock.advance(5); c.interruptionBegan(reason: "a phone call"); XCTAssertFalse(c.clipSoundIsLive)
        clock.advance(5); c.interruptionEnded(); XCTAssertTrue(c.clipSoundIsLive)
        c.clipEnded(request, by: .user); XCTAssertFalse(c.clipSoundIsLive)
        clock.advance(5); c.pause()
        clock.advance(5); let silent = try begin(c)                                    // begun while paused: never has sound
        XCTAssertFalse(c.clipSoundIsLive)
        clock.advance(5); c.resume(); XCTAssertFalse(c.clipSoundIsLive)
        c.clipEnded(silent, by: .user)
    }
    func testAudioIsUntouchedByAClip() throws {
        let plain = try start(title: "Plain")
        clock.advance(30); audio.lengthOnStop = 30_000; plain.stop()
        clock = FakeClock(); audio = FakeAudio()
        let withClip = try start(title: "With a clip")
        clock.advance(10); try film(withClip, seconds: 10, clock: clock)
        clock.advance(10); audio.lengthOnStop = 30_000; withClip.stop()
        XCTAssertEqual(withClip.manifest.spans.map(\.durationMs), plain.manifest.spans.map(\.durationMs))
        XCTAssertEqual(withClip.manifest.spans.count, 1); XCTAssertEqual(withClip.recordedMilliseconds, plain.recordedMilliseconds)
        XCTAssertEqual(audio.started.count, 1)                                         // one audio file, never restarted
    }
    func testAPhotoDuringAClip() throws {
        let c = try start()
        clock.advance(5); let request = try begin(c)
        clock.advance(5); try snap(c)
        XCTAssertTrue(c.isClipRecording)
        clock.advance(5); c.clipEnded(request, by: .user)
        XCTAssertEqual(c.manifest.items.map(\.kind), ["marker", "video", "photo"])
        XCTAssertEqual(c.manifest.items.map(\.placement.offsetMs), [0, 5_000, 10_000])
        XCTAssertEqual(clips(c).first?.durationMs, 10_000)
    }

    // MARK: - Ending without being asked

    func testAClipEndedByLeavingTheAppWritesALineAndTellsTheOwner() throws {
        let c = try start()
        clock.advance(5); let request = try begin(c)
        clock.advance(8); let left = clock.now()
        clock.advance(30)                                                               // the camera's answer only reaches us on the way back
        c.clipEnded(request, by: .background, fileLengthMs: 8_000, at: left)
        XCTAssertEqual(markers(c), ["Recording started", "Video clip ended: the app left the screen"])
        XCTAssertEqual(c.manifest.items.last?.placement.at, left.wall)                 // when it ended, not when we heard
        XCTAssertEqual(c.manifest.items.last?.placement.offsetMs, 13_000)
        XCTAssertEqual(c.notices, [.clipEnded(.background)])
        XCTAssertEqual(clips(c).first?.endedBy, .background); XCTAssertEqual(clips(c).first?.durationMs, 8_000)
        XCTAssertEqual(c.recorderState, .recording)                                    // the audio carried on
        XCTAssertFalse(c.isClipRecording)
        XCTAssertEqual(c.prepareClip()?.file, "video/clip-0002.mov")                  // and nothing restarted it: the next clip is a new one
        XCTAssertTrue(NotesMarkdown.render(c.manifest).contains("*Video clip ended: the app left the screen*"))
    }

    func testAClipWithNoFileLengthUsesTheMomentItEnded() throws {
        let c = try start()
        clock.advance(5); let request = try begin(c)
        clock.advance(8); let left = clock.now()
        clock.advance(30)

        c.clipEnded(request, by: .background, at: left)

        XCTAssertEqual(clips(c).first?.durationMs, 8_000)
        XCTAssertEqual(c.manifest.items.last?.placement.at, left.wall)
    }
    func testAClipEndedByTheOwnerWritesNoLine() throws {
        let c = try start()
        clock.advance(5); try film(c, seconds: 5, clock: clock)
        XCTAssertEqual(markers(c), ["Recording started"]); XCTAssertEqual(c.notices, [])
    }
    func testAClipEndedByLockOrInterruptionSaysWhich() throws {
        let c = try start()
        clock.advance(5); try film(c, seconds: 5, by: .lock, clock: clock)
        clock.advance(5); try film(c, seconds: 5, by: .interruption, clock: clock)
        XCTAssertEqual(markers(c), ["Recording started", "Video clip ended: the screen locked", "Video clip ended: an interruption"])
        XCTAssertEqual(c.notices, [.clipEnded(.lock), .clipEnded(.interruption)])
    }

    // MARK: - Location

    func testAClipCarriesAPlaceWhenLocationIsOnAndFresh() throws {
        location.fix(at: clock.now().wall)
        let c = try start(locationOn: true)
        clock.advance(20); location.fix(at: clock.now().wall)
        let request = try film(c, seconds: 5, clock: clock)
        XCTAssertEqual(request.place, GeoPoint(lat: 27.7046, lon: 85.3076, alt: 1300, accuracyM: 5))
        XCTAssertEqual(clips(c).first?.gps, request.place)
    }
    func testAClipCarriesNoPlaceWhenLocationIsOff() throws {
        location.fix(at: clock.now().wall)
        let c = try start(locationOn: false)
        clock.advance(5); location.fix(at: clock.now().wall)
        let request = try film(c, seconds: 5, clock: clock)
        XCTAssertNil(request.place); XCTAssertNil(clips(c).first?.gps)
        let on = try start(locationOn: true, title: "Switched")
        clock.advance(5); on.setLocation(on: false)
        clock.advance(5); location.fix(at: clock.now().wall)
        XCTAssertNil(try film(on, seconds: 5, clock: clock).place)
    }
    func testAStaleReadingGivesAClipNoPlace() throws {
        location.fix(at: clock.now().wall)
        let c = try start(locationOn: true)
        clock.advance(61)                                                               // the only reading is 61 s old
        XCTAssertNil(try film(c, seconds: 5, clock: clock).place)
    }
    func testSwitchingLocationOffDuringAClipKeepsItsPlace() throws {
        location.fix(at: clock.now().wall)
        let c = try start(locationOn: true)
        clock.advance(5); location.fix(at: clock.now().wall)
        let request = try begin(c)
        clock.advance(5); c.setLocation(on: false)
        clock.advance(5); c.clipEnded(request, by: .user)
        XCTAssertNotNil(clips(c).first?.gps)                                           // places already saved stay; the file has it too
        XCTAssertEqual(markers(c), ["Recording started", "Location off"])
    }
    func testAClipOnAReopenedSessionWritesTheOwedLocationOffLineFirst() throws {
        location.fix(at: clock.now().wall)
        let c = try start(locationOn: true)
        clock.advance(5); c.stop()
        let again = try reopen(c.folder, locationOn: false)                             // the setting was turned off since
        XCTAssertEqual(markers(again), ["Recording started", "Stopped"])               // reading it wrote nothing
        clock.advance(5); location.fix(at: clock.now().wall)
        let request = try XCTUnwrap(again.prepareClip())
        XCTAssertNil(request.place)
        XCTAssertEqual(markers(again), ["Recording started", "Stopped", "Location off"])   // said before the clip it explains
    }

    // MARK: - Names, and one at a time

    func testClipNumbersAreNeverReused() throws {
        let c = try start()
        clock.advance(5); let first = try XCTUnwrap(c.prepareClip())
        c.clipFailed(first)                                                             // it never began: nothing listed, nothing on disk
        clock.advance(5); XCTAssertEqual(c.prepareClip()?.file, "video/clip-0002.mov")
    }
    func testAClipNameAlreadyOnDiskIsNotHandedOut() throws {
        let c = try start()
        try Data("left over".utf8).write(to: c.folder.url(forRelativePath: "video/clip-0001.mov"))
        clock.advance(5); XCTAssertEqual(c.prepareClip()?.file, "video/clip-0002.mov")
    }
    func testOnlyOneClipAtATime() throws {
        let c = try start()
        clock.advance(5); let request = try XCTUnwrap(c.prepareClip())
        XCTAssertNil(c.prepareClip())                                                   // asked for, not yet begun
        try Data("clip".utf8).write(to: request.url); c.clipStarted(request)
        XCTAssertNil(c.prepareClip())                                                   // recording
        clock.advance(5); c.clipEnded(request, by: .user)
        XCTAssertNotNil(c.prepareClip())
    }
    func testASecondAnswerIsIgnored() throws {
        let c = try start()
        clock.advance(5); let request = try film(c, seconds: 5, clock: clock)
        let after = c.manifest
        clock.advance(5); c.clipEnded(request, by: .background); c.clipFailed(request); c.clipStarted(request)
        XCTAssertEqual(c.manifest, after); XCTAssertEqual(c.notices, [])
    }
    func testAnAnswerForSomeoneElsesRequestIsIgnored() throws {
        let c = try start()
        let other = try start(title: "Another session")
        clock.advance(5); let theirs = try begin(other)
        let mine = try begin(c)
        let before = c.manifest
        c.clipEnded(theirs, by: .user); c.clipFailed(theirs)
        XCTAssertEqual(c.manifest, before); XCTAssertTrue(c.isClipRecording); XCTAssertEqual(c.notices, [])
        c.clipEnded(mine, by: .user); other.clipEnded(theirs, by: .user)
    }

    // MARK: - A clip that breaks

    func testAClipThatNeverStartedLeavesNothingBehind() throws {
        let c = try start()
        clock.advance(5); let request = try XCTUnwrap(c.prepareClip())
        c.clipFailed(request)
        XCTAssertEqual(clips(c).count, 0); XCTAssertEqual(markers(c), ["Recording started"])
        XCTAssertEqual(c.notices, [.clipNotSaved]); XCTAssertFalse(c.isClipRecording)
        XCTAssertEqual(faults(c), [])
    }
    func testAClipThatBreaksIsKeptAndTheOwnerIsTold() throws {
        let c = try start()
        clock.advance(5); let request = try begin(c)
        clock.advance(8); c.clipFailed(request)                                         // the camera stopped by itself; something is on disk
        XCTAssertEqual(clips(c).first?.endedBy, .interruption); XCTAssertNil(clips(c).first?.durationMs)
        XCTAssertEqual(markers(c), ["Recording started", "Video clip ended: an interruption"])
        XCTAssertEqual(c.notices, [.clipCutShort]); XCTAssertFalse(c.isClipRecording)
        XCTAssertEqual(c.recorderState, .recording); XCTAssertEqual(faults(c), [])
    }
    func testAFailedClipKeepsItsMeasuredLengthAndEndTime() throws {
        let c = try start()
        clock.advance(5); let request = try begin(c)
        clock.advance(8); let ended = clock.now()
        clock.advance(30); c.clipFailed(request, fileLengthMs: 7_800, at: ended)

        XCTAssertEqual(clips(c).first?.durationMs, 7_800)
        XCTAssertEqual(clips(c).first?.endedBy, .interruption)
        XCTAssertEqual(c.manifest.items.last?.placement.at, ended.wall)
        XCTAssertEqual(markers(c), ["Recording started", "Video clip ended: an interruption"])
        XCTAssertEqual(c.notices, [.clipCutShort])
        XCTAssertEqual(faults(c), [])
    }
    func testAClipThatFailedBeforeItWasListedButLeftAFileIsListed() throws {
        let c = try start()
        clock.advance(5); let request = try XCTUnwrap(c.prepareClip())
        try Data("some of a clip".utf8).write(to: request.url)
        clock.advance(2); c.clipFailed(request)
        XCTAssertEqual(clips(c).map(\.file), ["video/clip-0001.mov"])                  // footage is never left lying unlisted
        XCTAssertEqual(clips(c).first?.endedBy, .interruption); XCTAssertNil(clips(c).first?.durationMs)
        XCTAssertEqual(clips(c).first?.placement.offsetMs, 5_000)
        XCTAssertEqual(markers(c), ["Recording started"]); XCTAssertEqual(c.notices, [.clipCutShort])
        XCTAssertEqual(faults(c), [])
    }
    func testAClipWhoseFileIsGoneIsTakenOffThePage() throws {
        let c = try start()
        clock.advance(5); let request = try begin(c)
        try FileManager.default.removeItem(at: request.url)
        clock.advance(5); c.clipEnded(request, by: .user)
        XCTAssertEqual(clips(c).count, 0)
        XCTAssertEqual(markers(c), ["Recording started", "Video clip not saved"]); XCTAssertEqual(c.notices, [.clipNotSaved])
        XCTAssertEqual(faults(c), [])
    }
    func testAClipWhoseFileIsEmptyIsTakenOffThePageAndTheFileRemoved() throws {
        let c = try start()
        clock.advance(5); let request = try XCTUnwrap(c.prepareClip())
        try Data().write(to: request.url); c.clipStarted(request)                       // the camera made the file and put nothing in it
        clock.advance(5); c.clipFailed(request)
        XCTAssertEqual(clips(c).count, 0); XCTAssertFalse(exists(c, "video/clip-0001.mov"))
        XCTAssertEqual(markers(c), ["Recording started", "Video clip not saved"]); XCTAssertEqual(c.notices, [.clipNotSaved])
        XCTAssertEqual(faults(c), [])
        clock.advance(5); let second = try XCTUnwrap(c.prepareClip())
        try Data().write(to: second.url); c.clipStarted(second)
        clock.advance(5); c.clipEnded(second, by: .user)                                // "ended", but there is nothing in it
        XCTAssertEqual(clips(c).count, 0); XCTAssertFalse(exists(c, second.file)); XCTAssertEqual(faults(c), [])
    }

    // MARK: - The folder's name

    func testTheFolderIsNotRenamedWhileAClipIsBeingWritten() throws {
        let c = try start()
        clock.advance(5); c.pause()
        let before = c.folder
        clock.advance(5); let request = try begin(c)
        c.setTitle("Stall holders")
        try snap(c); c.resume(); clock.advance(2); c.pause()                           // each of these would rename a folder nothing is written into
        XCTAssertEqual(c.folder, before)
        clock.advance(5); c.clipEnded(request, by: .user)
        XCTAssertTrue(c.folder.url.lastPathComponent.contains("Stall holders"))
        XCTAssertTrue(exists(c, "video/clip-0001.mov")); XCTAssertEqual(faults(c), [])
    }

    // MARK: - Stop

    func testStopEndsAnOpenClipAndWaitsForItsFile() throws {
        let c = try start()
        clock.advance(5); _ = try begin(c)
        clock.advance(8); c.stop()
        XCTAssertFalse(c.isRecording); XCTAssertEqual(c.recorderState, .stopped)       // the audio stops at once
        XCTAssertEqual(markers(c), ["Recording started", "Stopped"])
        XCTAssertEqual(clips(c).first?.endedBy, .stop); XCTAssertEqual(clips(c).first?.durationMs, 8_000)
        XCTAssertNil(clips(c).first?.sha256)                                           // the camera is still finishing the file
        XCTAssertFalse(c.isFinished); XCTAssertTrue(c.isClipRecording)
        XCTAssertEqual(try onDisk(c), c.manifest)
        clock.advance(1); c.stop()                                                      // pressing Stop again changes nothing
        XCTAssertEqual(markers(c), ["Recording started", "Stopped"])
    }

    func testReopeningAfterStopFinishesTheClipAndRenamesTheFolder() throws {
        let c = try start()
        let oldFolder = c.folder
        clock.advance(5); let request = try begin(c)
        clock.advance(8); c.stop()
        c.setTitle("Stall holders")
        XCTAssertEqual(c.folder, oldFolder)
        let saved = try onDisk(c)
        XCTAssertEqual(saved.title, "Stall holders")
        XCTAssertFalse(c.isFinished)
        XCTAssertTrue(SessionController.needsRepairOnOpen(saved))
        XCTAssertEqual(SessionController.stoppedClipFilesAwaitingChecksums(in: saved), [request.file])

        let recovered = try reopen(oldFolder, clipLength: { $0 == request.url ? 7_400 : nil })
        XCTAssertEqual(recovered.recorderState, .stopped)
        XCTAssertEqual(markers(recovered), ["Recording started", "Stopped"])
        XCTAssertEqual(clips(recovered).first?.durationMs, 7_400)
        XCTAssertEqual(clips(recovered).first?.endedBy, .stop)
        XCTAssertNotNil(clips(recovered).first?.sha256)
        XCTAssertTrue(recovered.isFinished)
        XCTAssertTrue(recovered.folder.url.lastPathComponent.contains("Stall holders"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldFolder.url.path))
        XCTAssertTrue(exists(recovered, request.file))
        XCTAssertEqual(SessionCheck.folder(recovered.folder).findings, [])
        XCTAssertFalse(SessionController.needsRepairOnOpen(try onDisk(recovered)))

        let reopened = try reopen(recovered.folder)
        XCTAssertEqual(reopened.manifest, recovered.manifest)
        XCTAssertEqual(reopened.notices, [])
    }

    func testReopeningAfterStopFinishesEvenWhenTheClipFileIsGone() throws {
        let c = try start()
        clock.advance(5); let request = try begin(c)
        clock.advance(8); c.stop()
        try FileManager.default.removeItem(at: request.url)

        let recovered = try reopen(c.folder)
        XCTAssertEqual(recovered.recorderState, .stopped)
        XCTAssertEqual(markers(recovered), ["Recording started", "Stopped"])
        XCTAssertTrue(clips(recovered).isEmpty)
        XCTAssertEqual(recovered.notices, [.filesMissing([request.file])])
        XCTAssertTrue(recovered.isFinished)
        XCTAssertEqual(SessionCheck.folder(recovered.folder).findings, [])
    }
    func testAnyAnswerAfterStopFinishesTheSession() throws {
        func stopped(_ title: String) throws -> (SessionController, ClipRequest) {
            clock = FakeClock(); audio = FakeAudio()
            let c = try start(title: title)
            clock.advance(5); let request = try begin(c)
            clock.advance(8); c.stop(); clock.advance(1)
            return (c, request)
        }
        // The camera finishes the file and says how long it is.
        let (first, a) = try stopped("One")
        first.clipEnded(a, by: .stop, fileLengthMs: 8_200)
        XCTAssertEqual(clips(first).first?.durationMs, 8_200); XCTAssertEqual(clips(first).first?.endedBy, .stop)
        XCTAssertTrue(first.isFinished); XCTAssertEqual(SessionCheck.folder(first.folder).findings, [])
        // It answers with another reason: Stop came first and stays the reason; nothing is added after "Stopped".
        let (second, b) = try stopped("Two")
        second.clipEnded(b, by: .background)
        XCTAssertEqual(clips(second).first?.endedBy, .stop); XCTAssertEqual(clips(second).first?.durationMs, 8_000)
        XCTAssertEqual(markers(second), ["Recording started", "Stopped"]); XCTAssertEqual(second.notices, [])
        XCTAssertTrue(second.isFinished); XCTAssertEqual(SessionCheck.folder(second.folder).findings, [])
        // It breaks, with something on disk: kept, its length unknown.
        let (third, d) = try stopped("Three")
        third.clipFailed(d)
        XCTAssertEqual(clips(third).first?.endedBy, .stop); XCTAssertNil(clips(third).first?.durationMs)
        XCTAssertEqual(markers(third), ["Recording started", "Stopped"]); XCTAssertEqual(third.notices, [.clipCutShort])
        XCTAssertTrue(third.isFinished); XCTAssertEqual(SessionCheck.folder(third.folder).findings, [])
        // It breaks, and the file is gone: off the page.
        let (fourth, e) = try stopped("Four")
        try FileManager.default.removeItem(at: e.url)
        fourth.clipFailed(e)
        XCTAssertEqual(clips(fourth).count, 0)
        XCTAssertEqual(markers(fourth), ["Recording started", "Stopped"]); XCTAssertEqual(fourth.notices, [.clipNotSaved])
        XCTAssertTrue(fourth.isFinished); XCTAssertEqual(SessionCheck.folder(fourth.folder).findings, [])
        XCTAssertFalse([first, second, third, fourth].contains { $0.isClipRecording })
    }
    func testStopBeforeTheCameraHasBegunFinishesWhenItAnswers() throws {
        let c = try start()
        clock.advance(5); let request = try XCTUnwrap(c.prepareClip())
        clock.advance(0.2); c.stop()
        XCTAssertFalse(c.isFinished)                                                    // a clip is on its way
        try Data("clip".utf8).write(to: request.url)
        clock.advance(0.2); c.clipStarted(request)
        clock.advance(1); c.clipEnded(request, by: .user, fileLengthMs: 900)
        XCTAssertEqual(clips(c).first?.endedBy, .stop); XCTAssertEqual(clips(c).first?.durationMs, 900)
        XCTAssertTrue(c.isFinished); XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
        XCTAssertEqual(markers(c), ["Recording started", "Stopped"])
    }
    func testAnAnswerAfterRecordingResumedDoesNotFinish() throws {
        let c = try start()
        clock.advance(5); let request = try begin(c)
        clock.advance(8); c.stop()
        clock.advance(2); c.resume()                                                    // the owner carries on before the camera has answered
        XCTAssertEqual(SessionController.stoppedClipFilesAwaitingChecksums(in: try onDisk(c)), [])
        clock.advance(1); c.clipEnded(request, by: .stop, fileLengthMs: 8_000)
        XCTAssertTrue(c.isRecording); XCTAssertFalse(c.isFinished)
        XCTAssertEqual(c.notices, [])                                                   // in particular no "could not be finished"
        XCTAssertEqual(clips(c).first?.endedBy, .stop); XCTAssertNil(clips(c).first?.sha256)
        clock.advance(5); c.stop()
        XCTAssertTrue(c.isFinished); XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }
    func testStopAfterTheClipHasEndedFinishesAtOnce() throws {
        let c = try start()
        clock.advance(5); try film(c, seconds: 5, clock: clock)
        clock.advance(5); c.stop()
        XCTAssertTrue(c.isFinished); XCTAssertNotNil(clips(c).first?.sha256)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }

    // MARK: - A finished session stays finished

    func testAClipOnAFinishedSessionLeavesItFinishedOnceItsFileIsFinal() throws {
        let c = try start()
        clock.advance(5); c.stop()
        XCTAssertTrue(c.isFinished)
        clock.advance(5); let request = try begin(c)
        XCTAssertFalse(c.isFinished)                                                    // while it records
        clock.advance(5); c.clipEnded(request, by: .user)
        XCTAssertTrue(c.isFinished); XCTAssertNotNil(clips(c).first?.sha256)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
        XCTAssertEqual(markers(c), ["Recording started", "Stopped"])                   // and it is still stopped
    }
    func testAPhotoDuringAClipOnAFinishedSessionLeavesItFinished() throws {
        let c = try start()
        clock.advance(5); c.stop()
        clock.advance(5); let request = try begin(c)
        clock.advance(2); try snap(c)
        clock.advance(2); c.clipEnded(request, by: .user)
        XCTAssertTrue(c.isFinished); XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }
    func testAClipThatBreaksOnAFinishedSessionLeavesItFinished() throws {
        let c = try start()
        clock.advance(5); c.stop()
        clock.advance(5); let kept = try begin(c)
        clock.advance(2); c.clipFailed(kept)
        XCTAssertTrue(c.isFinished); XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
        clock.advance(5); let lost = try XCTUnwrap(c.prepareClip())
        c.clipFailed(lost)
        XCTAssertTrue(c.isFinished); XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }
    func testOpeningAFinishedSessionWithClipsChangesNothing() throws {
        let c = try start()
        clock.advance(5); try film(c, seconds: 5, clock: clock)
        clock.advance(5); try film(c, seconds: 5, by: .background, clock: clock)
        clock.advance(5); c.stop()
        let before = try Data(contentsOf: c.folder.sessionJSON)
        clock.advance(60)
        let again = try reopen(c.folder, clipLength: { _ in 1 })
        again.saveIfNeeded()
        XCTAssertEqual(try Data(contentsOf: c.folder.sessionJSON), before)
        XCTAssertEqual(again.notices, []); XCTAssertTrue(again.isFinished); XCTAssertFalse(again.isClipRecording)
    }

    // MARK: - Closed in the middle of a clip

    /// A session abandoned with a clip recording: what is on disk when the app is killed.
    func killedMidClip() throws -> (folder: SessionFolder, clip: URL) {
        let c = try start()
        clock.advance(20); let request = try begin(c)
        clock.advance(6); c.saveIfNeeded()
        return (c.folder, request.url)
    }
    func testReopeningAfterBeingClosedMidClipKeepsTheClip() throws {
        let killed = try killedMidClip()
        clock.advance(3600)
        let c = try reopen(killed.folder, clipLength: { $0.lastPathComponent == "clip-0001.mov" ? 3_200 : nil })
        XCTAssertEqual(c.notices, [.recovered(dropped: [])])
        XCTAssertEqual(clips(c).first?.endedBy, .interruption); XCTAssertEqual(clips(c).first?.durationMs, 3_200)
        XCTAssertFalse(c.isClipRecording)
        XCTAssertTrue(c.isFinished); XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
        XCTAssertEqual(c.page(style: .twentyFourHour).rows.suffix(2).map(\.content),
                       [.video(file: "video/clip-0001.mov", length: "0:03", note: "ended by an interruption"),
                        .marker("Interrupted (the app was closed unexpectedly) · local time, UTC+5:45")])
        // With nothing able to read the file's length, the clip is still kept, and the owner is told it may not play.
        let again = try killedMidClip()
        let unread = try reopen(again.folder)
        XCTAssertNil(clips(unread).first?.durationMs); XCTAssertEqual(clips(unread).first?.endedBy, .interruption)
        XCTAssertEqual(unread.notices, [.recovered(dropped: []), .clipCutShort])
        XCTAssertTrue(unread.isFinished); XCTAssertEqual(SessionCheck.folder(unread.folder).findings, [])
    }
    func testReopeningWhenTheClipFileNeverReachedTheDisk() throws {
        let killed = try killedMidClip()
        try FileManager.default.removeItem(at: killed.clip)
        let c = try reopen(killed.folder)
        XCTAssertEqual(clips(c).count, 0)
        XCTAssertEqual(c.notices, [.recovered(dropped: ["video/clip-0001.mov"])])
        XCTAssertTrue(c.isFinished); XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }
    func testReopeningWhenTheClipFileIsEmpty() throws {
        let killed = try killedMidClip()
        try Data().write(to: killed.clip)                                               // the file was made; nothing reached it
        let c = try reopen(killed.folder, clipLength: { _ in 0 })
        XCTAssertEqual(clips(c).count, 0)
        XCTAssertEqual(c.notices, [.recovered(dropped: ["video/clip-0001.mov"])])
        XCTAssertFalse(FileManager.default.fileExists(atPath: killed.clip.path))       // it held nothing, so it is not left for the workbench to pick up
        XCTAssertTrue(c.isFinished); XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }

    func testAClipCutOffWhilePausedDoesNotInterruptTheAudio() throws {
        let c = try start()
        clock.advance(5); c.pause()
        clock.advance(5); _ = try begin(c)
        c.setTitle("Stall holders")
        clock.advance(5)

        let recovered = try reopen(c.folder, clipLength: { _ in 3_200 })
        XCTAssertEqual(recovered.recorderState, .paused)
        XCTAssertEqual(recovered.manifest.spans.map(\.endedBy), [.pause])
        XCTAssertEqual(markers(recovered), ["Recording started", "Paused", "Video clip ended when the app was closed unexpectedly"])
        XCTAssertEqual(recovered.notices, [.clipRecovered(dropped: [])])
        XCTAssertEqual(clips(recovered).first?.endedBy, .interruption)
        XCTAssertEqual(clips(recovered).first?.durationMs, 3_200)
        XCTAssertTrue(recovered.isFinished)
        XCTAssertTrue(recovered.folder.url.lastPathComponent.contains("Stall holders"))
        XCTAssertEqual(SessionCheck.folder(recovered.folder).findings, [])
    }

    func testAClipCutOffAfterStopLeavesTheRecorderStopped() throws {
        let c = try start()
        clock.advance(5); c.stop()
        clock.advance(5); _ = try begin(c)
        clock.advance(5)

        let recovered = try reopen(c.folder, clipLength: { _ in 3_200 })
        XCTAssertEqual(recovered.recorderState, .stopped)
        XCTAssertEqual(recovered.manifest.spans.map(\.endedBy), [.stop])
        XCTAssertEqual(markers(recovered), ["Recording started", "Stopped", "Video clip ended when the app was closed unexpectedly"])
        XCTAssertEqual(recovered.notices, [.clipRecovered(dropped: [])])
        XCTAssertTrue(recovered.isFinished)
        XCTAssertEqual(SessionCheck.folder(recovered.folder).findings, [])

        let reopened = try reopen(recovered.folder)
        XCTAssertEqual(reopened.recorderState, .stopped)
        XCTAssertEqual(reopened.manifest, recovered.manifest)
        XCTAssertEqual(reopened.notices, [])
    }

    func testAClipCutOffAfterStopStillHasItsOwnMarkerWhenTheFileIsGone() throws {
        let c = try start()
        clock.advance(5); c.stop()
        clock.advance(5); let request = try begin(c)
        try FileManager.default.removeItem(at: request.url)

        let recovered = try reopen(c.folder)
        XCTAssertEqual(recovered.recorderState, .stopped)
        XCTAssertEqual(markers(recovered), ["Recording started", "Stopped", "Video clip ended when the app was closed unexpectedly"])
        XCTAssertEqual(recovered.notices, [.clipRecovered(dropped: [request.file])])
        XCTAssertTrue(clips(recovered).isEmpty)
        XCTAssertTrue(recovered.isFinished)
        XCTAssertEqual(SessionCheck.folder(recovered.folder).findings, [])
    }

    // MARK: - Words

    func testNoticesAboutClipsAreSentences() throws {
        let c = try start()
        clock.advance(5); try film(c, seconds: 5, by: .background, clock: clock)
        clock.advance(5); let broken = try begin(c); c.clipFailed(broken)
        clock.advance(5); let never = try XCTUnwrap(c.prepareClip()); c.clipFailed(never)
        XCTAssertEqual(c.notices, [.clipEnded(.background), .clipCutShort, .clipNotSaved])
        XCTAssertEqual(c.notices.map(\.text), [
            "The video clip ended when the app left the screen. It was not started again.",
            "The video clip stopped because of a problem. What was recorded before that has been kept, but it may not play.",
            "The video clip could not be saved and is not on the page."
        ])
    }
}
