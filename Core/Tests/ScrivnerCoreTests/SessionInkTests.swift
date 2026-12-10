import XCTest
@testable import ScrivnerCore

/// A handwriting block from its first stroke to its closing: what is listed and when, what each
/// stroke keeps, what closes a block, and what Stop, a finished session, a renamed folder and a
/// closed app each do with it.
final class SessionInkTests: XCTestCase {
    var root: URL!
    var clock: FakeClock!
    var audio: FakeAudio!
    var location: FakeLocation!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ink-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        clock = FakeClock(); audio = FakeAudio(); location = FakeLocation()
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    func start(locationOn: Bool = true, title: String? = "Market visit", ids: any IdSource = SeededIdSource(seed: 61),
               inkFileNumbers: InkFileNumbers = InkFileNumbers()) throws -> SessionController {
        try SessionController.start(title: title, participants: [], researcher: nil,
                                    device: DeviceInfo(model: "iPad14,1", os: "iPadOS 27.1", app: "0.1.0"),
                                    locationOn: locationOn, in: root, clock: clock, audio: audio, location: location,
                                    ids: ids, inkFileNumbers: inkFileNumbers)
    }
    func reopen(_ folder: SessionFolder, locationOn: Bool = true, inkFileNumbers: InkFileNumbers = InkFileNumbers(),
                inkStrokes: @escaping (URL) -> [InkFound]? = { _ in nil }) throws -> SessionController {
        audio = FakeAudio()
        return try SessionController.open(folder, locationOn: locationOn, clock: clock, audio: audio, location: location,
                                          ids: SeededIdSource(seed: 62), inkFileNumbers: inkFileNumbers,
                                          audioLength: { _ in 10_000 }, inkStrokes: inkStrokes)
    }
    /// Puts something at each of the block's two paths, as the app does before it reports strokes.
    func write(_ c: SessionController, _ content: String = "ink", line: UInt = #line) throws {
        let files = try XCTUnwrap(c.openInkFiles, "no block is open", line: line)
        for path in [files.picture, files.data] {
            try Data((content + path).utf8).write(to: c.folder.url(forRelativePath: path))
        }
    }
    /// A stroke made now, `y` points down the canvas.
    func stroke(_ y: Double = 0) -> InkMark { .new(began: clock.now(), bounds: [10, y, 100, 20]) }
    /// The first stroke of a new block: names, files, then the report.
    @discardableResult
    func beginBlock(_ c: SessionController, y: Double = 0) throws -> InkFiles {
        let files = c.prepareInk()
        try write(c)
        c.inkWritten([stroke(y)], endedAt: clock.now().wall)
        return files
    }
    /// One more stroke in the open block, after everything it already has.
    func add(_ c: SessionController, y: Double, line: UInt = #line) throws {
        let id = try XCTUnwrap(c.openInkId, "no block is on the page", line: line)
        let have = try XCTUnwrap(inks(c).first { $0.placement.id == id }, line: line).strokes.count
        try write(c, "ink\(have + 1)")
        c.inkWritten((0..<have).map(InkMark.kept) + [stroke(y)], endedAt: clock.now().wall)
    }
    /// Every handwriting block on the page, in order.
    func inks(_ c: SessionController) -> [(placement: Placement, endAt: Instant?, file: String, sha256: String?, data: String, dataSha256: String?, strokes: [InkStroke])] {
        inks(c.manifest)
    }
    func inks(_ manifest: Manifest) -> [(placement: Placement, endAt: Instant?, file: String, sha256: String?, data: String, dataSha256: String?, strokes: [InkStroke])] {
        manifest.items.compactMap {
            if case .ink(let p, let endAt, let file, let sha256, let data, let dataSha256, let strokes) = $0 {
                return (p, endAt, file, sha256, data, dataSha256, strokes)
            }
            return nil
        }
    }
    func markers(_ c: SessionController) -> [String] {
        c.page(style: .twentyFourHour).rows.compactMap {
            if case .marker(let text) = $0.content { return text.components(separatedBy: " · ").first }
            return nil
        }
    }
    func exists(_ c: SessionController, _ path: String) -> Bool {
        FileManager.default.fileExists(atPath: c.folder.url(forRelativePath: path).path)
    }
    func onDisk(_ c: SessionController) throws -> Manifest { try SessionStore.load(c.folder) }

    // MARK: - Beginning

    func testNothingIsListedUntilTheFirstStroke() throws {
        let c = try start()
        let files = c.prepareInk()
        XCTAssertEqual(files, InkFiles(picture: "ink/ink-0001.png", data: "ink/ink-0001.drawing"))
        XCTAssertEqual(c.openInkFiles, files)
        XCTAssertNil(c.openInkId)
        c.inkWritten([], endedAt: nil)
        XCTAssertNil(c.openInkId)
        XCTAssertEqual(inks(c).count, 0)
    }

    func testTheFirstStrokeListsTheBlockAndSavesAtOnce() throws {
        let c = try start()
        clock.advance(65)
        try beginBlock(c, y: 40)
        let block = try XCTUnwrap(inks(c).first)
        XCTAssertEqual(c.openInkId, block.placement.id)
        XCTAssertEqual(block.placement.at, clock.now().wall)
        XCTAssertEqual(block.placement.offsetMs, 65_000)
        XCTAssertEqual(block.placement.spanId, c.manifest.spans[0].id)
        XCTAssertEqual([block.file, block.data], ["ink/ink-0001.png", "ink/ink-0001.drawing"])
        XCTAssertEqual(block.strokes, [InkStroke(at: clock.now().wall, spanId: c.manifest.spans[0].id, offsetMs: 65_000, bounds: [10, 40, 100, 20])])
        XCTAssertEqual(try onDisk(c), c.manifest)
        XCTAssertEqual(c.manifest.problems(finished: false), [])
    }

    func testABlocksNumbersAreNeverReused() throws {
        let c = try start()
        try beginBlock(c)
        try beginBlock(c)                                   // beginning another closes the first
        XCTAssertEqual(inks(c).map(\.file), ["ink/ink-0001.png", "ink/ink-0002.png"])
        // The second is emptied and goes; its number is not handed out again.
        try write(c, "empty")
        c.inkWritten([], endedAt: nil)
        c.closeInk()
        XCTAssertEqual(inks(c).map(\.file), ["ink/ink-0001.png"])
        XCTAssertEqual(c.prepareInk(), InkFiles(picture: "ink/ink-0003.png", data: "ink/ink-0003.drawing"))
    }

