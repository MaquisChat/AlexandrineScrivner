# Stage 2: Video Clips Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The owner can shoot a video clip in the middle of a session: one tap starts it, a small camera tile floats over the page while typing carries on underneath, a photo can still be taken, and the clip ends by a tap, by Stop, or cleanly with a line on the page when the app leaves the front. Built now with a stand-in camera and checked in the iPhone simulator on the hosted Macs.

**Architecture:** Core gains a clip lifecycle on `SessionController` shaped like the photo one: a request handed out at the tap, then exactly one answer from the camera, which may come late. All the rules (what "finished" means, what happens at Stop, at a crash, on a reopened session, to the folder's name) live in Core, so the real camera in stage 1c cannot get them wrong. The App adds a stand-in video camera that writes a small real `.mov`, the floating tile, the clip rows, and the endings the screen is responsible for.

**Tech Stack:** Swift, SwiftUI, AVFoundation (`AVAssetWriter`, H.264) and AVKit (`VideoPlayer`) in the App only; XCUITest. Core stays Foundation-only and is tested on Linux.

**Spec:** `docs/superpowers/specs/2026-11-23-field-notebook-recorder-design.md`, sections 5.1, 5.2, 5.5, 5.6, 5.7, 5.8, 6.2, 6.3. The look follows the approved mockup "Video while writing".

## What this plan leaves to stage 1c

The real camera and its live picture in the tile; real clip sound through the one owner of the microphone; ending a clip when the phone locks (Core and the wording handle `lock` now, nothing sends it); 1080p settings and orientation; a real photo during a real clip; proof that none of this glitches the session audio. The full list is at the end. The device steps are in the owner's checklist written in Task 6.

## Global Constraints

- Everything in `docs/superpowers/plans/2026-11-24-stage-1b-screens.md` "Global Constraints" still holds: iOS 26.0, iPhone only, no network, no third-party packages, nothing in the Photos library, sessions out of backups, words on screen come from Core where Core has them, 44-point touch targets, labels and identifiers on every control, the repository is public.
- The camera is a stand-in. The red "Trial version" line stays and names clips; the tile and the stand-in clip both say in their own picture that they are stand-ins.
- Clip files are `video/clip-0001.mov`, `clip-0002.mov`, and so on. A number is never handed out twice in a run and a name already on disk is skipped. The stand-in writes only to the path Core hands out.
- A clip's item is listed while it records. For a clip, a file that is there but empty counts as not there.
- Opening a finished session only to read it still changes nothing.
- Raw error text is never shown. Notices are sentences, and Core chooses them.
- Stage 2 began on `stage-2`, cut from `stage-1b`. The repairs recorded below are on `stage-3`.

## How this stage is tested

Core is test-first on Linux (`swift test --package-path Core`; 215 tests before this plan).

GitHub's Mac checks request both the Intel and Apple-silicon Macs for each run. A `Walks: <test names>` line in the newest commit selects only those simulator walks and skips the separate compile checks. A full run without the line includes the compile checks and all walks. The wait for a Mac and the time on it vary. Wait for the run to finish before pushing again, because a new push cancels the run on that branch. Look at the screenshots and read the session and media checks for the files the app saved.

## Review Focus

1. **The owner believes a clip is recording, or has sound, when it does not.** It ended when the app left the front, or broke, or recording was paused under it, and nothing says so. `testAClipEndedByLeavingTheAppWritesALineAndTellsTheOwner`, `testAClipThatBreaksIsKeptAndTheOwnerIsTold`, `testAClipsSoundIsLiveOnlyWhileAudioIsRecording` (Task 3); the pause, the break and the "left the app" steps of the walks (Tasks 4, 5).
2. **Stop with a clip still recording.** The session looks finished, a half-written file gets a checksum, or the audio goes on recording after Stop was confirmed. `testStopEndsAnOpenClipAndWaitsForItsFile`, `testAnyAnswerAfterStopFinishesTheSession`, `testStopBeforeTheCameraHasBegunFinishesWhenItAnswers` (Task 3); the last step of `test5AClip`.
3. **A place or a sound in a clip that the owner believes is off.** `testAClipCarriesNoPlaceWhenLocationIsOff`, `testAClipOnAReopenedSessionWritesTheOwedLocationOffLineFirst` (Task 3); `testAClipCalledSilentMustHaveNoSoundTrack` (Task 1) and the strict check of the paused clip (Task 6).
4. **The app is closed in the middle of a clip.** The clip is kept if its file holds something, taken off the page and named if not, and the session is complete either way. `testReopeningAfterBeingClosedMidClipKeepsTheClip`, `testReopeningWhenTheClipFileNeverReachedTheDisk`, `testReopeningWhenTheClipFileIsEmpty` (Task 3); walk `test6ClosedDuringAClip`, whose recovered folder the checker reads (Task 5).
5. **A session that was finished stops being finished.** A clip, or a clip with a photo taken during it, on a stopped session; the folder renamed under a clip. `testAClipOnAFinishedSessionLeavesItFinishedOnceItsFileIsFinal`, `testAPhotoDuringAClipOnAFinishedSessionLeavesItFinished`, `testTheFolderIsNotRenamedWhileAClipIsBeingWritten` (Task 3).

## Rulings made in this plan

Each was decided without asking, on the owner's standing instruction to proceed. They are copied into `docs/judgment-calls-2026-12-08.md` in Task 6.

- **A clip that ends without being asked writes a line on the page when it ends**, as well as the reason on the clip itself. *Why:* the design says "a marker says why", and the clip's own row sits at its start time, far up the page. *If wrong:* one marker type to take back out of the format. This reverses a ruling of 24 November ("the clip's own `endedBy` is the record").
- **"Leaving the foreground" means the app going to the background**, not merely becoming inactive (Control Centre, a system alert). *Why:* a real camera keeps running through those. *If wrong:* a clip carries on under Control Centre.
- **A clip's `sound` is fixed when it starts.** Pause, resume or an interruption do not end a clip or change the value; the screen says "video without sound" for as long as the audio is not recording. *Why:* the format has one value per clip. *If wrong:* the format would need to say when a clip's sound stopped.
- **The screen is kept awake whenever a clip is recording**, covered or not. The design says "while covered". *Why:* a phone propped up and filming has nobody touching it either. *If wrong:* a clip started and forgotten keeps the screen lit and readable, and uses the battery, until the clip is ended.
- **Stop stops the audio at once**, and only then waits for the clip's file. *Why:* after the owner has confirmed Stop nothing more must be heard. *If wrong:* none seen.
- **Tapping a finished clip plays it** in the system's player; it does not start by itself. *Why:* both mockups draw a play button on it. *If wrong:* the player is one file to remove.
- **A clip that breaks but left something on disk stays on the page**, marked as cut short, with a notice and a line; a clip that left nothing is taken off, with a notice and a line. An empty clip file is removed, because it holds nothing; no other file is ever deleted. *Why:* footage is never thrown away. *If wrong:* a clip that cannot play sits on the page until the session is deleted.
- **Only one clip at a time.** *Why:* one camera. *If wrong:* nothing to change until there is a second camera.
- **No captions, rear camera only, no controls on the tile.** *Why:* the format has no caption and the design gives flip and zoom only to the photo view. *If wrong:* added later.
- **No limit on a clip's length.** *Why:* the design sets none. *If wrong:* a forgotten clip can fill the phone's storage and end the audio recording with it; a storage warning while a clip records is on the stage 1c list.

## Requirements

The `V` numbers identify the video requirements in this plan.

| Number | Requirement | Where |
|---|---|---|
| V1 | The Video button starts and stops a clip in both layouts. Its label changes with its state. | Task 4 |
| V2–V3 | Show a movable camera tile during a clip and keep the note field usable for typing. | Task 4 |
| V4 | Show “with video” when clip sound is live and show a recording row while the clip is open. | Tasks 1, 3 and 4 |
| V5–V6 | Put each clip on the page at its start time and record its file, sound, length and reason for ending. Handle start, finish and failure through the same clip lifecycle. | Tasks 2 and 3 |
| V7 | Keep session audio running independently of the clip. | Task 3 checks the recording state. Listening for gaps is part of stage 1c. |
| V8–V9 | Allow clips while paused or after Stop. A clip started while the session audio is idle is silent. | Tasks 1, 3, 4 and 6 |
| V10 | A pause during a clip leaves the clip running and shows “Video without sound”. | Tasks 3 and 4 cover the screen. Silencing the real clip is part of stage 1c. |
| V11, V13–V14 | End the clip when the app goes into the background, leave it stopped on return and put the reason on the page. | Tasks 1, 3 and 5 |
| V12 | End the clip when the screen locks and record the reason. | Tasks 1 and 3 cover the end reason and wording. Sending the lock event is part of stage 1c. |
| V15–V16 | Stop the session audio at once when Stop is confirmed. Finish the open clip before marking the session complete. | Tasks 1, 3 and 4 |
| V17 | On reopening after the app was closed mid-clip, keep the video that reached disk and tell the owner what was recovered or lost. | Tasks 2, 3 and 5 |
| V18–V19 | Wait until the writer is done before renaming the folder. Use a free numbered filename and list each successfully saved clip. | Task 3 |
| V20 | Allow a photo to be taken during a clip. | Tasks 3 and 4 |
| V21 | Stamp the clip's place when location is enabled and a location fix is available. | Task 3 |
| V22–V24 | Put the clip time, device make and model in the saved movie. Add a location stamp only when available and enabled. Leave out the Live Photo identifier. Check the saved media against the session record. | Tasks 4 and 6 |
| V25 | Set the real camera's resolution and orientation. | Stage 1c |
| V26 | Use the saved video's own length when it can be read. | Tasks 2 and 3 |
| V27–V29 | Show clip rows in both layouts and write a line for each clip in `notes.md`. | Tasks 1 and 4 |
| V30, V32 | A clip keeps running when the notebook is hidden and when the layout changes. Hide also covers the tile. | Task 4 |
| V31 | Keep the screen awake during a clip and release it when the clip ends. | Task 5 |
| V33 | Return a stopped session to complete once its new clip is saved. | Task 3 |
| V34, V36 | Show the clip count and use wording that names video. The trial banner says the clip is a stand-in. | Tasks 4 and 5 |
| V35 | Keep clips in the session's `video/` folder. The writer uses the path it is given, and the checker reports unlisted files. | Tasks 4 and 6 |
| V37–V38 | Keep one owner of the microphone and connect the real camera. | Stage 1c |
| V39 | Label and identify the controls, and keep them usable in dark appearance at the largest text size. | Tasks 4 and 5 |
| V40 | Cover recording, playback, ending and recovery in simulator walks. | Tasks 4 and 5 |
| V41 | Tell the owner when a clip fails to start or breaks, and keep any video that was saved. | Tasks 3 and 5 |
| V42 | Give the owner a checklist for the real-device trial. | Task 6 |
| V43 | Keep the schema, checker, documentation and sample in step with the format. | Task 1 |

---

### Task 1: The format learns three things about clips

**Files:**
- Modify: `Core/Sources/ScrivnerCore/Manifest.swift`, `ManifestProblems.swift`, `Wording.swift`, `Page.swift`, `SessionCheck.swift`, `SessionSummary.swift`, `MediaFacts.swift`, `MediaCheck.swift`, `SessionController.swift` (`lastRecordingMarker`, `isFinished` only)
- Modify: `format/field-session.v1.schema.json`, `format/README.md`, `format/valid/all-kinds.json` (regenerated), `Core/Tests/ScrivnerCoreTests/SchemaSamplesTests.swift` (`allKinds()`), the design spec's block table in section 5.2 (Marker row)
- Test: `ManifestProblemsTests.swift`, `PageTests.swift`, `SessionCheckTests.swift`, `SessionListTests.swift`, `SessionControllerFixTests.swift`, `MediaFactsTests.swift`, `MediaCheckTests.swift`

**Interfaces:**
- Produces: `MarkerType.clipEnded` (raw value `"clip-ended"`). Its `detail` is `background`, `lock`, `interruption` or `not-saved`.
- Produces: `Wording.marker(.clipEnded, detail:)`: "Video clip ended: the app left the screen"; "Video clip ended: the screen locked"; "Video clip ended: an interruption"; "Video clip not saved" for `not-saved`; "Video clip ended" for anything else.
- Produces: `PageRow.markerType: MarkerType?` (nil for rows that are not markers) and `PageRow.isStillRecording: Bool` (true only for a clip with no `endedBy`). `PageRow.Content` is unchanged.
- Produces: `Manifest.hasOpenClip: Bool` (any video item with no `endedBy`).
- Changes: "finished" everywhere means no open span, **no open clip**, and every listed file hashed. `Manifest.problems(finished: true)` reports `items[i].endedBy` "is missing: a finished session has no clip still recording"; `SessionController.isFinished`, `SessionCheck.folder` and `SessionSummary.list` use the same rule.
- Changes: `SessionController.lastRecordingMarker` ignores `clipEnded` as it ignores the two location markers. `Page.markerLine` adds no " · local time" to it.
- Produces: `MediaFacts.hasSound: Bool?` (true when ExifTool reports a sound track in the file, false when it reports none, nil when the file could not be read), and in `MediaCheck` for a clip: `sound` false with a sound track in the file is a PROBLEM, "has a sound track although session.json says it has no sound"; `sound` true with none is a warning, "has no sound track although session.json says it has sound".

- [ ] **Step 1: Failing tests.**
  - `ManifestProblemsTests.testAFinishedSessionHasNoClipStillRecording`: `SchemaSamplesTests.allKinds()` with its first clip's `endedBy` removed gives exactly one problem, at `items[3].endedBy`, when `finished: true`, and none when `finished: false`.
  - `PageTests.testMarkerWording` gains the eighth string and the four details; `PageTests.testAClipEndedLineIsNotAboutRecording`: a manifest with a `clipEnded` marker (detail `background`) gives a row whose content is exactly `.marker("Video clip ended: the app left the screen")` and whose `markerType` is `.clipEnded`; a still-recording clip's row has `isStillRecording == true` and a finished one false.
  - `SessionCheckTests.testAnOpenClipMakesASessionUnfinished`: a folder whose manifest has every hash but one clip without `endedBy` gives the single "not finished" problem.
  - `SessionListTests.testASessionWithAnOpenClipIsNotFinished`.
  - `SessionControllerFixTests.testAClipEndedLineDoesNotChangeTheRecorderState`: start, stop; load the saved manifest, add the marker with `SessionTimeline(resuming:)` and `addMarker`, save it with `SessionStore.save`, reopen: `recorderState` is `.stopped` and `stop()` writes no second "Stopped".
  - `MediaFactsTests.testSoundTrack` (ExifTool output with and without an audio track); `MediaCheckTests.testAClipCalledSilentMustHaveNoSoundTrack` and `testAClipWithSoundButNoSoundTrackIsAWarning`.
- [ ] **Step 2: Run; see them fail to build or fail.**
- [ ] **Step 3: Implement.** In the schema add `"clip-ended"` to the marker `type` enum, change the marker's description to "about recording, location, or a clip that ended without being asked", and extend the description of `detail`. In `format/README.md` add a short section "Markers" naming the eight types and what `detail` holds for `interrupted` and for `clip-ended`, and change the finished rule to "no span is open, no clip is still recording, and every listed file has its hash". In the design spec's section 5.2 table add "a clip ended without being asked, with the reason" to the Marker row. Add one `clip-ended` marker to `SchemaSamplesTests.allKinds()` after its first clip and regenerate with `UPDATE_EXAMPLE=1 swift test --package-path Core`; the worked example must come out byte for byte unchanged.
- [ ] **Step 4: Everything passes:** `swift test --package-path Core`; `cd format && npm run validate` (3 valid, 15 rejected); `EXIFTOOL=<the workbench's copy> tools/check-example.sh` ends `EXAMPLE CHECK OK` (the example's two clips differ in sound and must both still pass).
- [ ] **Step 5: Commit.** `feat(core): a line for a clip that ended unasked; a finished session has no clip still recording; a silent clip has no sound track`

---

### Task 2: The timeline's clip calls take what a camera knows

**Files:**
- Modify: `Core/Sources/ScrivnerCore/SessionTimeline.swift`
- Test: `Core/Tests/ScrivnerCoreTests/SessionTimelineTests.swift`

**Interfaces:**
- Produces: `public enum ClipLength: Equatable, Sendable { case byTheClock, file(Int), unknown }`.
- Changes: `startClip(file: String, gps: GeoPoint?, sound: Bool? = nil, at moment: Moment) throws -> String`. `sound` given is used as it is; `nil` keeps today's behaviour. Throws `TimelineError.clipAlreadyOpen` (new case) if a clip is open.
- Changes: `endClip(id: String, by end: ClipEnd, length: ClipLength = .byTheClock, at moment: Moment) throws`. `.file` wins over the clock; `.unknown` leaves `durationMs` absent.
- Produces: `setClip(id: String, endedBy: ClipEnd? = nil, length: ClipLength? = nil) throws`, for a clip already closed: changes only what is given. `length` may be `.file` or `.unknown`; `.byTheClock` changes nothing.
- Produces: `openClipElapsedMs(at moment: Moment) -> Int?` (nil when no clip is open or it was not started in this run) and `openClipId: String?`.
- Changes: `recoverAfterCrash(spanDurationMs: Int?, clipDurationsMs: [String: Int] = [:], at moment: Moment) throws`, keyed by the clip's file path.
- Changes: `addCrashMarker()` also counts a clip's start plus its length as "last known".

- [ ] **Step 1: Failing tests.** `testAClipTakesTheSoundItIsGiven`; `testTheFilesOwnLengthWinsOverTheClock` (10 s by the clock, `.file(9_400)` gives 9400); `testAClipCanBeClosedWithNoLength`; `testAClosedClipsReasonAndLengthCanBeCorrected`; `testOnlyOneClipAtATime`; `testOpenClipElapsed` (nil, then 7000 after 7 s, then nil after the end); `testRecoveryGivesAClipTheLengthReadFromItsFile` (a clip in the list gets its length and `.interruption`; one not in the list keeps none).
- [ ] **Step 2: Run; see them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: `swift test --package-path Core` passes;** nothing under `format/` changed.
- [ ] **Step 5: Commit.** `feat(core): the timeline's clip calls take the sound, the file's length and a recovered length`

---

### Task 3: The clip lifecycle on the session controller

**Files:**
- Modify: `Core/Sources/ScrivnerCore/Hardware.swift`, `SessionController.swift`, `SessionStore.swift` (an empty clip file counts as missing)
- Modify: `Core/Tests/ScrivnerCoreTests/Fakes.swift`
- Create: `Core/Tests/ScrivnerCoreTests/SessionClipTests.swift`
- Modify: `App/Sources/SessionModel.swift` (only the new cases in the `SessionNotice.text` switch, so the App still compiles; syntax-checked here)

**Interfaces:**
- Consumes: Tasks 1 and 2.
- Produces, in `Hardware.swift`: `public struct ClipRequest: Equatable, Sendable { public let file: String; public let url: URL; public let moment: Moment; public let place: GeoPoint?; public let sound: Bool }`, with no public initialiser.
- Produces, on `SessionController`:
  - `public func prepareClip() -> ClipRequest?` Call at the tap. Nil if a clip is already being made. Writes the owed "Location off" line first, hands out the next free name, stamps the place by the same rule as a photo, and sets `sound` to whether audio is recording at that moment. Nothing is listed yet.
  - `public func clipStarted(_ request: ClipRequest, at began: Moment? = nil)` The camera has begun writing. Lists the clip on the page at `began ?? request.moment`, with the request's `sound` and `place`, and saves.
  - `public func clipEnded(_ request: ClipRequest, by reason: ClipEnd, fileLengthMs: Int? = nil, at ended: Moment? = nil)` The file is complete. `ended` is when the clip really ended, for the line on the page; default now.
  - `public func clipFailed(_ request: ClipRequest)` The camera could not start, or stopped by itself, or could not finish the file.
  - `public var isClipRecording: Bool` True from `clipStarted` until the answer, whether or not Stop has come in between.
  - `public var clipElapsedMilliseconds: Int?` For the tile.
  - `public var clipSoundIsLive: Bool` True only while a clip that began with sound is recording and audio is recording now.
  - `open(...)` gains a last parameter `clipLength: (URL) -> Int? = { _ in nil }`.
- Produces: `SessionNotice.clipEnded(ClipEnd)`, `.clipNotSaved`, `.clipCutShort`.
- Produces, in `Fakes.swift`: `func film(_ c: SessionController, seconds: Double, by: ClipEnd = .user, clock: FakeClock, fileLengthMs: Int? = nil) throws -> ClipRequest` (prepare, write `Data("clip".utf8)` to the URL, `clipStarted`, advance the clock, `clipEnded`).

**Rules, each pinned by a test below.** "On disk" means there and not empty.
1. Every request is answered once. A second answer, or an answer for a request this controller did not hand out, is ignored.
2. While a clip is being made (from `prepareClip` until its answer) the folder is not renamed, `isFinished` is false, and `prepareClip` returns nil.
3. `clipEnded` with its file on disk closes the clip with the reason, and with the file's length when given, else the clock's. A reason other than `.user` or `.stop` writes the `clipEnded` line at `ended` and appends the notice `.clipEnded(reason)`.
4. A clip that breaks. `clipFailed`, or `clipEnded` whose file is not on disk:
   - file on disk: the clip stays (it is listed at `request.moment` first if it was not yet), closed with `.interruption` and no length; if it had been listed before, the line "Video clip ended: an interruption" is written; notice `.clipCutShort`.
   - no file, or an empty one: the clip is taken off the page if it was listed, an empty file is removed, the line "Video clip not saved" is written if it had been listed; notice `.clipNotSaved`.
5. Stop. `stop()` while a clip is being made stops the audio and writes "Stopped" at once, closes a listed clip with `.stop` at the clock's length, and remembers that Stop is waiting; no checksum is set yet. Whatever the answer then is (ended with any reason, failed, file gone) the clip keeps `.stop`, or is taken off the page if its file is not on disk; its length is set from the file if given, or to unknown if it failed; no `clipEnded` line and no `.clipEnded` notice are written (the two break notices still are); and the session is then finished, unless recording has been resumed meanwhile, in which case nothing is finished. A clip first listed after Stop is treated the same when it is answered.
6. A finished session stays finished. If the session was finished when the clip was asked for, and recording has not been resumed since, then when the clip is answered every listed file that has no checksum gets one: the clip, and anything saved while it ran.
7. `pause()`, `resume()`, `interruptionBegan` and `interruptionEnded` neither end a clip nor change its `sound`; spans open and close as usual; `clipSoundIsLive` follows the audio.
8. `open` of a session cut off with a clip open: the clip stays if its file is on disk, with `endedBy` `.interruption` and its length from `clipLength` when that can read it, and the notice `.clipCutShort` is added when it cannot; the clip is dropped and named in `.recovered(dropped:)`, and an empty file removed, if not. The session is finished as it stands.

- [ ] **Step 1: Failing tests** in `SessionClipTests` (set up as `SessionControllerFixTests`, with `reopen`):
  - `testAClipIsListedWhileItRecordsAndClosedWhenItEnds`: after `clipStarted` the last row is a clip with `isStillRecording`, `isClipRecording` is true, the file is `video/clip-0001.mov`, the manifest on disk equals the one in memory; after 12 s and `clipEnded(by: .user)`, `durationMs` is 12000, no notice, no new marker.
  - `testAClipsFileLengthWinsOverTheClock`; `testAClipTakesTheMomentTheCameraSaysItBegan` (400 ms after the request).
  - `testAClipMadeWhilePausedHasNoSoundAndNoPlaceOnTheAudio` (V8, V9).
  - `testPausingAndResumingDuringAClipLeavesItOpen`, `testAnInterruptionDuringAClipLeavesItOpen` (V10); `testPausingBetweenTheTapAndTheCamerasStartKeepsTheSoundAskedFor`.
  - `testAClipsSoundIsLiveOnlyWhileAudioIsRecording`: true; false after `pause()`; true after `resume()`; false after `interruptionBegan`; never true for a clip begun while paused; false with no clip.
  - `testAudioIsUntouchedByAClip` (V7): spans and `recordedMilliseconds` are the same with and without a clip in the middle.
  - `testAPhotoDuringAClip` (V20).
  - `testAClipEndedByLeavingTheAppWritesALineAndTellsTheOwner` (V11, V13, V14): markers end "Video clip ended: the app left the screen", placed at the `ended` moment passed in, not at now; notices are `[.clipEnded(.background)]`; `recorderState` is still `.recording`; `prepareClip()` afterwards gives `clip-0002`.
  - `testAClipEndedByTheOwnerWritesNoLine`.
  - `testAClipCarriesAPlaceWhenLocationIsOnAndFresh`, `testAClipCarriesNoPlaceWhenLocationIsOff`, `testAStaleReadingGivesAClipNoPlace` (61 s old), `testSwitchingLocationOffDuringAClipKeepsItsPlace` (V21).
  - `testAClipOnAReopenedSessionWritesTheOwedLocationOffLineFirst`.
  - `testClipNumbersAreNeverReused`, `testAClipNameAlreadyOnDiskIsNotHandedOut` (V19).
  - `testOnlyOneClipAtATime`; `testASecondAnswerIsIgnored`; `testAnAnswerForSomeoneElsesRequestIsIgnored`.
  - `testAClipThatNeverStartedLeavesNothingBehind` (V41): `prepareClip` then `clipFailed`: no item, no line, notices `[.clipNotSaved]`, the next clip gets the next number.
  - `testAClipThatBreaksIsKeptAndTheOwnerIsTold`: started, file on disk, `clipFailed`: kept with `.interruption` and no length; the line "Video clip ended: an interruption"; notices `[.clipCutShort]`.
  - `testAClipThatFailedBeforeItWasListedButLeftAFileIsListed`: no unlisted `.mov` is left; no line.
  - `testAClipWhoseFileIsGoneIsTakenOffThePage`, `testAClipWhoseFileIsEmptyIsTakenOffThePageAndTheFileRemoved`: the line "Video clip not saved"; notices `[.clipNotSaved]`; the check has no findings beyond "not finished".
  - `testTheFolderIsNotRenamedWhileAClipIsBeingWritten` (V18).
  - `testStopEndsAnOpenClipAndWaitsForItsFile` (V15): the clip has `.stop`, one "Stopped" line, audio is not recording, `isFinished` false, no checksum on the clip, `isClipRecording` still true.
  - `testAnyAnswerAfterStopFinishesTheSession`: after that, each of `clipEnded(by: .stop, fileLengthMs: 8_000)` (length 8000), `clipEnded(by: .background)` (reason stays `.stop`, no line after "Stopped", no `.clipEnded` notice), `clipFailed` with the file there (length unknown, `.clipCutShort`) and `clipFailed` with it gone (off the page, `.clipNotSaved`) ends with `isFinished` true and `SessionCheck.folder(c.folder).findings == []`.
  - `testStopBeforeTheCameraHasBegunFinishesWhenItAnswers`: `prepareClip`, `stop()`, `clipStarted`, `clipEnded`: the clip has `.stop`, the session is finished.
  - `testAnAnswerAfterRecordingResumedDoesNotFinish`: stop, resume, then the answer: no notice about finishing, `isFinished` false, recording.
  - `testStopAfterTheClipHasEndedFinishesAtOnce`.
  - `testAClipOnAFinishedSessionLeavesItFinishedOnceItsFileIsFinal` (V33); `testAPhotoDuringAClipOnAFinishedSessionLeavesItFinished`; `testAClipThatBreaksOnAFinishedSessionLeavesItFinished`.
  - `testOpeningAFinishedSessionWithClipsChangesNothing`: `session.json` byte for byte the same after `reopen`.
  - `testReopeningAfterBeingClosedMidClipKeepsTheClip` (V17): with `clipLength: { _ in 3_200 }` the clip has `.interruption` and 3200, notices `[.recovered(dropped: [])]`, finished, clean check. With the default reader the length is absent and `.clipCutShort` is added.
  - `testReopeningWhenTheClipFileNeverReachedTheDisk`; `testReopeningWhenTheClipFileIsEmpty` (the clip is gone and named, no file is left, clean check).
  - `testNoticesAboutClipsAreSentences`.
- [ ] **Step 2: Run; see them fail to build.**
- [ ] **Step 3: Implement.** Keep the clip being made in one private value (its request; whether it is listed and under which id; whether the session was finished before it; whether Stop is waiting). Check expected cases before calling the timeline; do not leave them to `attempt`, which would turn them into "something unexpected happened".
- [ ] **Step 4: `swift test --package-path Core` passes;** nothing under `format/` changed; every App source still parses (`swiftc -parse`).
- [ ] **Step 5: Commit.** `feat(core): the clip lifecycle on the session controller`

---

### Task 4: A clip on screen

**Files:**
- Create: `App/Sources/Hardware/StandInVideo.swift`, `App/Sources/CameraTile.swift`, `App/Sources/ClipRows.swift`
- Modify: `App/Sources/SessionModel.swift`, `SessionView.swift`, `MarginLayout.swift`, `PlainLayout.swift`, `PageRows.swift`, `Theme.swift` (`Trial.line`), `AppModel.swift` (the `clipLength` reader in `repairSessionsThatWereCutOff`; simulator-only argument `-uiTestingClipBreaks`)
- Modify: `App/UITests/WalkthroughTests.swift`

**Interfaces:**
- Consumes: Task 3.
- Produces: `final class StandInVideo` with
  - `func start(_ request: ClipRequest, style: ClockStyle) throws` creates the file and begins writing after `prepareClip`. The stand-in uses the request's time even if starting the writer takes longer.
  - `func finish() async throws -> Int?` Completes the file; the length written, in milliseconds. Throws if the writer did not complete. Calling it a second time is refused by the caller's guard, never passed to the writer.
  - `var onStopped: (() -> Void)?` Called on the main actor if a frame cannot be written, or, with `-uiTestingClipBreaks`, two seconds after the start.
  - `static func length(of url: URL) -> Int?`
  It writes with `AVAssetWriter`: H.264, 320 by 240, one frame a second, each frame saying "Stand-in video" and the clock time; `movieFragmentInterval` of one second so that a file cut off by a kill can still be read; a silent sound track when `request.sound` and none when not; metadata items `com.apple.quicktime.creationdate` (from `request.moment`, local time with its offset, in Apple's form), `com.apple.quicktime.make` "Apple", `com.apple.quicktime.model`, and `com.apple.quicktime.location.ISO6709` only when `request.place` is set. No other place; no content identifier. It writes only to `request.url`.
- Produces, on `SessionModel`:
  - `@Published private(set) var clipCounter: String?` nil when no clip is recording, else "0:23".
  - `func toggleClip()`. Starting: `prepareClip`, `standIn.start`, `clipStarted(request)` (the clip's time is `request.moment`, the instant written inside the file); a throw from `start` gives `clipFailed`.
  - One private path that ends a clip, `endClip(by:at:)`, holding one "being ended" state: the first request sets it with its reason; a later request neither finishes the file again nor changes the reason. It finishes the file, then answers Core with `clipEnded`, or with `clipFailed` if `finish()` threw. `onStopped` goes through `clipFailed` on the same path.
  - The Video button takes no tap while a clip is being ended, nor for one second after a clip last started or ended.
  - `stateWord` gains " · with video" while `clipSoundIsLive`, and " · video without sound" while any other clip records.
  - `func stop() async`: `controller.stop()` first (the audio ends and "Stopped" is written at the tap), then the clip's file is finished and Core answered, then publish.
- Produces: `SessionActions.video: () -> Void`. The Stop dialog's action awaits `session.stop()` and closes the screen if the session is finished.
- Produces: `CameraTile`: 118 by 158 points, radius 12, the drawn stand-in with the words "Stand-in camera", a red badge top-left with the running length, "Drag to move". Each layout reports the frame of its writing area to `SessionView` through a preference (its scroll view's frame less that view's own safe-area insets, which is what the keyboard and the plain layout's button strip take). `SessionView` draws the tile over the page, below both the cover and the app-switcher shade. Its position is a unit point inside the writing area (start: top right, 14 points in); it is clamped while dragged and whenever the area changes; if the area is lower than the tile plus 28 points the tile is drawn at two thirds size. While covered it is hidden from accessibility and takes no touches. Identifier `camera-tile`; label "Stand-in camera view, recording <length>. Drag to move."
- Produces: clip rows. Layout A (`ClipRow`): finished, a dark box 84 points high, radius 10, a circled play glyph, "Video clip", its length, and Core's note under it; recording, a box with a 1-point red outline, a red dot and "Video clip recording". Layout B: the 76-point thumbnail with the time, the length and the note under it. Identifier `clip-row` in both. The accessibility label is "Video clip made at <time>" and then the note, or "Video clip recording since <time>"; the accessibility value is the length ("0:48"), or empty when it is not known.
- Changes: `MarkerLine` takes the row. It is drawn as a recording marker (red dot, red words) only when `row.markerType` is one of `recordingStarted`, `paused`, `resumed`, `stopped`, `interrupted`; a clip line is drawn like the location lines.
- Changes: the Video buttons (identifier `video` in both layouts) lose `.disabled`, the dimming and the hint "Video clips come in a later version". At rest: label "Record video". While a clip records: filled recording red, a white stop square, the words "Stop clip" in layout A, label "Stop clip" in both.
- Changes: `Trial.line` reads "Trial version. No sound is recorded, photos and video clips are stand-ins and nothing is located. Do not use it for a real interview."
- Changes: the walkthrough's `recorderState` helper takes the words before " · ".

- [ ] **Step 1: Write the stand-in camera, the model, the tile, the rows, the buttons and walk `test5AClip` together.** The walk is launched with `-uiTesting -uiTestingLocation` and no reset, so that the session it leaves joins the one `test3AWholeSession` left, for the checker; if `recorder-state` does not appear after New session it presses `layout-switch` once.
  1. New session. `trial-banner`'s words contain "video clips". Type "Before the clip" without Return.
  2. Double-tap `video`. Expect: its label is "Stop clip"; `camera-tile` exists; the recorder state reads "recording" and the bar's words contain "with video"; a `clip-row` whose label begins "Video clip recording"; the note field still has the keyboard; type " and during" and read back "Before the clip and during".
  3. The tile's frame lies inside the screen above the keyboard and meets none of `video`, `photo`, `hide`, `pause-resume`, `stop`, nor the note field. Screenshot `clip-recording-margin`.
  4. Press `pause-resume`. Expect the bar's words to contain "video without sound". Press it again. Expect "with video".
  5. Press `photo`. Expect a `photo-row`; the tile is still there.
  6. Drag the tile onto `pause-resume`: expect its top at or below the bottom of `session-title`. Drag it onto `photo`: expect its bottom at or above the top of the keyboard. The note field still has the keyboard and reads the same.
  7. Switch layout. Expect the tile, "Stop clip" and the `clip-row` still there, and the tile clear of `video`, `photo`, `hide`, `pause-resume`, `stop`. Screenshot `clip-recording-plain`.
  8. Press `hide`. Expect the screen entirely black and no `camera-tile`. Screenshot `hidden-during-a-clip`. Double tap. Expect the tile back.
  9. Double-tap `video`. Expect: no tile; label "Record video"; exactly the one `clip-row` so far, whose label contains neither "recording" nor "no sound" and whose value matches `^[0-9]+:[0-9]{2}$`; no notice; the note field still has the keyboard and reads the same. Screenshot `clip-finished-plain`. Switch layout back; screenshot `clip-finished-margin`.
  10. Press `pause-resume` (pause). Press `video`, wait until the tile's label shows at least 0:02, press `video`. Expect a second `clip-row` whose label contains "no sound". Resume.
  11. (Replaced in Task 5.) `stopSession()`. The list's first row says "2 clips" and does not say "Not finished".
- [ ] **Step 2: Syntax-check every App file and run `Walks: test5AClip`.** Look for `WALKTHROUGH OK` and `SESSION CHECK OK`. Read and resolve any checker finding about a clip's file. The execution record below explains how the stand-in and recovery make the movie header agree with the time on the page before its checksum is taken.
- [ ] **Step 3: Look at the five screenshots against the mockup; fix what is off.**
- [ ] **Step 4: Push once without a `Walks:` line; both Macs must end `RESULT: OK` and `WALKTHROUGH OK`; fix until they do.**
- [ ] **Step 5: Commit.** `feat(app): video clips with a stand-in camera, the floating tile and clip rows`

---

### Task 5: How a clip ends, and what the app says about clips

**Files:**
- Create: `App/Sources/ClipPlayer.swift`
- Modify: `App/Sources/SessionModel.swift`, `SessionView.swift`, `SettingsView.swift`, `SessionListView.swift`, `AppModel.swift`, `App/project.yml`
- Modify: `App/UITests/WalkthroughTests.swift`

**Interfaces:**
- Consumes: Task 4.
- Produces: `SessionModel` observes `UIApplication.didEnterBackgroundNotification`. In that handler, at once: note the clock, ask the system for background time (`beginBackgroundTask`), end the clip with `.background` at the noted moment through the one ending path, then give the background time back. Nothing restarts the clip.
- Produces: the screen is kept awake in exactly one place: `SessionModel.publish()` sets `UIApplication.shared.isIdleTimerDisabled = controller.isClipRecording`, and `leave()` sets it false. In simulator builds only, the `video` button and the list's `new-session` button carry the accessibility value "screen kept awake" while the flag is set.
- Produces: `SessionNotice.text`: `.clipEnded(.background)` "The video clip ended when the app left the screen. It was not started again."; `.lock` "... when the screen locked. ..."; `.interruption` "... because of an interruption. ..."; `.clipNotSaved` "The video clip could not be saved and is not on the page."; `.clipCutShort` "The video clip stopped because of a problem. What was recorded before that has been kept, but it may not play." When one of these arrives it is also posted as an accessibility announcement. The launch note for a repaired session adds "A video clip was cut off and may not play." when Core says so.
- Produces: `ClipPlayer` (a sheet with AVKit's `VideoPlayer`, identifier `clip-player`, and a Done button `clip-player-done`), opened by tapping a finished `clip-row`, which is a button with the hint "Plays the clip". The player does not start by itself and has `allowsExternalPlayback` false. For a clip with no readable length it shows "This clip cannot be played." A clip still recording does nothing when tapped.
- Changes, wording: the camera permission sentence, "Takes photos and video clips for the session."; the location one, "Records where photos and video clips were taken, when location is switched on." The location alerts: off, "Nothing new from now on will carry a place. Places already saved in this session stay where they are.", with, only while a clip is recording, "The video clip being recorded now keeps the place where it began."; on, "From now on, each photo and video clip will carry the place it was taken. This cannot be taken out of a photo or clip afterwards." Settings: "a session keeps where it started and each photo and video clip keeps where it was taken". The delete confirmation: "Its recording, photos, video clips and notes will be removed from this iPhone. This cannot be undone." (on an iPad it says "this iPad") The empty list: "A session records audio while you write notes and take photos and video clips. Everything is stamped with its time."

- [ ] **Step 1: Write these and the rest of the walks together.**
  `test5AClip` after step 10 (replacing step 11):
  11. `video`'s value is not "screen kept awake". Tap the `clip-row` whose label contains "no sound" (the newest, in view). Expect `clip-player`. Screenshot `clip-playing`. Press `clip-player-done`.
  12. Press `video`; its value is "screen kept awake". Wait until the tile's label shows at least 0:02. Press the Home button, wait five seconds, bring the app back. Expect: a marker beginning "Video clip ended: the app left the screen"; a notice containing "left the screen"; `video`'s label is "Record video" and its value is not "screen kept awake"; no tile; the recorder state still "recording"; the newest `clip-row`'s value is under 0:05 (a clip that only ended on return would be longer). Screenshot `clip-ended-by-leaving`. Dismiss the notice.
  13. Press `video`, wait for 0:02, then stop the session with the clip running (`stopSession()`). Expect the list; its first row says "4 clips" and does not say "Not finished"; `new-session`'s value is not "screen kept awake".
  `test1ListSettingsAndDeleting` is launched with `-uiTestingClipBreaks` as well, and before it stops its short session: press `video`; expect, within ten seconds, no tile, the label "Record video", a notice containing "stopped because of a problem", and a marker "Video clip ended: an interruption". (Its session is deleted at the end of the walk, so the broken clip never reaches the checker.)
  `test3AWholeSession` makes one short clip before its Stop, so that `test4LargestTextInTheDark` reads a session with a clip in it; `test4` gains `video` in both lists of controls that must be hittable, expects a `clip-row`, and its two screenshots show it.
  `test6ClosedDuringAClip` (launched with `-uiTesting` only, no reset; runs last): new session, write a note, press `video`, wait until the tile's label shows at least 0:03, terminate the app, launch again. Expect the launch notice; the newest row does not say "Not finished"; open it; a `clip-row` whose label contains "ended by an interruption" and whose value matches `^[0-9]+:[0-9]{2}$` and is not "0:00" (which proves the cut-off file was read); the marker "Interrupted (the app was closed unexpectedly)". Screenshot `recovered-with-a-clip`. The session is complete as it stands and is left for the checker.
- [ ] **Step 2: Push with `Walks: test1ListSettingsAndDeleting test5AClip test6ClosedDuringAClip`; fix until all pass,** and the run ends `SESSION CHECK OK` with the recovered folder among those checked. If the cut-off file cannot be read back, stop and record it: the ruling that such a clip is kept then rests only on the sentence "may not play". If the system player cannot be opened or closed reliably by the walk after two attempts, take step 11's player part out of the walk, keep the player, and add opening and closing it to the owner's checklist.
- [ ] **Step 3: Look at the screenshots,** including the clip row and the Video button in dark appearance at the largest text size.
- [ ] **Step 4: Push once without a `Walks:` line; both Macs must pass; fix until they do.**
- [ ] **Step 5: Commit.** `feat(app): a clip ends cleanly when the app leaves the front; playing a clip; wording that names clips`

---

### Task 6: The checker reads the clips; documents

**Files:**
- Modify: `tools/mac-walkthrough.sh`, `README.md`, `docs/guides/mac-setup.md` (section 10)
- Create: `docs/judgment-calls-2026-12-08.md`, `docs/adr/0005-video-clips.md`, `docs/guides/device-checklist-stage-2.md`

- [ ] **Step 1:** In `tools/mac-walkthrough.sh` the report of what is inside the media files stays for information where it concerns `audio/` (the stand-in recorder). The run now fails: if ExifTool cannot be fetched; if a line `PROBLEM  media tags` appears, or "Media tags were not checked" for any session; if any PROBLEM or warning line has a subject beginning `video/` or `photos/`; or if a run that included `test5AClip` leaves no `video/*.mov` in the folders copied out. The last line gains the number of photos and clips looked inside.
- [ ] **Step 2:** The documents, in plain language. The decision record says how a clip begins and ends and why (the rulings above, the format's new line, what "finished" means). The judgment calls file lists every decision made without asking in this stage, with the three most worth the owner's eye at the top. The checklist is what the owner does on the iPhone once the real camera is in: shoot a clip while typing; take a photo during a clip; pause during a clip and listen to the clip afterwards; hide and return; leave the app mid-clip; lock mid-clip; force-quit mid-clip, reopen and play the clip; pause, then a clip; start a clip and leave the phone untouched past its auto-lock time (the screen stays on), then end the clip and wait again (it dims and locks); play a clip while recording and listen to the session audio across that moment; stop with a clip running; share; run the checker; import into the workbench and compare with the page. The README and the guide say that clips are stand-ins too.
- [ ] **Step 3: A full run on both Macs** (no `Walks:` line). Both must end `WALKTHROUGH OK`, with `SESSION CHECK OK` for all saved session folders, including the recovered one. Fix and repeat until both pass. Look at every screenshot once more.
- [ ] **Step 4: Commit and push.** `ci: a fault inside a photo or clip the app wrote fails the run; stage 2 documents`

---

## What this leaves for stage 1c

Added to the list in the stage 1a and 1b plans:

- The real camera answers through the same four calls. `clipStarted` is called from the capture output's "did start recording" with the first frame's moment; `clipEnded` from "did finish recording", with the reason worked out from the capture session's interruption (background, lock), the file's own length, and the moment it ended.
- The one owner of the microphone feeds a clip sound only while `clipSoundIsLive`: a clip that began with sound goes quiet while recording is paused, and has sound again after resume.
- Ending a clip when the phone locks, and the `lock` reason.
- The tile's content is the only part of `CameraTile` that changes: a preview layer in place of the drawn stand-in, and its words and label lose "Stand-in".
- Keep the real clip's file readable if the app is killed (a fragment interval), as the stand-in does.
- Playing a clip while the session is recording must not disturb the session audio: play it muted while recording, or not at all, decided on the device.
- A storage warning while a clip records.
- Remove `StandInVideo` and `-uiTestingClipBreaks` with the other stand-ins, and only then change `Trial.line`.
- Reading every file through at Stop is on the main thread; a real clip is hundreds of megabytes. Move it off before real clips exist.
- The owner's checklist in `docs/guides/device-checklist-stage-2.md`.

## Execution record

The stand-in video work landed on `stage-2`. The video review and follow-up repairs landed on `stage-3`, where video also runs alongside iPad handwriting. A clip cut off while the audio was paused or stopped gets a video notice of its own. Stop keeps the notebook open when a clip was lost, so the owner can read the notice. Both layouts show when a clip has no live sound, and the player covers its picture when the app becomes inactive.

The stand-in stamps the time when Video is tapped. The native QuickTime movie header now uses that same time, including on recovery, before the file gets its checksum. On a Mac the checker measures the interrupted video across the saved fragments. The Linux checker reads the length in the header.

## How it was checked

- The first focused run passed the list, whole-session, recording and interruption walks on both Macs (`test1ListSettingsAndDeleting`, `test3AWholeSession`, `test5AClip` and `test6ClosedDuringAClip`). The screenshots showed the sound status and the recovered clip. `test8LostClipAtStop` reached the visible notice on both Macs, but its assertion also found the sessions list behind the notebook. The test now checks the visible notice and waits for Close to return to the list. [First phone run][video-first]
- A separate read of the saved movies checked seven files from each Mac. The native and Apple creation dates agreed with the session time to the second, each video length matched to the millisecond, and all fourteen checksums matched. The recovered Intel clip lasted 2.115 seconds. The header described the first 1.007 seconds, and one later fragment contained the rest. The stopped session in the lost-clip walk had no listed or saved movie. [Saved files from the first phone run][video-first]
- The focused repeat passed `test5AClip`, `test6ClosedDuringAClip` and `test8LostClipAtStop` on both Macs, along with the required checks on the saved folders, photos and clips. Screenshots from both Macs showed the lost-clip notice in the stopped notebook and the finished session in the list after Close. [Focused phone repeat][video-repeat]
- The full Mac workflow at `fca30de` ran without a `Walks:` filter. All eight iPhone walks and the required checks of the saved session folders, photos and movies passed on both Macs. The app also compiled for a device without signing. The owner's device trial still needs to check the real capture hardware and the system's picture of the player in the app switcher. [Full Mac run][video-full]

[video-first]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48509188314
[video-repeat]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48514985973
[video-full]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48525875829
