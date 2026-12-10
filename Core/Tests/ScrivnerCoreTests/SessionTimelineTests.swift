import XCTest
@testable import ScrivnerCore

final class SessionTimelineTests: XCTestCase {
    let zero = UTCOffset(seconds: 0)
    let t0 = Instant(iso: "2026-11-23T10:42:10.120Z")!
    func moment(_ seconds: Double, wallShiftMs: Int64 = 0, offset: UTCOffset? = nil, zone: String = "Europe/Lisbon") -> Moment {
        Moment(host: 1000 + seconds, wall: t0.adding(milliseconds: Int64(seconds * 1000) + wallShiftMs),
               utcOffset: offset ?? zero, timeZone: zone)
    }
    func newTimeline() -> SessionTimeline {
        SessionTimeline(title: "Market visit", participants: ["P-014"], researcher: nil,
                        device: DeviceInfo(model: "iPhone18,1", os: "iOS 27.1", app: "0.1.0"),
                        startLocation: nil, at: moment(0), ids: SeededIdSource(seed: 1))
    }

    func testItemsArePlacedOnTheOpenSpan() throws {
        var t = newTimeline()
        let span = try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.addText("P-014 has run the stall since 2009.", at: moment(65))
        try t.addPhoto(file: "photos/photo-0001.heic", gps: nil, at: moment(185))
        XCTAssertEqual(t.manifest.items.map(\.kind), ["marker", "text", "photo"])
        XCTAssertEqual(t.manifest.items.map(\.placement.offsetMs), [0, 65_000, 185_000])
        XCTAssertEqual(Set(t.manifest.items.map(\.placement.spanId)), [span])
        XCTAssertEqual(t.manifest.items[1].placement.at.iso, "2026-11-23T10:43:15.120Z")
        XCTAssertTrue(t.isRecording)
    }
    func testPauseResumeStopMakeSpansAndMarkers() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.endRecording(by: .pause, at: moment(551))
        try t.addText("off the record", at: moment(600))
        try t.startRecording(file: "audio/audio-002.m4a", at: moment(700))
        try t.endRecording(by: .interruption, detail: "phone call", at: moment(750))
        try t.startRecording(file: "audio/audio-003.m4a", at: moment(800))
        try t.endRecording(by: .stop, audioDurationMs: 99_950, at: moment(900))
        XCTAssertEqual(t.manifest.spans.map(\.durationMs), [551_000, 50_000, 99_950])
        XCTAssertEqual(t.manifest.spans.map(\.endedBy), [.pause, .interruption, .stop])
        let markers: [String] = t.manifest.items.compactMap { if case .marker(_, let type, _) = $0 { return type.rawValue }; return nil }
        XCTAssertEqual(markers, ["recording-started", "paused", "resumed", "interrupted", "resumed", "stopped"])
        guard case .text(let p, _, _) = t.manifest.items[2] else { return XCTFail() }
        XCTAssertNil(p.spanId); XCTAssertNil(p.offsetMs)
        guard case .marker(_, _, let detail) = t.manifest.items[4] else { return XCTFail() }
        XCTAssertEqual(detail, "phone call")
        XCTAssertFalse(t.isRecording)
    }
    func testClipLengthAndSound() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        let loud = try t.startClip(file: "video/clip-0001.mov", gps: nil, at: moment(430))
        try t.endClip(id: loud, by: .user, at: moment(478))
        try t.endRecording(by: .pause, at: moment(500))
        let quiet = try t.startClip(file: "video/clip-0002.mov", gps: nil, at: moment(510))
        try t.endClip(id: quiet, by: .background, at: moment(520))
        guard case .video(let p1, let d1, let e1, let s1, _, _, _) = t.manifest.items[1],
              case .video(let p2, let d2, let e2, let s2, _, _, _) = t.manifest.items[3] else { return XCTFail() }
        XCTAssertEqual([p1.offsetMs, d1], [430_000, 48_000]); XCTAssertEqual(e1, .user); XCTAssertTrue(s1)
        XCTAssertNil(p2.spanId); XCTAssertEqual(d2, 10_000); XCTAssertEqual(e2, .background); XCTAssertFalse(s2)
        XCTAssertThrowsError(try t.endClip(id: loud, by: .user, at: moment(530))) { XCTAssertEqual($0 as? TimelineError, .clipAlreadyEnded(loud)) }
        XCTAssertThrowsError(try t.endClip(id: "nope", by: .user, at: moment(530))) { XCTAssertEqual($0 as? TimelineError, .noSuchItem("nope")) }
    }
    func testWallClockJumpDoesNotMoveOffsets() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.addText("before", at: moment(60))
        try t.addText("after the clock went back an hour", at: moment(120, wallShiftMs: -3_600_000))
        try t.endRecording(by: .stop, at: moment(180, wallShiftMs: -3_600_000))
        XCTAssertEqual(t.manifest.items.map(\.placement.offsetMs), [0, 60_000, 120_000, 180_000])
        XCTAssertEqual(t.manifest.spans[0].durationMs, 180_000)
        XCTAssertEqual(t.manifest.items[2].placement.at.iso, "2026-11-23T09:44:10.120Z")
    }
    func testTimeZoneChangeIsKeptPerItem() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.addText("landed", at: moment(60, offset: UTCOffset(seconds: 3600), zone: "Europe/Madrid"))
        XCTAssertEqual(t.manifest.items.map(\.placement.utcOffset.string), ["+00:00", "+01:00"])
        XCTAssertEqual(t.manifest.spans[0].timeZone, "Europe/Lisbon")
        XCTAssertEqual(t.manifest.items[1].placement.offsetMs, 60_000)
    }
    func testEditKeepsTheOriginalTime() throws {
        var t = newTimeline()
        let id = try t.addText("first", at: moment(10))
        try t.editText(id: id, text: "first, corrected", at: moment(90))
        guard case .text(let p, let text, let modified) = t.manifest.items[0] else { return XCTFail() }
        XCTAssertEqual(text, "first, corrected")
        XCTAssertEqual(p.at, t0.adding(milliseconds: 10_000)); XCTAssertEqual(modified, t0.adding(milliseconds: 90_000))
    }
    func testLocationMarkersAndRecordingErrors() throws {
        var t = newTimeline()
        try t.setLocation(enabled: false, at: moment(5))
        try t.setLocation(enabled: true, at: moment(6))
        let markers: [String] = t.manifest.items.compactMap { if case .marker(_, let type, _) = $0 { return type.rawValue }; return nil }
        XCTAssertEqual(markers, ["location-off", "location-on"])
        XCTAssertThrowsError(try t.endRecording(by: .stop, at: moment(7))) { XCTAssertEqual($0 as? TimelineError, .notRecording) }
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(8))
        XCTAssertThrowsError(try t.startRecording(file: "audio/audio-002.m4a", at: moment(9))) { XCTAssertEqual($0 as? TimelineError, .alreadyRecording) }
    }
    func testCrashRecoveryClosesTheOpenSpanAndClip() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.startClip(file: "video/clip-0001.mov", gps: nil, at: moment(30))
        var back = SessionTimeline(resuming: t.manifest, ids: SeededIdSource(seed: 2))
        XCTAssertTrue(back.needsRecovery)
        XCTAssertThrowsError(try back.addText("x", at: moment(500))) { XCTAssertEqual($0 as? TimelineError, .needsRecovery) }
        try back.recoverAfterCrash(spanDurationMs: 42_000, at: moment(500))
        XCTAssertFalse(back.needsRecovery); XCTAssertFalse(back.isRecording)
        XCTAssertEqual(back.manifest.spans[0].durationMs, 42_000); XCTAssertEqual(back.manifest.spans[0].endedBy, .crashRecovered)
        guard case .video(_, let d, let e, _, _, _, _) = back.manifest.items[1],
              case .marker(let p, let type, let detail) = back.manifest.items[2] else { return XCTFail() }
        XCTAssertNil(d); XCTAssertEqual(e, .interruption)
        XCTAssertEqual(type, .interrupted); XCTAssertEqual(detail, "crash-recovered"); XCTAssertNil(p.spanId)
        try back.startRecording(file: "audio/audio-002.m4a", at: moment(510))
        XCTAssertEqual(back.manifest.spans.count, 2)
    }
    func testLoadedOpenSessionNeedsRecovery() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.startClip(file: "video/clip-0001.mov", gps: nil, at: moment(5))
        // Through session.json, as after a crash.
        let loaded = try ManifestCoding.decode(ManifestCoding.encode(t.manifest))
        XCTAssertEqual(loaded, t.manifest)
        XCTAssertNil(loaded.spans[0].endedBy)
        XCTAssertTrue(SessionTimeline(resuming: loaded, ids: SeededIdSource(seed: 2)).needsRecovery)
        // A cleanly stopped session does not need it.
        var stopped = newTimeline()
        try stopped.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try stopped.endRecording(by: .stop, at: moment(10))
        let reloaded = try ManifestCoding.decode(ManifestCoding.encode(stopped.manifest))
        XCTAssertFalse(SessionTimeline(resuming: reloaded, ids: SeededIdSource(seed: 2)).needsRecovery)
    }
    /// A recording with a note typed 44 s in, read back from session.json as after a crash.
    func crashedWithANoteAt44Seconds() throws -> SessionTimeline {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.addText("the last thing typed", at: moment(44))
        return SessionTimeline(resuming: try ManifestCoding.decode(ManifestCoding.encode(t.manifest)), ids: SeededIdSource(seed: 2))
    }
    func testCrashRecoveryKeepsItemsInsideTheRecoveredAudio() throws {
        var back = try crashedWithANoteAt44Seconds()
        try back.recoverAfterCrash(spanDurationMs: 42_000, at: moment(500))
        XCTAssertEqual(back.manifest.spans[0].durationMs, 42_000)
        XCTAssertEqual(back.manifest.items[1].placement.offsetMs, 42_000)                    // placed at the end of what was kept
        XCTAssertEqual(back.manifest.items[1].placement.at.iso, "2026-11-23T10:42:54.120Z")  // its own time is untouched
        XCTAssertEqual(back.manifest.problems(finished: false), [])
    }
    func testCrashRecoveryWithUnreadableAudioKeepsPositions() throws {
        var back = try crashedWithANoteAt44Seconds()
        try back.recoverAfterCrash(spanDurationMs: nil, at: moment(500))
        XCTAssertEqual(back.manifest.spans[0].durationMs, 44_000)     // at least as long as the last thing placed on it
        XCTAssertEqual(back.manifest.items[1].placement.offsetMs, 44_000)
        XCTAssertEqual(back.manifest.problems(finished: false), [])
    }
    func testAudioShorterThanTheClockKeepsItemsInside() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.addPhoto(file: "photos/photo-0001.heic", gps: nil, at: moment(99.98))
        try t.endRecording(by: .interruption, audioDurationMs: 99_950, at: moment(100))
        XCTAssertEqual(t.manifest.items[1].placement.offsetMs, 99_950)
        XCTAssertEqual(t.manifest.problems(finished: false), [])
    }
    func testRecoveryIsRefusedWhenNothingWasCutOff() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        XCTAssertThrowsError(try t.recoverAfterCrash(spanDurationMs: 0, at: moment(5))) { XCTAssertEqual($0 as? TimelineError, .nothingToRecover) }
        XCTAssertTrue(t.isRecording); XCTAssertNil(t.manifest.spans[0].endedBy)
        XCTAssertEqual(t.manifest.items.count, 1)
    }
    func testStartLocationAndResearcherCanArriveLate() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        t.setStartLocation(GeoPoint(lat: 27.7046, lon: 85.3076, alt: 1300, accuracyM: 12))
        t.setResearcher("R")
        XCTAssertEqual(t.manifest.startLocation, GeoPoint(lat: 27.7046, lon: 85.3076, alt: 1300, accuracyM: 12))
        XCTAssertEqual(t.manifest.researcher, "R")
        XCTAssertTrue(t.isRecording)     // still the same live recording
        t.setStartLocation(nil); t.setResearcher(nil)
        XCTAssertNil(t.manifest.startLocation); XCTAssertNil(t.manifest.researcher)
    }
    func testSetTextDoesNotCountAsALaterEdit() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        let note = try t.addText("P", at: moment(65))
        try t.setText(id: note, text: "P-014 has run the stall since 2009.")
        guard case .text(let p, let text, let modified) = t.manifest.items[1] else { return XCTFail() }
        XCTAssertEqual(text, "P-014 has run the stall since 2009."); XCTAssertNil(modified)
        XCTAssertEqual(p.offsetMs, 65_000)
        try t.editText(id: note, text: "P-014 has run the stall since 2008.", at: moment(300))
        guard case .text(let later, _, let changed) = t.manifest.items[1] else { return XCTFail() }
        XCTAssertEqual(changed, t0.adding(milliseconds: 300_000)); XCTAssertEqual(later.offsetMs, 65_000)
        XCTAssertThrowsError(try t.setText(id: "nope", text: "x")) { XCTAssertEqual($0 as? TimelineError, .noSuchItem("nope")) }
    }
    func testRemoveItem() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        let note = try t.addText("a", at: moment(1))
        let photo = try t.addPhoto(file: "photos/photo-0001.heic", gps: nil, at: moment(2))
        try t.removeItem(id: note)
        try t.removeItem(id: photo)
        XCTAssertEqual(t.manifest.items.map(\.kind), ["marker"])
        let marker = t.manifest.items[0].placement.id
        XCTAssertThrowsError(try t.removeItem(id: marker)) { XCTAssertEqual($0 as? TimelineError, .cannotRemoveMarker) }
        XCTAssertThrowsError(try t.removeItem(id: "nope")) { XCTAssertEqual($0 as? TimelineError, .noSuchItem("nope")) }
        var cut = SessionTimeline(resuming: t.manifest, ids: SeededIdSource(seed: 2))
        XCTAssertThrowsError(try cut.removeItem(id: marker)) { XCTAssertEqual($0 as? TimelineError, .needsRecovery) }
    }
    func testOpenSpanId() throws {
        var t = newTimeline()
        XCTAssertNil(t.openSpanId)
        let span = try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        XCTAssertEqual(t.openSpanId, span)
        try t.endRecording(by: .pause, at: moment(5))
        XCTAssertNil(t.openSpanId)
    }
    func testIdsAreValidAndUnique() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.addText("a", at: moment(1)); try t.addText("b", at: moment(1))
        let ids = [t.manifest.id] + t.manifest.spans.map(\.id) + t.manifest.items.map(\.placement.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertTrue(ids.allSatisfy(UUIDv7.isValid))
    }

    // MARK: - Clips: what a camera knows

    func clip(_ t: SessionTimeline, _ id: String) -> (durationMs: Int?, endedBy: ClipEnd?, sound: Bool)? {
        for item in t.manifest.items {
            if case .video(let p, let durationMs, let endedBy, let sound, _, _, _) = item, p.id == id { return (durationMs, endedBy, sound) }
        }
        return nil
    }
    func testAClipTakesTheSoundItIsGiven() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        let quiet = try t.startClip(file: "video/clip-0001.mov", gps: nil, sound: false, at: moment(5))   // asked for while paused, begun after resume
        XCTAssertEqual(clip(t, quiet)?.sound, false)
        try t.endClip(id: quiet, by: .user, at: moment(6))
        try t.endRecording(by: .pause, at: moment(7))
        let loud = try t.startClip(file: "video/clip-0002.mov", gps: nil, sound: true, at: moment(8))
        XCTAssertEqual(clip(t, loud)?.sound, true)
        try t.endClip(id: loud, by: .user, at: moment(9))
        let asBefore = try t.startClip(file: "video/clip-0003.mov", gps: nil, at: moment(10))              // not said: whether audio is recording now
        XCTAssertEqual(clip(t, asBefore)?.sound, false)
    }
    func testTheFilesOwnLengthWinsOverTheClock() throws {
        var t = newTimeline()
        let id = try t.startClip(file: "video/clip-0001.mov", gps: nil, at: moment(0))
        try t.endClip(id: id, by: .user, length: .file(9_400), at: moment(10))
        XCTAssertEqual(clip(t, id)?.durationMs, 9_400)
        let second = try t.startClip(file: "video/clip-0002.mov", gps: nil, at: moment(20))
        try t.endClip(id: second, by: .user, at: moment(30))
        XCTAssertEqual(clip(t, second)?.durationMs, 10_000)                                              // by the clock when the file's is not given
    }
    func testAClipCanBeClosedWithNoLength() throws {
        var t = newTimeline()
        let id = try t.startClip(file: "video/clip-0001.mov", gps: nil, at: moment(0))
        try t.endClip(id: id, by: .interruption, length: .unknown, at: moment(10))
        XCTAssertNil(clip(t, id)?.durationMs); XCTAssertEqual(clip(t, id)?.endedBy, .interruption)
        XCTAssertEqual(t.manifest.problems(finished: false), [])
    }
    func testAClosedClipsReasonAndLengthCanBeCorrected() throws {
        var t = newTimeline()
        let id = try t.startClip(file: "video/clip-0001.mov", gps: nil, at: moment(0))
        try t.endClip(id: id, by: .stop, at: moment(10))
        try t.setClip(id: id, length: .file(8_000))
        XCTAssertEqual(clip(t, id)?.durationMs, 8_000); XCTAssertEqual(clip(t, id)?.endedBy, .stop)
        try t.setClip(id: id, length: .unknown)
        XCTAssertNil(clip(t, id)?.durationMs); XCTAssertEqual(clip(t, id)?.endedBy, .stop)
        try t.setClip(id: id, endedBy: .interruption)
        XCTAssertEqual(clip(t, id)?.endedBy, .interruption)
        try t.setClip(id: id, length: .byTheClock)                                                       // nothing to measure any more: no change
        XCTAssertNil(clip(t, id)?.durationMs)
        XCTAssertThrowsError(try t.setClip(id: "nope", length: .file(1))) { XCTAssertEqual($0 as? TimelineError, .noSuchItem("nope")) }
        let open = try t.startClip(file: "video/clip-0002.mov", gps: nil, at: moment(20))
        XCTAssertThrowsError(try t.setClip(id: open, length: .file(1))) { XCTAssertEqual($0 as? TimelineError, .noSuchItem(open)) }   // only a closed clip
    }
    func testOnlyOneClipAtATime() throws {
        var t = newTimeline()
        let first = try t.startClip(file: "video/clip-0001.mov", gps: nil, at: moment(0))
        XCTAssertThrowsError(try t.startClip(file: "video/clip-0002.mov", gps: nil, at: moment(1))) { XCTAssertEqual($0 as? TimelineError, .clipAlreadyOpen) }
        XCTAssertEqual(t.manifest.items.count, 1)
        try t.endClip(id: first, by: .user, at: moment(2))
        XCTAssertNoThrow(try t.startClip(file: "video/clip-0002.mov", gps: nil, at: moment(3)))
    }
    func testOpenClipElapsed() throws {
        var t = newTimeline()
        XCTAssertNil(t.openClipElapsedMs(at: moment(1))); XCTAssertNil(t.openClipId)
        let id = try t.startClip(file: "video/clip-0001.mov", gps: nil, at: moment(3))
        XCTAssertEqual(t.openClipId, id)
        XCTAssertEqual(t.openClipElapsedMs(at: moment(10)), 7_000)
        try t.endClip(id: id, by: .user, at: moment(12))
        XCTAssertNil(t.openClipElapsedMs(at: moment(13))); XCTAssertNil(t.openClipId)
        // A clip left open by an earlier run has an id but no clock to measure it by.
        _ = try t.startClip(file: "video/clip-0002.mov", gps: nil, at: moment(20))
        let back = SessionTimeline(resuming: t.manifest, ids: SeededIdSource(seed: 2))
        XCTAssertNotNil(back.openClipId); XCTAssertNil(back.openClipElapsedMs(at: moment(30)))
    }
    func testRecoveryGivesAClipTheLengthReadFromItsFile() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        let id = try t.startClip(file: "video/clip-0001.mov", gps: nil, at: moment(30))
        var back = SessionTimeline(resuming: t.manifest, ids: SeededIdSource(seed: 2))
        try back.recoverAfterCrash(spanDurationMs: 42_000, clipDurationsMs: ["video/clip-0001.mov": 3_200, "video/clip-0009.mov": 1], at: moment(500))
        XCTAssertEqual(clip(back, id)?.durationMs, 3_200); XCTAssertEqual(clip(back, id)?.endedBy, .interruption)
        var unread = SessionTimeline(resuming: t.manifest, ids: SeededIdSource(seed: 2))
        try unread.recoverAfterCrash(spanDurationMs: 42_000, at: moment(500))
        XCTAssertNil(clip(unread, id)?.durationMs); XCTAssertEqual(clip(unread, id)?.endedBy, .interruption)
    }
    func testTheClipCrashLineSaysWhenTheClipEnded() throws {
        // Paused, then a clip of 40 s whose length could be read: the session was alive at least until its end.
        var t = newTimeline()
        try t.startClip(file: "video/clip-0001.mov", gps: nil, at: moment(100))
        var back = SessionTimeline(resuming: t.manifest, ids: SeededIdSource(seed: 2))
        try back.recoverAfterCrash(spanDurationMs: nil, clipDurationsMs: ["video/clip-0001.mov": 40_000], at: moment(900))
        guard case .marker(let placement, let type, let detail)? = back.manifest.items.last else { return XCTFail() }
        XCTAssertEqual(placement.at, moment(140).wall)
        XCTAssertEqual(type, .clipEnded)
        XCTAssertEqual(detail, "crash-recovered")
    }

    // MARK: - Handwriting

    private func strokes(of item: Item) -> [InkStroke] {
        if case .ink(_, _, _, _, _, _, let strokes) = item { return strokes }
        return []
    }

    func testAnInkBlockIsListedAtItsFirstStroke() throws {
        var t = newTimeline()
        let span = try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        let first = t.stroke(at: moment(65), bounds: [12, 40.5, 180, 22])
        let id = try t.addInk(file: "ink/ink-0001.png", data: "ink/ink-0001.drawing", strokes: [first],
                              endAt: moment(66).wall, at: moment(65))
        guard case .ink(let p, let endAt, let file, let sha, let data, let dataSha, let listed) = t.manifest.items[1] else { return XCTFail() }
        XCTAssertEqual(p.id, id)
        XCTAssertEqual(p.at, moment(65).wall)
        XCTAssertEqual(p.spanId, span)
        XCTAssertEqual(p.offsetMs, 65_000)
        XCTAssertEqual(endAt, moment(66).wall)
        XCTAssertEqual([file, data], ["ink/ink-0001.png", "ink/ink-0001.drawing"])
        XCTAssertNil(sha); XCTAssertNil(dataSha)
        XCTAssertEqual(listed, [InkStroke(at: moment(65).wall, spanId: span, offsetMs: 65_000, bounds: [12, 40.5, 180, 22])])
        XCTAssertEqual(t.manifest.problems(finished: false), [])
    }

    func testAnInkBlockMustHaveAStroke() throws {
        var t = newTimeline()
        XCTAssertThrowsError(try t.addInk(file: "ink/ink-0001.png", data: "ink/ink-0001.drawing", strokes: [],
                                          endAt: nil, at: moment(5))) {
            XCTAssertEqual($0 as? TimelineError, .emptyInk)
        }
        XCTAssertEqual(t.manifest.items.count, 0)
    }

    func testStrokesAreReplacedWithoutMovingTheBlock() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.addText("before", at: moment(10))
        let a = t.stroke(at: moment(20), bounds: [0, 0, 10, 10])
        let id = try t.addInk(file: "ink/ink-0001.png", data: "ink/ink-0001.drawing", strokes: [a], endAt: nil, at: moment(20))
        try t.addText("after", at: moment(30))
        let b = t.stroke(at: moment(40), bounds: [0, 20, 10, 10])
        try t.setInk(id: id, strokes: [b], endAt: moment(41).wall)
        XCTAssertEqual(t.manifest.items.map(\.kind), ["marker", "text", "ink", "text"])
        guard case .ink(let p, let endAt, _, _, _, _, let listed) = t.manifest.items[2] else { return XCTFail() }
        XCTAssertEqual(p.at, moment(20).wall)          // the block keeps its time although its first stroke went
        XCTAssertEqual(p.offsetMs, 20_000)
        XCTAssertEqual(endAt, moment(41).wall)
        XCTAssertEqual(listed.map(\.offsetMs), [40_000])
        XCTAssertThrowsError(try t.setInk(id: "nope", strokes: [b], endAt: nil)) { XCTAssertEqual($0 as? TimelineError, .noSuchItem("nope")) }
        let note = t.manifest.items[1].placement.id
        XCTAssertThrowsError(try t.setInk(id: note, strokes: [b], endAt: nil)) { XCTAssertEqual($0 as? TimelineError, .noSuchItem(note)) }
    }

    func testAStrokeMadeWhilePausedHasNoPlaceOnTheAudio() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.endRecording(by: .pause, at: moment(10))
        let stroke = t.stroke(at: moment(15), bounds: [0, 0, 10, 10])
        XCTAssertNil(stroke.spanId); XCTAssertNil(stroke.offsetMs)
        XCTAssertEqual(stroke.at, moment(15).wall)
        let nowhere = t.strokePlacement(at: moment(15))
        XCTAssertNil(nowhere.spanId); XCTAssertNil(nowhere.offsetMs)
    }

    func testAStrokeBegunBeforeAPauseAndReportedAfterLandsOnTheClosedSpan() throws {
        var t = newTimeline()
        let span = try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        try t.endRecording(by: .pause, audioDurationMs: 9_500, at: moment(10))
        let early = t.stroke(at: moment(9), bounds: [0, 0, 10, 10])
        XCTAssertEqual(early.spanId, span); XCTAssertEqual(early.offsetMs, 9_000)
        let late = t.stroke(at: moment(9.8), bounds: [0, 0, 10, 10])
        XCTAssertEqual(late.spanId, span); XCTAssertEqual(late.offsetMs, 9_500)     // never past the audio that was kept
        XCTAssertEqual(late.at, moment(9.8).wall)                                    // its own time is not changed
    }

    func testStrokeOffsetsComeFromTheSteadyClock() throws {
        var t = newTimeline()
        try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        let offsets = [t.stroke(at: moment(65), bounds: [0, 0, 1, 1]),
                       t.stroke(at: moment(70, wallShiftMs: 3_600_000), bounds: [0, 0, 1, 1]),
                       t.stroke(at: moment(300, wallShiftMs: -90_000), bounds: [0, 0, 1, 1])].map(\.offsetMs)
        XCTAssertEqual(offsets, [65_000, 70_000, 300_000])
    }

    func testClosingASpanStillPullsStrokesBackInsideTheAudio() throws {
        var t = newTimeline()
        let span = try t.startRecording(file: "audio/audio-001.m4a", at: moment(0))
        let a = t.stroke(at: moment(5), bounds: [0, 0, 1, 1])
        let b = t.stroke(at: moment(9.9), bounds: [0, 0, 1, 1])
        try t.addInk(file: "ink/ink-0001.png", data: "ink/ink-0001.drawing", strokes: [a, b], endAt: nil, at: moment(5))
        try t.endRecording(by: .pause, audioDurationMs: 9_000, at: moment(10))
        let listed = strokes(of: t.manifest.items[1])
        XCTAssertEqual(listed.map(\.offsetMs), [5_000, 9_000])
        XCTAssertEqual(listed.map(\.spanId), [span, span])
        XCTAssertEqual(listed[1].at, moment(9.9).wall)
        XCTAssertEqual(t.manifest.problems(finished: false), [])
    }
}