    func testClosingAndReopeningTheSessionKeepsItsInkNumbersUntilTheAppRelaunches() throws {
        let numbers = InkFileNumbers()
        let folder: SessionFolder
        do {
            let first = try start(title: nil, inkFileNumbers: numbers)
            try beginBlock(first)
            let erased = try beginBlock(first)
            try write(first, "empty")
            first.inkWritten([], endedAt: nil)
            first.closeInk()
            XCTAssertFalse(exists(first, erased.picture))
            XCTAssertFalse(exists(first, erased.data))
            let originalFolder = first.folder.url
            first.setTitle("Another title")
            first.stop()
            XCTAssertNotEqual(first.folder.url, originalFolder)
            folder = first.folder
        }

        let reopened = try reopen(folder, inkFileNumbers: numbers)
        XCTAssertEqual(reopened.prepareInk(), InkFiles(picture: "ink/ink-0003.png", data: "ink/ink-0003.drawing"))
        reopened.closeInk()

        clock.advance(60)
        let another = try start(ids: SeededIdSource(seed: 63), inkFileNumbers: numbers)
        XCTAssertEqual(another.prepareInk(), InkFiles(picture: "ink/ink-0001.png", data: "ink/ink-0001.drawing"))
        another.stop()

        let relaunched = try reopen(folder)
        XCTAssertEqual(relaunched.prepareInk(), InkFiles(picture: "ink/ink-0002.png", data: "ink/ink-0002.drawing"))
    }

    func testANameAlreadyOnDiskIsSkipped() throws {
        let first = try start()
        first.pause()
        // Left behind by a run that was closed before the block was listed.
        try Data("stray".utf8).write(to: first.folder.url(forRelativePath: "ink/ink-0001.drawing"))
        let c = try reopen(first.folder)
        XCTAssertEqual(c.prepareInk(), InkFiles(picture: "ink/ink-0002.png", data: "ink/ink-0002.drawing"))
    }

    func testStartingToWriteFinishesTheNoteBeingTyped() throws {
        let c = try start()
        c.typing("half a note  ")
        XCTAssertNotNil(c.openNoteId)
        c.prepareInk()
        XCTAssertNil(c.openNoteId)
        let texts: [String] = try onDisk(c).items.compactMap { if case .text(_, let text, _) = $0 { return text }; return nil }
        XCTAssertEqual(texts, ["half a note"])
    }

    // MARK: - Strokes

    func testEachStrokeKeepsItsOwnTimeAndPlace() throws {
        let c = try start()
        clock.advance(65)
        try beginBlock(c)
        clock.advance(5)
        try add(c, y: 30)
        clock.wallShiftMs = 3_600_000                       // the wall clock jumps; positions do not
        clock.advance(230)
        try add(c, y: 60)
        let block = try XCTUnwrap(inks(c).first)
        XCTAssertEqual(inks(c).count, 1)
        XCTAssertEqual(block.strokes.map(\.offsetMs), [65_000, 70_000, 300_000])
        XCTAssertEqual(block.strokes.map(\.bounds[1]), [0, 30, 60])
        XCTAssertEqual(block.strokes[1].at, clock.start.adding(milliseconds: 70_000))
        XCTAssertEqual(block.placement.offsetMs, 65_000)
    }

    func testABlockRunsOnAcrossAPause() throws {
        let c = try start()
        clock.advance(5)
        try beginBlock(c)
        clock.advance(5)
        c.pause()
        clock.advance(5)
        try add(c, y: 30)
        clock.advance(5)
        c.resume()
        clock.advance(5)
        try add(c, y: 60)
        let block = try XCTUnwrap(inks(c).first)
        let spans = c.manifest.spans.map(\.id)
        XCTAssertEqual(inks(c).count, 1)
        XCTAssertEqual(block.strokes.map(\.spanId), [spans[0], nil, spans[1]])
        XCTAssertEqual(block.strokes.map(\.offsetMs), [5_000, nil, 5_000])
        XCTAssertEqual(block.placement.spanId, spans[0])
        XCTAssertEqual(c.manifest.problems(finished: false), [])
        XCTAssertNotNil(c.openInkId)
    }

    func testEveryReportIsSavedAtOnce() throws {
        // The app writes a block's files at most every two seconds. Once it has, the list of
        // strokes is saved straight away: a stroke that is in the files but not in the saved list
        // would come back, after the app was closed, with no place on the audio.
        let c = try start()
        try beginBlock(c)
        clock.advance(0.5)
        try add(c, y: 30)
        XCTAssertEqual(inks(try onDisk(c)).first?.strokes.count, 2)
        clock.advance(0.1)
        try add(c, y: 60)
        XCTAssertEqual(inks(try onDisk(c)).first?.strokes.count, 3)
        XCTAssertEqual(try onDisk(c), c.manifest)
    }

    func testAFirstStrokeWithNoMomentStillListsTheBlockAtItsTime() throws {
        // A stroke the app can give a time but no moment (it was in the drawing before this run
        // knew of it). The block must still be listed: its files hold handwriting.
        let c = try start()
        clock.advance(5)
        let files = c.prepareInk()
        try write(c)
        let at = clock.now().wall.adding(milliseconds: -300)
        c.inkWritten([.found(at: at, bounds: [1, 2, 3, 4])], endedAt: at)
        let block = try XCTUnwrap(inks(c).first)
        XCTAssertEqual(block.placement.at, at)
        XCTAssertEqual(block.placement.utcOffset, clock.now().utcOffset)
        XCTAssertNil(block.placement.spanId)
        XCTAssertNil(block.placement.offsetMs)
        XCTAssertEqual(block.strokes, [InkStroke(at: at, spanId: nil, offsetMs: nil, bounds: [1, 2, 3, 4])])
        XCTAssertEqual(inks(try onDisk(c)).count, 1)
        // A stroke made later does not move the block.
        clock.advance(1)
        try add(c, y: 30)
        XCTAssertEqual(inks(c)[0].placement.at, at)
        c.closeInk()
        XCTAssertTrue(exists(c, files.picture))
        XCTAssertEqual(c.manifest.problems(finished: false), [])
    }

    func testAFirstReportListsTheBlockAtItsEarliestStroke() throws {
        // Two strokes in the first report, the earlier with no moment: the block is listed at the
        // earlier one, so that no stroke is before its block.
        let c = try start()
        clock.advance(5)
        c.prepareInk()
        try write(c)
        let early = clock.now().wall.adding(milliseconds: -900)
        c.inkWritten([stroke(40), .found(at: early, bounds: [1, 2, 3, 4])], endedAt: clock.now().wall)
        let block = try XCTUnwrap(inks(c).first)
        XCTAssertEqual(block.placement.at, early)
        XCTAssertNil(block.placement.offsetMs)
        XCTAssertEqual(block.strokes.map(\.offsetMs), [5_000, nil])
        XCTAssertEqual(c.manifest.problems(finished: false), [])
    }

    func testErasingIsWrittenAtOnce() throws {
        let c = try start()
        try beginBlock(c)
        clock.advance(0.5)
        try add(c, y: 30)
        clock.advance(0.1)
        try write(c, "erased")
        c.inkWritten([.kept(1)], endedAt: clock.now().wall)
        XCTAssertEqual(inks(try onDisk(c)).first?.strokes.map(\.bounds[1]), [30])
    }

    func testErasingTheFirstStrokeKeepsTheBlocksTimeAndPlace() throws {
        let c = try start()
        clock.advance(65)
        try beginBlock(c)
        let began = clock.now().wall
        clock.advance(10)
        try add(c, y: 30)
        try write(c, "erased")
        c.inkWritten([.kept(1)], endedAt: clock.now().wall)
        let block = try XCTUnwrap(inks(c).first)
        XCTAssertEqual(block.placement.at, began)
        XCTAssertEqual(block.placement.offsetMs, 65_000)
        XCTAssertEqual(block.strokes.map(\.offsetMs), [75_000])
    }

    func testEndAtIsWhatTheAppSaysTheLastStrokeEnded() throws {
        let c = try start()
        clock.advance(10)
        let began = clock.now()
        c.prepareInk()
        try write(c)
        c.inkWritten([.new(began: began, bounds: [0, 0, 5, 5])], endedAt: began.wall.adding(milliseconds: 1_400))
        XCTAssertEqual(inks(c).first?.endAt, began.wall.adding(milliseconds: 1_400))
        // A time before the block began cannot be when it ended.
        try write(c, "again")
        c.inkWritten([.kept(0), stroke(30)], endedAt: began.wall.adding(milliseconds: -5))
        XCTAssertEqual(inks(c).first?.endAt, began.wall)
        XCTAssertEqual(c.manifest.problems(finished: false), [])
    }

    func testAMarkThatNamesNoListedStrokeIsIgnored() throws {
        let c = try start()
        try beginBlock(c)
        try write(c, "again")
        c.inkWritten([.kept(0), .kept(7)], endedAt: clock.now().wall)
        XCTAssertEqual(inks(c).first?.strokes.count, 1)
    }

    func testReportingWithNoBlockOpenDoesNothing() throws {
        let c = try start()
        c.inkWritten([stroke()], endedAt: clock.now().wall)
        c.closeInk()
        c.closeInk()
        XCTAssertEqual(inks(c).count, 0)
        XCTAssertEqual(c.notices, [])
    }

    // MARK: - Closing

    func testAPhotoClosesTheBlockFirst() throws {
        let c = try start()
        try beginBlock(c)
        let request = c.preparePhoto()
        XCTAssertNil(c.openInkId)
        XCTAssertNil(c.openInkFiles)
        try Data("photo".utf8).write(to: request.url)
        c.photoSaved(request)
        try beginBlock(c)
        XCTAssertEqual(c.manifest.items.map(\.kind), ["marker", "ink", "photo", "ink"])
    }

    func testAClipClosesTheBlockFirst() throws {
        let c = try start()
        try beginBlock(c)
        let request = try XCTUnwrap(c.prepareClip())
        XCTAssertNil(c.openInkId)
        try Data("clip".utf8).write(to: request.url)
        c.clipStarted(request)
        c.clipEnded(request, by: .user)
        XCTAssertEqual(c.manifest.items.map(\.kind), ["marker", "ink", "video"])
    }

    func testPausingAndResumingDoNotCloseTheBlock() throws {
        let c = try start()
        try beginBlock(c)
        let id = c.openInkId
        c.pause()
        XCTAssertEqual(c.openInkId, id)
        c.resume()
        c.interruptionBegan(reason: "phone call")
        c.interruptionEnded()
        c.setLocation(on: false)
        c.setTitle("Harbour")
        c.setParticipants("P-014")
        c.saveIfNeeded()
        XCTAssertEqual(c.openInkId, id)
        XCTAssertNotNil(id)
    }

    func testAnEmptiedBlockLeavesThePageAndItsFilesAreDeleted() throws {
        let c = try start()
        let files = try beginBlock(c)
        try write(c, "nothing")
        c.inkWritten([], endedAt: nil)
        XCTAssertEqual(inks(try onDisk(c)).first?.strokes.count, 0)       // the erasing is on disk at once
        c.closeInk()
        XCTAssertEqual(inks(c).count, 0)
        XCTAssertEqual(inks(try onDisk(c)).count, 0)
        XCTAssertFalse(exists(c, files.picture))
        XCTAssertFalse(exists(c, files.data))
        c.stop()
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }

    func testABlockNeverListedLeavesNoFiles() throws {
        let c = try start()
        let files = c.prepareInk()
        try write(c)
        c.closeInk()
        XCTAssertFalse(exists(c, files.picture))
        XCTAssertFalse(exists(c, files.data))
        XCTAssertEqual(inks(c).count, 0)
    }

    // MARK: - Stop, and a session that was finished

    func testStopClosesTheBlockAndChecksBothFiles() throws {
        let c = try start()
        try beginBlock(c)
        c.stop()
        XCTAssertNil(c.openInkId)
        XCTAssertTrue(c.isFinished)
        let block = try XCTUnwrap(inks(c).first)
        XCTAssertNotNil(block.sha256)
        XCTAssertNotNil(block.dataSha256)
        XCTAssertNotEqual(block.sha256, block.dataSha256)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }

    func testStopWithABlockOpenAndAClipRecording() throws {
        let c = try start()
        let request = try XCTUnwrap(c.prepareClip())
        try Data("clip".utf8).write(to: request.url)
        c.clipStarted(request)
        try beginBlock(c)
        c.stop()
        XCTAssertNil(c.openInkId)
        XCTAssertFalse(c.isFinished)                        // waiting for the clip's file
        c.clipEnded(request, by: .stop)
        XCTAssertTrue(c.isFinished)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }

    func testStopEndsAudioAndClipWhileWaitingForPendingInk() throws {
        let c = try start()
        let request = try XCTUnwrap(c.prepareClip())
        try Data("clip".utf8).write(to: request.url)
        c.clipStarted(request)
        clock.advance(2)
        try beginBlock(c)
        let id = try XCTUnwrap(c.openInkId)
        clock.advance(1)
        let pending = stroke(40)
        clock.advance(1)

        c.stop(keepingInkOpen: true)
        XCTAssertFalse(audio.isRunning)
        XCTAssertEqual(c.recorderState, .stopped)
        XCTAssertTrue(c.manifest.items.contains {
            if case .video(_, _, .stop?, _, _, _, _) = $0 { return true }
            return false
        })
        XCTAssertEqual(c.openInkId, id)
        XCTAssertFalse(c.isFinished)
        c.clipEnded(request, by: .stop)
        XCTAssertFalse(c.isFinished)   // the clip is saved, but the drawing still needs to be written

        try write(c, "retried ink")
        c.inkWritten([.kept(0), pending], endedAt: clock.now().wall)
        XCTAssertEqual(inks(c)[0].strokes[1].offsetMs, 3_000)
        XCTAssertFalse(c.isFinished)
        c.closeInk()
        XCTAssertTrue(c.isFinished)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }

    func testStopWithPendingFirstStrokeWaitsWithoutListingUnsavedInk() throws {
        let c = try start()
        clock.advance(1)
        let pending = stroke()
        clock.advance(1)

        c.stop(keepingInkOpen: true)
        XCTAssertFalse(audio.isRunning)
        XCTAssertEqual(c.recorderState, .stopped)
        XCTAssertFalse(c.isFinished)
        let files = try XCTUnwrap(c.openInkFiles)
        XCTAssertNil(c.openInkId)
        XCTAssertTrue(inks(try onDisk(c)).isEmpty)
        XCTAssertFalse(exists(c, files.data))
        XCTAssertFalse(exists(c, files.picture))

        try write(c)
        c.inkWritten([pending], endedAt: clock.now().wall)
        XCTAssertEqual(inks(c).first?.strokes.first?.offsetMs, 1_000)
        c.closeInk()
        XCTAssertTrue(c.isFinished)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }

    func testInkOnAFinishedSessionClearsItsChecksumsWhileOpenAndFinishesAgainWhenClosed() throws {
        let c = try start()
        try beginBlock(c)
        let first = try XCTUnwrap(c.openInkId)
        c.stop()
        XCTAssertTrue(c.isFinished)
        let audioSum = c.manifest.spans[0].sha256

        // A new block on the finished session.
        clock.advance(60)
        try beginBlock(c)
        XCTAssertFalse(c.isFinished)
        XCTAssertEqual(c.manifest.spans[0].sha256, audioSum)             // nothing else lost its checksum
        c.closeInk()
        XCTAssertTrue(c.isFinished)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])

        // The first block, opened again: its checksums go before a file is touched.
        let before = inks(c)[0].sha256
        XCTAssertNotNil(c.reopenInk(id: first))
        XCTAssertFalse(c.isFinished)
        try add(c, y: 30)
        XCTAssertFalse(c.isFinished)
        XCTAssertNil(inks(c)[0].sha256)
        XCTAssertNil(inks(c)[0].dataSha256)
        XCTAssertNotNil(inks(c)[1].sha256)
        c.closeInk()
        XCTAssertTrue(c.isFinished)
        XCTAssertNotEqual(inks(c)[0].sha256, before)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
        XCTAssertEqual(try onDisk(c), c.manifest)
    }

    func testABlockOpenedAndClosedUnchangedKeepsItsChecksums() throws {
        let c = try start()
        try beginBlock(c)
        let id = try XCTUnwrap(c.openInkId)
        c.stop()
        let before = c.manifest
        XCTAssertNotNil(c.reopenInk(id: id))
        c.inkWritten([.kept(0)], endedAt: inks(c)[0].endAt)
        c.closeInk()
        XCTAssertEqual(c.manifest, before)
        XCTAssertTrue(c.isFinished)
    }

    func testReopeningABlockOnAFinishedSessionIsSavedAsUnfinishedBeforeAnythingIsWritten() throws {
        // The app replaces a block's files before it reports them. If the session still read as
        // finished on disk at that moment, a closed app would leave checksums beside changed files.
        let c = try start()
        try beginBlock(c)
        let id = try XCTUnwrap(c.openInkId)
        c.stop()
        let before = c.manifest
        XCTAssertNotNil(c.reopenInk(id: id))
        let saved = try onDisk(c)
        XCTAssertFalse(SessionCheck.isFinished(saved))
        XCTAssertNil(inks(saved)[0].sha256)
        XCTAssertNil(inks(saved)[0].dataSha256)
        XCTAssertNotNil(saved.spans[0].sha256)                          // only the block's own two
        // Closed again with nothing changed: finished again, with the same checksums as before.
        c.closeInk()
        XCTAssertTrue(c.isFinished)
        XCTAssertEqual(c.manifest, before)
        XCTAssertEqual(try onDisk(c), before)
    }

    func testEmptyingABlockOnAFinishedSessionLeavesItFinished() throws {
        let c = try start()
        try beginBlock(c)
        let id = try XCTUnwrap(c.openInkId)
        c.stop()
        let files = try XCTUnwrap(c.reopenInk(id: id))
        try write(c, "emptied")
        c.inkWritten([], endedAt: nil)
        c.closeInk()
        XCTAssertEqual(inks(c).count, 0)
        XCTAssertFalse(exists(c, files.picture))
        XCTAssertFalse(exists(c, files.data))
        XCTAssertTrue(c.isFinished)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }

    func testAClipAnsweredWhileABlockIsOpenFinishesTheSessionWhenTheBlockCloses() throws {
        // On a stopped session: a clip, handwriting beside it, and the clip ends first. The
        // session is not given its checksums while the block's files can still change.
        let c = try start()
        c.stop()
        XCTAssertTrue(c.isFinished)
        let request = try XCTUnwrap(c.prepareClip())
        try Data("clip".utf8).write(to: request.url)
        c.clipStarted(request)
        try beginBlock(c)
        c.clipEnded(request, by: .user, fileLengthMs: 3_000)
        XCTAssertFalse(c.isFinished)
        XCTAssertNil(inks(c)[0].sha256)
        clock.advance(1)
        try add(c, y: 30)
        c.closeInk()
        XCTAssertTrue(c.isFinished)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
        XCTAssertEqual(try onDisk(c), c.manifest)

        // Stop during a clip, then handwriting before the camera has answered.
        clock.advance(120)
        let d = try start(title: "Second visit")
        let second = try XCTUnwrap(d.prepareClip())
        try Data("clip".utf8).write(to: second.url)
        d.clipStarted(second)
        d.stop()
        try beginBlock(d)
        d.clipEnded(second, by: .stop, fileLengthMs: 2_000)
        XCTAssertFalse(d.isFinished)
        d.closeInk()
        XCTAssertTrue(d.isFinished)
        XCTAssertEqual(SessionCheck.folder(d.folder).findings, [])
    }

    func testAClipAnsweredWhileABlockIsOpenDoesNotFinishASessionThatIsRecordingAgain() throws {
        let c = try start()
        c.stop()
        let request = try XCTUnwrap(c.prepareClip())
        try Data("clip".utf8).write(to: request.url)
        c.clipStarted(request)
        try beginBlock(c)
        c.clipEnded(request, by: .user, fileLengthMs: 3_000)
        c.resume()
        c.closeInk()
        XCTAssertFalse(c.isFinished)
        c.stop()
        XCTAssertTrue(c.isFinished)
    }

    func testClosingTwiceDoesNothingTheSecondTime() throws {
        let c = try start()
        try beginBlock(c)
        c.closeInk()
        let after = c.manifest
        c.closeInk()
        XCTAssertEqual(c.manifest, after)
        XCTAssertNil(c.openInkFiles)
    }

    func testStopWhilePausedClosesTheBlock() throws {
        let c = try start()
        try beginBlock(c)
        c.pause()
        clock.advance(3)
        try add(c, y: 30)
        c.stop()
        XCTAssertNil(c.openInkFiles)
        XCTAssertTrue(c.isFinished)
        XCTAssertEqual(inks(c)[0].strokes.count, 2)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }

    func testClosedAppWithABlockOpenOnAFinishedSessionReadsAsNotFinished() throws {
        let c = try start()
        try beginBlock(c)
        let id = try XCTUnwrap(c.openInkId)
        c.stop()
        XCTAssertNotNil(c.reopenInk(id: id))
        clock.advance(30)
        try add(c, y: 30)
        // The app is closed here, with the block open.
        let later = try reopen(c.folder)
        XCTAssertFalse(later.isFinished)
        // The checker says it is not finished. It never says a file does not match its checksum.
        let findings = SessionCheck.folder(c.folder).findings
        XCTAssertEqual(findings.map(\.subject), ["session.json"], "\(findings)")
        XCTAssertTrue(findings[0].message.hasPrefix("the session was not finished"), "\(findings)")
        later.stop()
        XCTAssertTrue(later.isFinished)
        XCTAssertEqual(SessionCheck.folder(later.folder).findings, [])
    }

    func testRecordingAgainWhileABlockIsOpenLeavesTheSessionUnfinished() throws {
        let c = try start()
        c.stop()
        try beginBlock(c)
        c.resume()
        c.closeInk()
        XCTAssertFalse(c.isFinished)
        XCTAssertNil(inks(c)[0].sha256)
        c.stop()
        XCTAssertTrue(c.isFinished)
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
    }

    // MARK: - Opening a block again

    func testAReopenedBlockKeepsItsTimeItsPlaceAndItsFiles() throws {
        let c = try start()
        clock.advance(65)
        let files = try beginBlock(c)
        let id = try XCTUnwrap(c.openInkId)
        let began = clock.now().wall
        c.typing("a note after it")
        c.finishNote()
        c.closeInk()
        clock.advance(600)
        XCTAssertEqual(c.reopenInk(id: id), files)
        XCTAssertEqual(c.openInkId, id)
        try add(c, y: 30)
        c.closeInk()
        let block = try XCTUnwrap(inks(c).first)
        XCTAssertEqual(c.manifest.items.map(\.kind), ["marker", "ink", "text"])       // it did not move
        XCTAssertEqual(block.placement.at, began)
        XCTAssertEqual(block.placement.offsetMs, 65_000)
        XCTAssertEqual([block.file, block.data], [files.picture, files.data])
        XCTAssertEqual(block.strokes.map(\.offsetMs), [65_000, 665_000])
        XCTAssertEqual(block.strokes[1].at, clock.now().wall)
    }

    func testReopeningAnotherBlockClosesTheOpenOne() throws {
        let c = try start()
        try beginBlock(c)
        let first = try XCTUnwrap(c.openInkId)
        let second = try beginBlock(c)
        XCTAssertNotEqual(c.openInkId, first)
        // The second is emptied, then the first is opened: the second is closed, so it goes.
        try write(c, "nothing")
        c.inkWritten([], endedAt: nil)
        XCTAssertNotNil(c.reopenInk(id: first))
        XCTAssertEqual(c.openInkId, first)
        XCTAssertEqual(inks(c).count, 1)
        XCTAssertFalse(exists(c, second.picture))
    }

    func testReopeningSomethingThatIsNotInkDoesNothing() throws {
        let c = try start()
        c.typing("a note")
        c.finishNote()
        let note = c.manifest.items[1].placement.id
        try beginBlock(c)
        let open = c.openInkId
        XCTAssertNil(c.reopenInk(id: note))
        XCTAssertNil(c.reopenInk(id: "nope"))
        XCTAssertEqual(c.openInkId, open)
    }

    func testReopeningTheOpenBlockChangesNothing() throws {
        let c = try start()
        let files = try beginBlock(c)
        let id = try XCTUnwrap(c.openInkId)
        XCTAssertEqual(c.reopenInk(id: id), files)
        XCTAssertEqual(c.openInkId, id)
        XCTAssertTrue(exists(c, files.picture))
    }

    // MARK: - The folder's name

    func testTheFolderMayBeRenamedUnderAnOpenBlock() throws {
        let c = try start(title: nil)
        let files = try beginBlock(c)
        let before = c.folder.url.lastPathComponent
        c.setTitle("Harbour")
        c.pause()
        XCTAssertNotEqual(c.folder.url.lastPathComponent, before)
        XCTAssertTrue(c.folder.url.lastPathComponent.contains("Harbour"))
        clock.advance(5)
        try add(c, y: 30)                                   // written into the folder as it is now named
        c.closeInk()
        XCTAssertTrue(exists(c, files.picture))
        XCTAssertTrue(exists(c, files.data))
        c.stop()
        XCTAssertEqual(SessionCheck.folder(c.folder).findings, [])
        XCTAssertEqual(inks(c).first?.strokes.count, 2)
    }

    // MARK: - Location, and the notes file

    func testInkCarriesNoPlaceAndWritesNoLocationLine() throws {
        location.latest = LocationFix(lat: 27.7046, lon: 85.3076, alt: 1300, horizontalAccuracyM: 5, verticalAccuracyM: 3, at: clock.now().wall)
        let first = try start(locationOn: true)
        try beginBlock(first)
        first.pause()
        XCTAssertEqual(markers(first), ["Recording started", "Paused"])

        // Opened again with the app's setting off: a line is owed, but handwriting does not call for it.
        let c = try reopen(first.folder, locationOn: false)
        try beginBlock(c)
        c.closeInk()
        XCTAssertEqual(markers(c), ["Recording started", "Paused"])
        XCTAssertEqual(inks(c).count, 2)
        // A photo does.
        let request = c.preparePhoto()
        try Data("photo".utf8).write(to: request.url)
        c.photoSaved(request)
        XCTAssertEqual(markers(c), ["Recording started", "Paused", "Location off"])
    }

    func testNotesShowOneHandwritingLinePerBlock() throws {
        let c = try start()
        clock.advance(65)
        try beginBlock(c)
        clock.advance(5)
        try add(c, y: 30)
        c.closeInk()
        let notes = try String(contentsOf: c.folder.url.appendingPathComponent("notes.md"), encoding: .utf8)
        XCTAssertEqual(notes.components(separatedBy: "[handwriting:").count - 1, 1)
        XCTAssertTrue(notes.contains("**10:43** [handwriting: ink/ink-0001.png]"), notes)
    }

    // MARK: - After the app was closed

    func testOpeningBringsTheListOfStrokesBackInLineWithTheDrawing() throws {
        let first = try start()
        clock.advance(5)
        try beginBlock(first)
        let a = clock.now().wall
        clock.advance(2)
        try add(first, y: 30)
        first.saveIfNeeded()
        let c = clock.now().wall.adding(milliseconds: 4_000)
        // Closed while recording. The drawing on disk has the first stroke and one the list never
        // heard of; the second listed stroke had been erased.
        let later = try reopen(first.folder) { url in
            XCTAssertEqual(url.lastPathComponent, "ink-0001.drawing")
            return [InkFound(at: a.adding(milliseconds: 1), bounds: [10, 0, 100, 20], ended: a.adding(milliseconds: 700)),
                    InkFound(at: c, bounds: [10, 60, 80, 20], ended: c.adding(milliseconds: 450))]
        }
        let block = try XCTUnwrap(inks(later).first)
        XCTAssertEqual(block.strokes.map(\.at), [a, c])
        XCTAssertEqual(block.strokes.map(\.offsetMs), [5_000, nil])
        XCTAssertEqual(block.strokes.map(\.spanId), [later.manifest.spans[0].id, nil])
        XCTAssertEqual(block.strokes[1].bounds, [10, 60, 80, 20])
        XCTAssertEqual(block.endAt, c.adding(milliseconds: 450))       // when the latest stroke still there ended
        XCTAssertTrue(later.notices.contains(.inkRepaired(1)), "\(later.notices)")
        XCTAssertEqual(later.manifest.problems(finished: true), [])
        XCTAssertEqual(try onDisk(later), later.manifest)
    }

    func testAStrokeFoundOnlyInTheDrawingKeepsItsTimeAndHasNoPlaceOnTheAudio() throws {
        let first = try start()
        try beginBlock(first)
        let a = clock.now().wall
        first.pause()                                       // not cut off: paused, then the app was closed
        let extra = a.adding(milliseconds: 9_000)
        let later = try reopen(first.folder) { _ in
            [InkFound(at: a, bounds: [10, 0, 100, 20]), InkFound(at: extra, bounds: [1, 2, 3, 4])]
        }
        let block = try XCTUnwrap(inks(later).first)
        XCTAssertEqual(block.strokes.count, 2)
        XCTAssertEqual(block.strokes[1], InkStroke(at: extra, spanId: nil, offsetMs: nil, bounds: [1, 2, 3, 4]))
        XCTAssertEqual(later.notices, [.inkRepaired(1)])
        XCTAssertEqual(try onDisk(later), later.manifest)
    }

    func testADrawingThatAgreesWithTheListChangesNothing() throws {
        let first = try start()
        try beginBlock(first)
        let a = clock.now().wall
        first.pause()
        let before = try Data(contentsOf: first.folder.sessionJSON)
        let later = try reopen(first.folder) { _ in [InkFound(at: a, bounds: [10, 0, 100, 20])] }
        XCTAssertEqual(later.notices, [])
        XCTAssertEqual(try Data(contentsOf: later.folder.sessionJSON), before)
    }

    func testAnUnreadableDrawingLeavesTheBlockAsListed() throws {
        let first = try start()
        try beginBlock(first)
        first.pause()
        let later = try reopen(first.folder) { _ in nil }
        XCTAssertEqual(inks(later).first?.strokes.count, 1)
        XCTAssertEqual(later.notices, [])
    }

    func testABlockWhoseDrawingIsEmptyIsTakenOffAtOpening() throws {
        let first = try start()
        let files = try beginBlock(first)
        first.pause()
        let later = try reopen(first.folder) { _ in [] }
        XCTAssertEqual(inks(later).count, 0)
        XCTAssertFalse(exists(later, files.picture))
        XCTAssertFalse(exists(later, files.data))
        XCTAssertEqual(later.notices, [.inkRepaired(1)])
        XCTAssertEqual(inks(try onDisk(later)).count, 0)
    }

    func testAFinishedSessionsInkIsNotReadAtOpening() throws {
        let first = try start()
        try beginBlock(first)
        first.stop()
        let before = try Data(contentsOf: first.folder.sessionJSON)
        var asked = false
        let later = try reopen(first.folder) { _ in asked = true; return [] }
        XCTAssertFalse(asked)
        XCTAssertEqual(inks(later).count, 1)
        XCTAssertEqual(try Data(contentsOf: later.folder.sessionJSON), before)
    }

    private func reopenWithInkRepair(_ folder: SessionFolder, rebuilding: (InkFiles, Instant, UTCOffset) -> Bool,
                                    reading: (URL) -> [InkFound]?) throws -> SessionController {
        try SessionController.open(folder, locationOn: true, clock: clock, audio: FakeAudio(), location: location,
                                   ids: SeededIdSource(seed: 63), audioLength: { _ in 10_000 },
                                   rebuildInkPicture: rebuilding, inkStrokes: reading)
    }

    func testAFirstInkBlockWrittenBeforeTheCrashReturnsToThePage() throws {
        let first = try start()
        clock.advance(3)
        let began = clock.now().wall
        let files = first.prepareInk()
        try write(first)
        XCTAssertTrue(inks(try onDisk(first)).isEmpty)

        let writtenOffset = clock.offset
        clock.offset = UTCOffset(string: "-08:00")!
        let later = try reopenWithInkRepair(first.folder, rebuilding: { recovered, at, offset in
            XCTAssertEqual(recovered, files)
            XCTAssertEqual(at, began)
            XCTAssertEqual(offset, writtenOffset)
            return (try? Data("redrawn picture".utf8).write(to: first.folder.url(forRelativePath: files.picture))) != nil
        }) { url in
            XCTAssertEqual(url, first.folder.url(forRelativePath: files.data))
            return [InkFound(at: began.adding(milliseconds: 300), bounds: [15, 30, 100, 20], ended: began.adding(milliseconds: 400)),
                    InkFound(at: began, bounds: [10, 0, 100, 20], ended: began.adding(milliseconds: 250))]
        }
        let block = try XCTUnwrap(inks(later).first)
        XCTAssertEqual(block.placement.at, began)
        XCTAssertEqual(block.placement.utcOffset, writtenOffset)
        XCTAssertNil(block.placement.spanId)
        XCTAssertNil(block.placement.offsetMs)
        XCTAssertEqual(block.endAt, began.adding(milliseconds: 400))
        XCTAssertEqual(block.strokes.map(\.at), [began.adding(milliseconds: 300), began])
        XCTAssertTrue(block.strokes.allSatisfy { $0.spanId == nil && $0.offsetMs == nil })
        XCTAssertEqual([block.file, block.data], [files.picture, files.data])
        XCTAssertEqual(later.manifest.items.map(\.kind), ["marker", "ink", "marker"])
        XCTAssertEqual(later.notices, [.recovered(dropped: []), .inkRepaired(1)])
        XCTAssertTrue(later.isFinished)
        XCTAssertEqual(SessionCheck.folder(later.folder).findings, [])
        XCTAssertEqual(try Data(contentsOf: later.folder.url(forRelativePath: files.picture)), Data("redrawn picture".utf8))
    }

    func testOpeningAStoppedSessionRecoversADrawingWithNoPictureAndFinishesAgain() throws {
        let first = try start()
        let earlier = try beginBlock(first)
        clock.advance(3)
        first.stop()
        let before = try onDisk(first)
        XCTAssertTrue(SessionCheck.isFinished(before))
        clock.advance(2)
        let began = clock.now().wall
        let files = first.prepareInk()
        try Data("drawing".utf8).write(to: first.folder.url(forRelativePath: files.data))
        XCTAssertEqual(try onDisk(first), before)
        XCTAssertFalse(exists(first, files.picture))

        let later = try reopenWithInkRepair(first.folder, rebuilding: { recovered, at, _ in
            XCTAssertEqual(recovered, files)
            XCTAssertEqual(at, began)
            return (try? Data("picture".utf8).write(to: first.folder.url(forRelativePath: files.picture))) != nil
        }) { url in
            XCTAssertEqual(url, first.folder.url(forRelativePath: files.data))
            return [InkFound(at: began, bounds: [10, 0, 100, 20])]
        }
        XCTAssertTrue(later.isFinished)
        XCTAssertEqual(later.recorderState, .stopped)
        XCTAssertEqual(later.notices, [.inkRepaired(1)])
        XCTAssertEqual(inks(later).map(\.file), [earlier.picture, files.picture])
        XCTAssertEqual(inks(later).first?.sha256, inks(before).first?.sha256)
        XCTAssertEqual(later.manifest.spans, before.spans)
        XCTAssertEqual(SessionCheck.folder(later.folder).findings, [])

        let saved = try Data(contentsOf: later.folder.sessionJSON)
        let again = try reopenWithInkRepair(later.folder, rebuilding: { _, _, _ in
            XCTFail("the recovered picture should already be listed")
            return false
        }) { _ in
            XCTFail("a finished block should not be read again")
            return nil
        }
        XCTAssertTrue(again.isFinished)
        XCTAssertEqual(again.notices, [])
        XCTAssertEqual(try Data(contentsOf: again.folder.sessionJSON), saved)
    }

    func testOnlyReadableCanonicalInkPairsAreRecoveredAndFilesAreKeptWhenARebuildFails() throws {
        let first = try start()
        first.stop()
        let saved = try Data(contentsOf: first.folder.sessionJSON)
        let paths = ["ink/ink-0001.drawing", "ink/ink-0002.drawing", "ink/ink-0003.drawing",
                     "ink/ink-0004.drawing", "ink/ink-00004.drawing", "ink/ink-0000.drawing", "ink/ink-0005.png",
                     "ink/ink-0006.drawing"]
        for path in paths {
            try Data(path.utf8).write(to: first.folder.url(forRelativePath: path))
        }
        let link = first.folder.url(forRelativePath: "ink/ink-0007.drawing")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: first.folder.url(forRelativePath: paths[0]))
        let linkedPicture = first.folder.url(forRelativePath: "ink/ink-0006.png")
        try FileManager.default.createSymbolicLink(at: linkedPicture, withDestinationURL: first.folder.url(forRelativePath: "ink/missing.png"))

        var read: [String] = []
        var rebuilt: [String] = []
        let later = try reopenWithInkRepair(first.folder, rebuilding: { files, _, _ in
            rebuilt.append(files.data)
            return false
        }) { url in
            read.append(url.lastPathComponent)
            switch url.lastPathComponent {
            case "ink-0001.drawing": return nil
            case "ink-0002.drawing": return []
            case "ink-0003.drawing": return [InkFound(at: clock.now().wall, bounds: [0, 0, .infinity, 1])]
            default: return [InkFound(at: clock.now().wall, bounds: [0, 0, 1, 1])]
            }
        }
        XCTAssertEqual(read, ["ink-0001.drawing", "ink-0002.drawing", "ink-0003.drawing", "ink-0004.drawing"])
        XCTAssertEqual(rebuilt, ["ink/ink-0004.drawing"])
        XCTAssertTrue(inks(later).isEmpty)
        XCTAssertEqual(later.notices, [])
        XCTAssertEqual(try Data(contentsOf: later.folder.sessionJSON), saved)
        for path in paths {
            XCTAssertEqual(try Data(contentsOf: first.folder.url(forRelativePath: path)), Data(path.utf8))
        }
    }

    func testRestoringInkInAFinishedSessionKeepsItsEarlierChecksums() throws {
        let first = try start()
        let earlier = try beginBlock(first)
        first.stop()
        let checksum = inks(first).first?.sha256
        // A different problem in the folder must still be visible to the checker after recovery.
        try Data("changed".utf8).write(to: first.folder.url(forRelativePath: earlier.picture))
        clock.advance(2)
        let began = clock.now().wall
        let files = first.prepareInk()
        try write(first)

        let later = try reopenWithInkRepair(first.folder, rebuilding: { _, _, _ in true }) { _ in
            [InkFound(at: began, bounds: [10, 0, 100, 20])]
        }
        XCTAssertEqual(inks(later).map(\.file), [earlier.picture, files.picture])
        XCTAssertEqual(inks(later).first?.sha256, checksum)
        XCTAssertEqual(SessionCheck.folder(later.folder).findings.map(\.subject), [earlier.picture])
    }

    func testABlockWhoseFileNeverReachedTheDiskIsDroppedAndNamed() throws {
        let first = try start()
        let files = try beginBlock(first)
        try FileManager.default.removeItem(at: first.folder.url(forRelativePath: files.picture))
        let later = try reopen(first.folder)               // it was recording: cut off
        XCTAssertEqual(inks(later).count, 0)
        XCTAssertTrue(later.notices.contains(.recovered(dropped: [files.picture])), "\(later.notices)")
    }

    // MARK: - Pairing strokes

    func testMarksPairStrokesByTime() {
        let t = clock.start
        let listed = [InkStroke(at: t, spanId: "s", offsetMs: 0, bounds: [0, 0, 1, 1]),
                      InkStroke(at: t.adding(milliseconds: 5_000), spanId: "s", offsetMs: 5_000, bounds: [0, 0, 1, 1]),
                      InkStroke(at: t.adding(milliseconds: 9_000), spanId: nil, offsetMs: nil, bounds: [0, 0, 1, 1])]
        let drawing = [InkFound(at: t.adding(milliseconds: 9_001), bounds: [0, 0, 1, 1]),      // the third, a millisecond out
                       InkFound(at: t.adding(milliseconds: 2), bounds: [0, 0, 1, 1]),          // the first
                       InkFound(at: t.adding(milliseconds: 5_003), bounds: [7, 7, 7, 7])]      // too far from the second
        XCTAssertEqual(InkMatch.marks(drawing: drawing, listed: listed),
                       [.kept(2), .kept(0), .found(at: t.adding(milliseconds: 5_003), bounds: [7, 7, 7, 7])])
        XCTAssertEqual(InkMatch.marks(drawing: [], listed: listed), [])
    }

    func testTwoStrokesAtTheSameInstantAreEachPairedOnce() {
        let t = clock.start
        let listed = [InkStroke(at: t, spanId: nil, offsetMs: nil, bounds: [0, 0, 1, 1]),
                      InkStroke(at: t, spanId: nil, offsetMs: nil, bounds: [5, 5, 1, 1])]
        let drawing = [InkFound(at: t, bounds: [0, 0, 1, 1]), InkFound(at: t, bounds: [5, 5, 1, 1]), InkFound(at: t, bounds: [9, 9, 1, 1])]
        XCTAssertEqual(InkMatch.marks(drawing: drawing, listed: listed), [.kept(0), .kept(1), .found(at: t, bounds: [9, 9, 1, 1])])
    }

    func testANewStrokeTakesItsTimeFromTheDrawingAndItsPlaceFromTheClock() {
        clock.advance(12)
        let began = clock.now()
        let own = began.wall.adding(milliseconds: -40)       // the drawing's own start time for the stroke
        let marks = InkMatch.marks(drawing: [InkFound(at: own, bounds: [1, 2, 3, 4])], listed: []) { stroke in
            stroke.at == own ? began : nil
        }
        XCTAssertEqual(marks, [.new(began: Moment(host: began.host, wall: own, utcOffset: began.utcOffset, timeZone: began.timeZone),
                                    bounds: [1, 2, 3, 4])])
    }

    func testAMomentForAnEarlierInstantIsWorkedOutFromTheTwoClocksReadTogether() {
        // The drawing gives each stroke its own start time. Read against both clocks now, that
        // says when on the steady clock the stroke began, and so where it falls on the audio.
        clock.advance(20)
        let now = clock.now()
        let stroke = now.wall.adding(milliseconds: -1_250)
        let began = Moment.earlier(at: stroke, readingNow: now)
        XCTAssertEqual(began.wall, stroke)
        XCTAssertEqual(began.host, now.host - 1.25, accuracy: 0.0005)
        XCTAssertEqual(began.utcOffset, now.utcOffset)
        XCTAssertEqual(began.timeZone, now.timeZone)
        // A time that is not earlier (the clocks disagree by a hair) is taken to be now.
        XCTAssertEqual(Moment.earlier(at: now.wall.adding(milliseconds: 3), readingNow: now).host, now.host, accuracy: 0.0005)
    }

    func testAStrokePlacedFromTheTwoClocksFallsWhereItBeganOnTheAudio() throws {
        let c = try start()
        clock.advance(10)
        c.prepareInk()
        try write(c)
        // Reported 1.5 s after it began.
        let began = Moment.earlier(at: clock.now().wall.adding(milliseconds: -1_500), readingNow: clock.now())
        c.inkWritten([.new(began: began, bounds: [0, 0, 10, 10])], endedAt: clock.now().wall)
        XCTAssertEqual(inks(c)[0].placement.offsetMs, 8_500)
        XCTAssertEqual(inks(c)[0].strokes[0].offsetMs, 8_500)
    }
}
