# Stage 3: iPad Layout and Handwriting Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On an iPad the owner can write by hand on the same page they type on: a tool at the bottom switches between handwriting and typing, each handwriting block sits on the page at the time its first stroke began, every stroke keeps its own time and place on the audio, and the block is stored in the session folder as a picture and as drawing data. The capture buttons run down the left edge. Built with the stand-in hardware and checked in an iPad simulator on the hosted Macs.

**Architecture:** Core gains ink on the timeline and an ink lifecycle on `SessionController`, shaped like the note and photo ones: the App writes a block's two files, then tells Core which strokes they hold; Core lists the block, places each new stroke on the audio, and owns every rule (what closes a block, what happens at Stop, after Stop, at a rename, at a crash, to an emptied block). The rules for how the writing area grows and how big a block's picture is are pure functions in Core, so Linux tests pin them and the App and the page model cannot disagree. The App adds a PencilKit canvas inside the page, a tool pill, a left rail, and the pictures.

**Tech Stack:** Swift, SwiftUI, PencilKit and ImageIO in the App only; XCUITest on an iPad simulator. Core stays Foundation-only and is tested on Linux.

**Spec:** `docs/superpowers/specs/2026-11-23-field-notebook-recorder-design.md`, sections 3, 5.2, 5.4, 5.6, 5.7, 6.1, 6.2, 6.4, 7 (stage 3) and 8. The look follows the approved mockup "iPad mini · typing and handwriting on one page".

## What this plan cannot settle

Whether iPadOS sees the owner's stylus as a pencil or as a finger, whether a resting hand leaves marks, and how writing feels (lag) can only be seen on the real iPad. This stage is built to be right when the stylus counts as a finger, which is the harder case, and promises nothing about a resting hand. The steps are in the owner's checklist written in Task 6, and in stage 0's stylus run.

## Global Constraints

- Everything in the stage 1b and stage 2 plans' "Global Constraints" still holds, except "iPhone only": iOS 26.0, no network, no third-party packages, sessions out of backups, words on screen come from Core where Core has them, 44-point touch targets, labels and identifiers on every control, raw error text never shown, the repository is public.
- No key of `session.json` changes. `npm run validate` must still end `SCHEMA CHECK OK (3 valid, 15 rejected)` and `format/valid/all-kinds.json` must still match byte for byte. Nothing under `format/examples` changes.
- Ink works with any touch. Nothing reads `UITouch.type`, force, tilt, hover, or uses `UIPencilInteraction`, the system tool picker, or handwriting-to-text. The drawing policy is set in one place.
- Ink files are `ink/ink-0001.png` and `ink/ink-0001.drawing`, one shared number per block, never handed out twice in a run, a name already on disk skipped. They are addressed by relative path and resolved against the session's current folder at every write.
- A block's files are on disk before `session.json` lists what they hold. A write draws the picture and writes both files to the app's temporary folder before either is moved; the drawing data is moved first and the picture second, each by one atomic replace (`rename`), never remove-then-move. So nothing half-written and no stray file is ever in `ink/`, and there is no moment at which one of the pair is missing.
- The picture is dark ink on an opaque white ground at 2 pixels per point, drawn in light appearance whatever the iPad shows, with the block's top-left corner at pixel 0,0. It never carries a place.
- Ink carries no location and adding ink never writes a "Location off" line.
- The iPhone shows handwriting but offers none: no tools, no writing area.
- Work on branch `stage-3`, on top of `stage-2`. (Core Tasks 1 to 3 were built ahead, from c7dfe5e, while stage 2 waited on the hosted Mac; the branch is rebased onto the head of `stage-2` before its first push.)

## How this stage is tested

Core is test-first on Linux (`swift test --package-path Core`; 273 tests before this plan).

App code is compiled and walked through on the hosted Macs. The checks gain an iPad job: the same walkthrough script with `SCRIVNER_SIMULATOR="iPad mini (A17 Pro)"` and the iPad walks (class `PadWalkthroughTests`), with its own screenshots, session folders and verdict; the iPhone job runs the iPhone walks as before plus one new one. A commit line `Walks: <test names>` still limits a round. After every round the screenshots and every ink picture the app wrote (printed into the log by the script) are looked at, and the checker's report on the iPad session folders is read.

## Review Focus

1. **Writing scrolls the page instead of drawing, or does both.** A one-finger drag on the writing area must leave a stroke and move nothing. `testPad0AStrokeDoesNotMoveThePage` (Task 4, the proof this stage stands on), and the same assertion after every drawing step of `testPad1WritingByHand`.
2. **Erased handwriting that is not really gone.** A stale picture, a left-over pair of files after a block is emptied, a stroke still listed. `testErasingIsWrittenAtOnce`, `testAnEmptiedBlockLeavesThePageAndItsFilesAreDeleted` (Task 2); the erase steps of `testPad1WritingByHand`, where the file list and the picture are checked after erasing (Task 5).
3. **Handwriting lost, or wrongly timed, when the app is closed.** The drawing data was saved but the picture or the list of strokes was not. `testOpeningBringsTheListOfStrokesBackInLineWithTheDrawing`, `testAStrokeFoundOnlyInTheDrawingKeepsItsTimeAndHasNoPlaceOnTheAudio` (Task 2); `testPad2ClosedWhileWriting` (Task 5).
4. **A checksum beside a file that changed.** Handwriting added to a stopped session. `testInkOnAFinishedSessionClearsItsChecksumsWhileOpenAndFinishesAgainWhenClosed`, `testClosedAppWithABlockOpenOnAFinishedSessionReadsAsNotFinished` (Task 2).
5. **The cover leaks, or drawing goes on underneath it.** `testPad1WritingByHand` hides with a block open and the tools showing, checks every pixel is black, drags on the cover and checks the stroke count did not change (Task 5).

## Rulings made in this plan

Rulings K-D1 to K-D23 were made when the requirements were read (they are listed in Task 6's judgment-calls step, each with *Why* and *If wrong*). The ones below were made while designing, and change two of those.

- **A stroke's time is PencilKit's own start time for it, kept in the drawing data; its place on the audio is worked out from that time and both clocks read together when the stroke is reported, at most two seconds later** (`Moment.earlier(at:readingNow:)`). (K-D18, changed after the critique: nothing is noted while a stroke is being made.) *Why:* the time lives in the drawing file as well as in `session.json`, so the two can always be brought back into line by matching times; and PencilKit reports strokes late and out of step with its "began" calls, so pairing the two is where strokes get each other's places. *If wrong:* if the device's clock is corrected in those two seconds, the stroke's place on the audio is off by the size of the correction.
- **A new block is written in an area at the foot of the page, where the note field stands, and takes its place among the rows when it is closed.** *Why:* that is how a note being typed already behaves, and it keeps the canvas out of the part of the page that is built only as it comes into view. *If wrong:* a block written across a pause appears above the "Paused" line when it closes, as a note does.
- **A closed block is changed in the writing area at the foot of the page; its row stays where it is and says it is being changed.** (Changed after the critique, which showed that a second canvas inside the rows needs its own sizing, scaling and state.) *Why:* "editing an older block does not move it" is about the block's place on the page and in time, which it keeps; one canvas in one place is the part that was proved. *If wrong:* the block would be opened where it stands, as first planned.
- **A block wider than the page it is shown on is shown smaller, never clipped; when it is changed, the writing area is as wide as the block and is shown smaller to fit.** *Why:* a block written in landscape must still be readable and editable in portrait.
- **The app writes a block's files at once after erasing, and at most every two seconds while strokes are added; Core saves the list of strokes at every report.** *Why:* the picture of something erased must not outlive the erasing; and a stroke that is in the files but not in the saved list comes back after a kill with no place on the audio.
- **A block's number is never handed out twice in one run of the app. After the app is opened again, the number of a block that was emptied and was the last may be used again.** (K17 narrowed.) *Why:* the session folder has nowhere to keep a counter, and no key may change. *If wrong:* a counter key at the next format version.
- **The writing area is a white card in both light and dark appearance.** *Why:* what is written then looks the same as the picture that is exported. (K-D11.)
- **Undo is switched off on the canvas.** *Why:* there is no undo button, and a shake or three-finger swipe would otherwise bring back erased strokes in an order that muddles their times. *If wrong:* an undo button is added with the bookkeeping it needs.
- **A clip that ended when the device locked says "the screen locked"**, not "the phone locked", because the app now runs on an iPad too. (Done on `stage-2`, commit c95d952; nothing left to do here.) The same goes for "the phone" in three other sentences: "Check that the phone has free storage" (twice in `AppModel`) and "the phone is not charging" (`Warnings.swift`) become "this device".
- **The margin of layout A keeps its iPhone width on the iPad** (the mockup draws 72 points). *Why:* one rule for the margin; the difference is 6 to 14 points. *If wrong:* one number.

## Changes after two independent readings (2026-12-08)

Two readers attacked this plan before the app was built on it: one on Core and the format (15 findings), one on the app and the proof (21). Every finding was accepted. Where the text further down disagrees with this section, this section stands.

**Core (done, 348 tests).** `reopenInk` on a finished session clears the block's two checksums and saves before it hands out the names (`testReopeningABlockOnAFinishedSessionIsSavedAsUnfinishedBeforeAnythingIsWritten`). A first report whose earliest stroke is `.found` lists the block at that time with no place on the audio (`testAFirstStrokeWithNoMomentStillListsTheBlockAtItsTime`, `testAFirstReportListsTheBlockAtItsEarliestStroke`). A clip that answers while a block is open does not finish the session; closing the block does (`testAClipAnsweredWhileABlockIsOpenFinishesTheSessionWhenTheBlockCloses`, both orders). Every report that changes the strokes is saved at once (`testEveryReportIsSavedAtOnce` replaces the two-second test). `InkFound` gains `ended: Instant?` and the repair sets `endAt` from it. `InkMatch.marks(drawing:listed:new:)` asks `new` by the stroke (`(InkFound) -> Moment?`), never by position. `Moment.earlier(at:readingNow:)` is new. The schema and `InkStroke` say `bounds` are on the block's own canvas. Added: `testClosingTwiceDoesNothingTheSecondTime`, `testStopWhilePausedClosesTheBlock`, `testEmptyingABlockOnAFinishedSessionLeavesItFinished`. `SessionNotice.text` in the app has both new sentences: "Some handwriting was brought back in line with what was saved." and "The latest handwriting could not be saved. It will be tried again."

**Task 4, the proof.**
- There is no `-uiTestingPen` argument. On an iPad the bottom bar of layout A gets a plain two-way switch for the proof (`tool-pen`, `tool-keyboard`); Task 5 replaces it with the pill. The walk, in full: launch with reset; landscape; start a session; type notes until the page is longer than the screen; tap `tool-pen`; note the frame of the last note row; draw three strokes inside `writing-area`, two quick and one slow (about three seconds), two seconds apart; after each, the row's frame is unchanged and the area's value counts one more stroke; press `hide`, check every pixel is black, double-tap; tap `tool-keyboard`: one `ink-row`; Stop.
- While a block is being written in the area, its row is left off the page (`publish()` drops the row whose id is `controller.openInkId`, as it drops the open note's). The writing area carries the id the page scrolls to. The walk checks no `ink-row` exists while the area is open.
- What the proof must read, beyond the screenshot and the picture: (a) from the app's trace, for each stroke, PencilKit's creation time against the times the canvas said drawing began and ended, which settles whether the creation time is the start of the stroke; (b) the area's value in the simulator, "3 strokes, 3 matched": the model re-reads the `.drawing` it has just written and pairs its strokes with the list by time (`InkMatch.marks` gives three `kept`), which settles whether the time survives being saved; (c) in the printed `session.json`, each stroke's `offsetMs` within 300 ms of its `at` less its span's start; (d) the checker's line for the ink picture: no alpha (`sips -g hasAlpha`, the script fails the suite on a picture with alpha), and whether the time and make/model read back; if they do not, they are left out and that is recorded.
- The script: `SCRIVNER_SUITE=phone|pad` picks the simulator and the test class. Walk names beginning `testPad` belong to `PadWalkthroughTests`, the rest to `WalkthroughTests`; a suite with none of the named walks prints `WALKTHROUGH OK (no walks for this suite)` and exits 0. Screenshots and session folders go to `build/screenshots-<suite>` and `build/walkthrough-sessions-<suite>`. The clip check applies to the phone suite; the pad suite requires at least one `ink/*.png` looked inside. A PROBLEM or warning about `ink/` fails the run like one about `video/` or `photos/`. Ink pictures are printed in the existing screenshot frame, named `<session>__ink__ink-0001.jpg`.
- The workflow: the matrix gains `suite: [phone, pad]`; all three artifact names gain `-${{ matrix.suite }}`; the walkthrough step gets `SCRIVNER_SUITE`.
- After the proof passes: one push with no `Walks:` line; every job must pass. The same at the end of Task 5.

**Task 5.**
- One helper opens a session for both callers (`AppModel.repairSessionsThatWereCutOff` and `SessionModel.open`): for a session that is not finished it redraws the picture of every block whose drawing can be read (no count test) and passes the same `inkStrokes` reader to `SessionController.open`.
- `SessionModel.tick()` calls `ink.tick()` first, before the save and before the interrupted return. `saveNow()`, `pause()` and the screen's `hide()` call `ink.flush()` before anything else.
- Strokes made in this run are those whose time is not among the block's strokes when it was opened; each gets `Moment.earlier(at: its time, readingNow: clock.now())`. Nothing is recorded in `canvasViewDidBeginUsingTool` except, in the simulator, a trace line.
- An ink row's picture is not read through `ThumbnailCache` as it stands: the cache key gains the file's modification date.
- Choosing a drawing tool scrolls the writing area into view. The walks draw through one helper, `draw(from:to:)`, which works inside the part of `writing-area` that is on screen and clear of the tool pill and the camera tile.
- Launch arguments: `testPad0` resets; `testPad1`, `testPad2`, `testPad3` and `test7InkOnThePhone` do not. Every pad walk sets its orientation first, taps the tool it needs, and leaves its session finished. `-resetSessions` also clears the remembered tool.
- `testPad1`, corrected and added to: "start a clip (the second block closes: two `ink-row`s); draw beside the tile (a third block, '1 stroke'); drag the tile (still '1 stroke'); end the clip; draw again ('2 strokes', the same block)". One highlighter stroke. After the eraser step, Command-Z changes nothing; with a pen tool chosen, Command-Shift-B covers and uncovers. After the erase-and-Done and after the portrait edit, a screenshot of the row to compare with the printed picture; the portrait stroke's `bounds` are read in the printed `session.json` against where it was drawn.
- `testPad2`, corrected and added to: it ends with `ink-done` then `close` (a session put right at launch is finished and shows Close, not Stop). Strokes saved before the kill still carry `spanId` and `offsetMs`; no "brought back in line" note when nothing was lost. Added: pause, draw, terminate, relaunch, open: the strokes listed equal those in the drawing. Added: draw a stroke, press Home at once, wait three seconds, terminate, relaunch: exactly that count.

## Requirements

The `K` numbers identify the requirements for this stage. This table is the reference for them.

| Requirement | Where |
|---|---|
| K1 runs on iPad; iPhone stays portrait | Task 4 |
| K2 iPad mini size, landscape reference, portrait works | Tasks 4, 5 (walk rotates) |
| K3 capture buttons down the left edge | Task 5 |
| K4 drawing tools at the bottom | Task 5 |
| K5 both layouts on iPad | Task 5 |
| K6, K8 tool switches hand and keyboard; any touch draws | Tasks 4, 5 |
| K7 iPhone: typing only, shows existing ink | Task 5 (`test7InkOnThePhone`) |
| K9 stylus and palm unknown | checklist, Task 6 |
| K10 drawing does not scroll; page still scrolls | Task 4 (proof), Task 5 |
| K11, K12, K13 how a block begins, grows, closes | Tasks 1, 2, 5 |
| K14, K15, K16 per-stroke times, across a pause, never past the audio | Tasks 1, 2 |
| K17 two files with one number, never reused in the same run of the app | Task 2 |
| K18, K19 the picture; the data | Tasks 4, 5 |
| K20 saved as it happens | Tasks 2, 5 |
| K21, K22 Stop; ink after Stop | Task 2 |
| K23 notes.md line unchanged | Task 2 (asserted) |
| K24, K25 ink rows in layouts A and B | Tasks 1, 5 |
| K26, K27 reopen, erase, emptied block | Tasks 2, 5 |
| K28 Hide | Task 5 |
| K29 after a crash | Tasks 2, 5 |
| K30 folder renamed under an open block | Task 2 |
| K31 no location | Tasks 2, 3 |
| K32 says iPad, not iPhone | Tasks 3, 5 |
| K33 one page, one keyboard focus | Task 5 |
| K34 checker looks inside ink pictures | Task 3 |
| K35 format contract and decision record | Tasks 3, 6 |
| K36 scripts and hosted checks cover the iPad | Tasks 4, 6 |
| K37 device checklist; guides | Task 6 |
| K38 labels, dark, large text | Task 5 (`testPad3LargestTextInTheDark`) |
| K39 clip tile and ink together | Task 5 |

---

### Task 1: Ink on the timeline, and the rules of the writing area

**Files:**
- Create: `Core/Sources/ScrivnerCore/InkArea.swift`
- Modify: `Core/Sources/ScrivnerCore/SessionTimeline.swift`, `Core/Sources/ScrivnerCore/Page.swift`
- Test: `Core/Tests/ScrivnerCoreTests/InkAreaTests.swift` (new), `SessionTimelineTests.swift`, `PageTests.swift`

**Interfaces:**
- Produces:
  - `public enum InkArea` with `firstHeight = 240.0`, `step = 160.0`, `nearBottom = 80.0`, `ceiling = 1200.0`, `padding = 12.0`, `smallest = 44.0`, `pixelsPerPoint = 2.0`, and
    - `static func height(now: Double, inkBottom: Double) -> Double`: the height the area should have once ink reaches down to `inkBottom`: `now`, raised by whole steps until `inkBottom <= height - nearBottom`, never above `ceiling`, never below `now`.
    - `static func isFull(height: Double, inkBottom: Double) -> Bool`: true when `height >= ceiling` and `inkBottom > ceiling - nearBottom`.
    - `static func pictureSize(strokes: [[Double]]) -> (width: Double, height: Double)`: from the canvas's top-left corner to `padding` past the ink's right and bottom edges, each rounded up to a whole point, each at least `smallest`; bounds that are not four finite numbers are ignored; no strokes gives `(smallest, smallest)`.
  - On `SessionTimeline`:
    - `public func strokePlacement(at moment: Moment) -> (spanId: String?, offsetMs: Int?)`: where a stroke begun at `moment` falls on the audio: on the open span; or on a span that has closed since but was recording at that moment, never past its `durationMs`; otherwise neither. `place(at:)` is rebuilt on it.
    - `public mutating func addInk(file: String, data: String, strokes: [InkStroke], endAt: Instant?, at moment: Moment) throws -> String`: lists a block at `moment` (its first stroke's beginning). Throws `TimelineError.emptyInk` when `strokes` is empty.
    - `public mutating func setInk(id: String, strokes: [InkStroke], endAt: Instant?) throws`: replaces the block's strokes and `endAt`; `at`, `utcOffset`, `spanId`, `offsetMs`, the file names and the block's position among the items are untouched. Throws `noSuchItem` for an id that is not an ink block's.
  - `PageRow.Content.ink(file: String, width: Double, height: Double)`: the size from `InkArea.pictureSize` of the item's strokes.

- [ ] **Step 1: Failing tests for `InkArea`.** `testTheAreaGrowsByAStepWhenInkComesNearItsBottom` (240 with ink to 150 stays 240; to 161 gives 400; to 500 gives 720), `testTheAreaNeverGrowsPastItsCeiling` (1200 stays 1200 for any ink), `testTheAreaIsFullOnlyAtTheCeilingWithInkNearTheBottom` (1200 and 1121 true; 1200 and 1120 false; 1040 and 1039 false), `testAPictureRunsFromTheCornerToJustPastTheInk` (strokes `[12, 40.5, 180, 22]` and `[12, 70, 96, 20]` give 204 by 102), `testAPictureIsNeverSmallerThanATouchTarget`, `testBrokenBoundsAreIgnored`.
- [ ] **Step 2: Run** `swift test --package-path Core --filter InkAreaTests`. Expected: fails to compile.
- [ ] **Step 3: Write `InkArea`.**
- [ ] **Step 4: Failing timeline tests.** `testAnInkBlockIsListedAtItsFirstStroke` (at 65 s: item `at` t0+65 s, `offsetMs` 65000, one stroke equal to it), `testStrokesAreReplacedWithoutMovingTheBlock` (a block between two notes stays between them, `at` unchanged after `setInk`), `testAStrokeMadeWhilePausedHasNoPlaceOnTheAudio`, `testAStrokeBegunBeforeAPauseAndReportedAfterLandsOnTheClosedSpan` (begun at 9 s, span closed at 10 s with 9.5 s of audio kept: span id of the closed span, offset 9000; begun at 9.8 s: offset 9500), `testStrokeOffsetsComeFromTheSteadyClock` (`FakeClock.wallShiftMs` jumps between strokes; offsets 65000, 70000, 300000), `testAnInkBlockMustHaveAStroke`, `testClosingASpanStillPullsStrokesBackInsideTheAudio` (through `addInk`).
- [ ] **Step 5: Write the three timeline functions.** Add `emptyInk` to `TimelineError`.
- [ ] **Step 6: Failing page test** `testAnInkRowCarriesItsPicturesSize`, then change `PageRow.Content.ink` and every `switch` over it (Core only; the App follows in Task 4).
- [ ] **Step 7: Run** `swift test --package-path Core`. Expected: all pass, `all-kinds.json` unchanged.
- [ ] **Step 8: Commit** `feat(core): ink on the timeline; the rules for the writing area and a block's picture`.

### Task 2: The ink lifecycle on the session controller

**Files:**
- Modify: `Core/Sources/ScrivnerCore/Hardware.swift`, `SessionController.swift`, `SessionStore.swift`
- Test: `Core/Tests/ScrivnerCoreTests/SessionInkTests.swift` (new), `Fakes.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces, in `Hardware.swift`:
  - `public struct InkFiles: Equatable, Sendable { public let picture: String; public let data: String }` (relative paths).
  - `public enum InkMark: Equatable, Sendable { case kept(Int); case new(began: Moment, bounds: [Double]); case found(at: Instant, bounds: [Double]) }`. `kept` names a stroke already listed, by its index in the block's list; `new` is a stroke made in this run; `found` is a stroke that is in the drawing data but not in `session.json`: it keeps its time and has no place on the audio.
  - `public struct InkFound: Equatable, Sendable { public let at: Instant; public let bounds: [Double] }`.
  - `public enum InkMatch { public static func marks(drawing: [InkFound], listed: [InkStroke], new: (Int) -> Moment? = { _ in nil }) -> [InkMark] }`: for each stroke of the drawing, in order: `kept(i)` for the first unused listed stroke whose `at` is within 2 ms; else `new` when the closure gives its moment (with `wall` replaced by the stroke's own time); else `found`.
- Produces, on `SessionController`:
  - `public var openInkId: String?` (the listed block being written or changed), `public var openInkFiles: InkFiles?` (from `prepareInk` or `reopenInk` until `closeInk`).
  - `public func prepareInk() -> InkFiles`: closes any block that is open, finishes the note being typed, and hands out the next pair of names. Nothing is listed yet.
  - `public func inkWritten(_ marks: [InkMark], endedAt: Instant?)`: the open block's two files now hold these strokes. The first call with at least one mark lists the block (`at` = its earliest stroke) and saves at once. Later calls replace the strokes; saved at once when a stroke went (fewer `kept` than were listed), otherwise at most every two seconds (`typingSaveInterval`). Without an open block it does nothing.
  - `public func reopenInk(id: String) -> InkFiles?`: a closed block is to be changed; closes any other open block and finishes the note first; nil for an id that is not an ink block's.
  - `public func closeInk()`: the block is closed. With no strokes left (or never listed) it is taken off the page and both files are deleted. If the session was finished when the block was opened and nothing is recording, it is finished again. Saves.
  - `stop()` and `preparePhoto()` and `prepareClip()` call `closeInk()` first. `pause()`, `resume()`, interruptions, `setLocation`, `setTitle` do not.
  - The first change to a block on a finished session clears the session's checksums (`timeline.clearChecksums()`) and remembers to finish again at `closeInk()`; starting to record meanwhile forgets that, as for a clip.
  - `open(...)` gains `inkStrokes: (URL) -> [InkFound]? = { _ in nil }`. For a session that is not finished, each ink block whose data the reader can read has its list brought into line with `InkMatch.marks(drawing:listed:)`: listed strokes not in the drawing go, strokes only in the drawing are added as `found`; a block left with no strokes is taken off the page and its files deleted. A notice `.inkRepaired(Int)` says how many blocks were changed. A finished session is not touched.
  - `SessionNotice.inkRepaired(Int)`, `SessionNotice.inkNotSaved` (raised by the App through `public func inkCouldNotBeWritten()`, once until the next successful `inkWritten`).

- [ ] **Step 1: `Fakes.swift`:** `func write(_ files: InkFiles, in controller: SessionController)` puts two small non-empty files at the paths, and `func draw(_ controller:, strokes: [(seconds: Double, bounds: [Double])], clock:)` does prepare-or-continue, write, `inkWritten`.
- [ ] **Step 2: Failing tests in `SessionInkTests`** (each named for its rule):
  - beginning: `testNothingIsListedUntilTheFirstStroke`, `testTheFirstStrokeListsTheBlockAndSavesAtOnce` (loaded manifest equals the one in memory), `testABlocksNumbersAreNeverReused` (ink-0001, ink-0002; empty the first; the next is ink-0003), `testANameAlreadyOnDiskIsSkipped`, `testStartingToWriteFinishesTheNoteBeingTyped`.
  - strokes: `testEachStrokeKeepsItsOwnTimeAndPlace`, `testABlockRunsOnAcrossAPause` (span ids `[span1, nil, span2]`, one item, `problems(finished: false)` empty), `testAddedStrokesAreSavedAtMostEveryTwoSeconds`, `testErasingIsWrittenAtOnce`, `testErasingTheFirstStrokeKeepsTheBlocksTimeAndPlace`, `testEndAtIsWhatTheAppSaysTheLastStrokeEnded`.
  - closing: `testAPhotoClosesTheBlockFirst` (items in the order ink, photo, ink), `testAClipClosesTheBlockFirst`, `testPausingAndResumingDoNotCloseTheBlock`, `testAnEmptiedBlockLeavesThePageAndItsFilesAreDeleted` (no item, neither file on disk, `SessionCheck.folder` says nothing about `ink/`), `testABlockNeverListedLeavesNoFiles`.
  - Stop and after: `testStopClosesTheBlockAndChecksBothFiles` (`SessionCheck.folder(folder).findings == []`, both hashes set), `testInkOnAFinishedSessionClearsItsChecksumsWhileOpenAndFinishesAgainWhenClosed`, `testClosedAppWithABlockOpenOnAFinishedSessionReadsAsNotFinished` (reload without closing: `isFinished` false and no "does not match its checksum"), `testRecordingAgainWhileABlockIsOpenLeavesTheSessionUnfinished`.
  - reopening: `testAReopenedBlockKeepsItsTimeItsPlaceAndItsFiles`, `testAStrokeAddedLaterCarriesItsOwnTime`, `testReopeningAnotherBlockClosesTheOpenOne`.
  - the folder: `testTheFolderMayBeRenamedUnderAnOpenBlock` (title changed, pause, another stroke written to `openInkFiles` resolved against `controller.folder`, close: both files in the renamed folder, check clean).
  - location: `testInkCarriesNoPlaceAndWritesNoLocationLine` (location on with a fix; then a reopened session with the setting off).
  - notes.md: `testNotesShowOneHandwritingLinePerBlock`.
  - after being closed: `testOpeningBringsTheListOfStrokesBackInLineWithTheDrawing` (drawing has strokes A, C; list has A, B: result A kept with its place, C found without one, notice `.inkRepaired(1)`), `testAStrokeFoundOnlyInTheDrawingKeepsItsTimeAndHasNoPlaceOnTheAudio`, `testABlockWhoseDrawingIsEmptyIsTakenOffAtOpening`, `testAFinishedSessionsInkIsNotReadAtOpening` (the reader is never called), `testABlockWhoseFileNeverReachedTheDiskIsDroppedAndNamed` (existing behaviour, now through the controller).
  - matching: `testMarksPairStrokesByTime`, `testTwoStrokesAtTheSameInstantAreEachPairedOnce`, `testANewStrokeTakesItsTimeFromTheDrawingAndItsPlaceFromTheClock`.
- [ ] **Step 3: Run** `swift test --package-path Core --filter SessionInkTests`. Expected: fails to compile.
- [ ] **Step 4: Implement.** State: `private struct InkInFlight { let files: InkFiles; var itemId: String?; var finishAfter: Bool }`, `private var inkInFlight: InkInFlight?`, `private var highestInkNumber = 0`. Names come from `SessionStore.nextFile(.inkPicture, ext: "png", in:onDiskIn:)` raised past `highestInkNumber`.
- [ ] **Step 5: Run** `swift test --package-path Core`. Expected: all pass.
- [ ] **Step 6: Commit** `feat(core): the handwriting lifecycle on the session controller`.

### Task 3: The checker looks inside handwriting pictures; the format says what ink means

**Files:**
- Modify: `Core/Sources/ScrivnerCore/MediaCheck.swift`, `Wording.swift`, `Page.swift`, `format/README.md`, `docs/adr/0005-video-clips.md`, `docs/guides/device-checklist-stage-2.md`
- Test: `MediaCheckTests.swift`, `PageTests.swift`, `ManifestProblemsTests.swift`

**Interfaces:**
- Produces: `MediaCheck.mediaPaths` includes each ink picture; `MediaCheck.findings(for:facts:)` gives, for an ink picture, a problem `carries a place, which a handwriting picture must never do` when its facts hold a location, and a problem when it holds a capture time more than 1000 ms from the block's `at`; a picture with no time inside draws nothing. `Manifest.problems` gains: an ink block's `endAt`, when present, is not before `at`.

- [ ] **Step 1: Failing tests** `testAHandwritingPictureWithAPlaceIsAProblem`, `testAHandwritingPictureWithNothingInsideIsFine`, `testAHandwritingPicturesTimeMustBeItsBlocks`, `testInkPicturesAreHandedToExifTool`, `testAnInkBlockCannotEndBeforeItBegan`, `testAClipEndedByALockSaysTheScreenLocked`.
- [ ] **Step 2: Implement.** (The "screen locked" wording was done on `stage-2`.)
- [ ] **Step 3: `format/README.md`,** under "Rules the schema cannot express", a paragraph "Handwriting": `bounds` are in points on the block's own canvas, origin at its top-left, x to the right, y down; the picture is drawn from that origin at 2 pixels per point, dark ink on white, and carries no place; `strokes` lists the strokes now in the drawing data, in drawing order; a stroke's `at` is the start time the drawing data keeps for it; a changed block keeps `at`, `spanId` and `offsetMs` even if its first stroke is erased; `endAt` is when the latest stroke still in it ended; nothing records an erasure.
- [ ] **Step 4: Run** `swift test --package-path Core`, `npm run validate`, `tools/check-example.sh`. Expected: all pass, `SCHEMA CHECK OK (3 valid, 15 rejected)`.
- [ ] **Step 5: Commit** `feat(checker): a handwriting picture must carry no place; the format says what ink means`.

### Task 4: The proof: a canvas in the page of an iPad simulator

Nothing else in the App is built until this passes on a hosted Mac. If a one-finger drag cannot be made to draw without scrolling the page, or pictures come out blank, the stage stops here and reports.

**Files:**
- Create: `App/Sources/Ink/InkCanvas.swift`, `App/Sources/Ink/InkPicture.swift`, `App/Sources/Ink/InkModel.swift`, `App/Sources/Ink/WritingArea.swift`, `App/UITests/PadWalkthroughTests.swift`, `App/UITests/WalkHelpers.swift`
- Modify: `App/project.yml`, `App/Sources/MarginLayout.swift`, `App/Sources/SessionModel.swift`, `App/Sources/PageRows.swift`, `App/Sources/PlainLayout.swift`, `App/UITests/WalkthroughTests.swift`, `.github/workflows/mac.yml`, `tools/mac-walkthrough.sh`

**Interfaces:**
- Consumes: Tasks 1 and 2.
- Produces:
  - `project.yml`: `TARGETED_DEVICE_FAMILY: "1,2"` on both targets; `UISupportedInterfaceOrientations~ipad` with all four; the iPhone key unchanged.
  - `final class InkCanvasView: PKCanvasView` with `undoManager` nil; in `didMoveToWindow` it finds the nearest enclosing `UIScrollView` and makes that view's pan wait for this canvas's `drawingGestureRecognizer` to fail.
  - `struct InkCanvas: UIViewRepresentable` (canvas: `drawingPolicy = InkPolicy.drawing` (`.anyInput`), `isScrollEnabled = false`, `overrideUserInterfaceStyle = .light`, white ground, `maximumSupportedContentVersion = .version1`; coordinator is the delegate: `canvasViewDidBeginUsingTool` records `clock.now()`, `canvasViewDrawingDidChange` calls `InkModel.changed(_:began:)` unless the model itself set the drawing).
  - `enum InkPicture { static func png(of drawing: PKDrawing, at: Instant, offset: UTCOffset, device: DeviceInfo) -> Data?; static func found(in drawing: PKDrawing) -> [InkFound]; static func ended(_ drawing: PKDrawing) -> Instant?; static func drawing(at url: URL) -> PKDrawing? }`: the picture at `InkArea.pictureSize` of the strokes' `renderBounds`, 2 pixels per point, in light appearance on white, with the block's time, offset, make and model inside (EXIF and TIFF through ImageIO) and no place.
  - `@MainActor final class InkModel: ObservableObject` owned by `SessionModel`: `@Published var tool: InkTool` (`.keyboard`, `.pen`, `.highlighter`, `.eraser`), `@Published var drawing: PKDrawing`, `@Published var height: Double`, `var strokeCount: Int`, `func changed(_ drawing: PKDrawing, began: Moment?)`, `func flush()`, `func close()`, `func tick()`.
  - `struct WritingArea: View` (identifier `writing-area`, label "Writing area", value "<n> strokes").
  - `tools/mac-walkthrough.sh`: `SCRIVNER_SUITE` (`phone`, the default, or `pad`) chooses the test class and the default simulator; an iPad simulator is created if the Mac has none; every `ink/*.png` in the copied session folders is printed into the log between `INK-PICTURE-BEGIN <session>/<file>` and `INK-PICTURE-END` lines, base64.
  - `.github/workflows/mac.yml`: the build job's matrix gains the suite, so each kind of Mac runs a phone job and a pad job.

- [ ] **Step 1: `project.yml`, the script, the workflow.** Move the walk helpers into `WalkHelpers.swift` as `class Walk: XCTestCase`; `WalkthroughTests` and `PadWalkthroughTests` inherit from it.
- [ ] **Step 2: The canvas, the picture, the model, the area,** wired into layout A only: on an iPad, with the simulator launch argument `-uiTestingPen`, the writing area stands where the note field stands.
- [ ] **Step 3: The walk `testPad0AStrokeDoesNotMoveThePage`:** start a session in landscape; type enough notes that the page is longer than the screen; launch state `-uiTestingPen`; note the frame of the last note row; drag across the writing area three times, two seconds apart; assert `writing-area` says "3 strokes"; assert the note row's frame did not change; drag on a note row and assert the page moved; stop the session. The script prints the block's picture; the checker runs on the folder.
- [ ] **Step 4: Push with** `Walks: testPad0AStrokeDoesNotMoveThePage`. Expected on the pad job: `WALKTHROUGH OK`, `SESSION CHECK OK`. Look at the picture: three dark strokes on white, top-left origin kept. Read `strokes[].at` and `offsetMs` in the printed `session.json`: two seconds apart, on the open span.
- [ ] **Step 5: If the page moved or no stroke appeared,** try, in this order, and record which was needed: the pan-waits-for-drawing link (already in); disabling the page's scrolling while the finger is down on the canvas; a writing area outside the scroll view. If none works, stop and report.
- [ ] **Step 6: Commit** `feat(app): runs on iPad; a drawing canvas in the page, proved on an iPad simulator`.

### Task 5: Handwriting and the iPad arrangement

**Files:**
- Create: `App/Sources/Ink/ToolPill.swift`, `App/Sources/Ink/InkRows.swift`, `App/Sources/Ink/InkRepair.swift`, `App/Sources/PadRail.swift`
- Modify: `App/Sources/SessionView.swift`, `MarginLayout.swift`, `PlainLayout.swift`, `PageRows.swift`, `SessionModel.swift`, `AppModel.swift`, `NoteField.swift`, `Theme.swift`, `SessionListView.swift`, `Hardware/SystemClock.swift`, `App/UITests/PadWalkthroughTests.swift`, `App/UITests/WalkthroughTests.swift`

**Interfaces:**
- Consumes: Tasks 1 to 4.
- Produces:
  - **Arrangement.** `SessionView` measures its width: at 700 points or more it draws `TrialBanner` over `HStack { PadRail; layout }` and the layouts leave out their own banner and capture buttons (`let wide: Bool`). `PadRail`: 104 points wide, strip ground, a rule on its right; `photo` and `video` (72 by 64, symbol over label) at the top; `hide` (72 by 72, filled) at the bottom; the same identifiers as on the iPhone.
  - **Tools.** `ToolPill`, shown only where handwriting is offered (`ThisDevice.offersHandwriting`: the iPad idiom): `tool-pen`, `tool-highlighter`, `tool-eraser`, a divider, `tool-keyboard`; each 48 by 48; the chosen one filled with the accent and saying "selected" as its value. It sits in the page's bottom safe-area inset, centred, so it rides above the keyboard. The tool is remembered (`@AppStorage("tool")`); a session opens with it, an eraser opening as the pen.
  - **Modes.** With the keyboard tool the page is as on the iPhone. With any other tool the note field is not shown, the note being typed is finished, the keyboard goes away, and the writing area stands at the foot of the page. Choosing the keyboard tool closes the open block and gives the note field the keyboard.
  - **A block's life** (`InkModel`): the first stroke asks Core for names, writes the data and the picture, then `inkWritten`; later strokes are written at most every two seconds from the model's one-second tick; an erasure is written at once; `flush()` writes whatever is pending. The area's height follows `InkArea.height` when a stroke ends, never during one; when `InkArea.isFull` the block is closed and a fresh area stands beneath. The block is closed by `ink-done` on the area, the keyboard tool, a photo, a clip, a change of layout, a change of the area's width, Stop and Close. It is flushed, not closed, by Pause, Hide and the app leaving the front.
  - **Rows.** `InkPictureView` shows a block's picture at its size in points on a white card with a thin rule, scaled down only when wider than the column; identifier `ink-row`, label "Handwriting made at <time>". In layout A it sits beside its time; in layout B it is a block of its own in the flow at written size, and a photo taken straight after it sits beside it as beside a note (`PlainBlock.blocks(from:)` gets an ink case).
  - **Changing a block.** On an iPad, tapping an `ink-row` (hint "Opens it to change it") reopens the block in place: the row becomes a canvas holding its drawing at the same scale as the picture was shown; the pill switches to the pen; strokes are matched with `InkMatch.marks`. `ink-done`, or anything that closes a block, closes it.
  - **Hide.** `hide()` flushes; the cover is over everything and the page under it takes no touches.
  - **Stop and Close.** `SessionModel.stop()` and `leave()` flush and close the block before anything else.
  - **After being closed.** `InkRepair.pictures(in:manifest:)` runs for each unfinished session before `SessionController.open`: a block whose drawing can be read and whose picture is missing, or whose drawing holds a different number of strokes from the list, has its picture drawn again. `AppModel` passes `inkStrokes: { InkPicture.drawing(at: $0).map(InkPicture.found) }` to `open`, and says "Some handwriting was brought back in line with what was saved." for `.inkRepaired`.
  - **Words.** `ThisDevice.info.os` says `iPadOS` on an iPad; "this iPhone" becomes `ThisDevice.name` ("this iPad" or "this iPhone") wherever the app says it.
  - **Seeded ink for the iPhone walk.** The simulator-only launch argument `-uiTestingSeedInk` makes one stopped session holding a block drawn by code (`PKStrokePath` with a known creation date).

- [ ] **Step 1: Arrangement, rail, pill, modes.** Push with `Walks: testPad0AStrokeDoesNotMoveThePage`; look at the screenshot in both layouts.
- [ ] **Step 2: The block's life, rows, changing a block, hide, stop, repair, words, seeding.**
- [ ] **Step 3: The walks.**
  - `testPad1WritingByHand` (landscape): the rail's three buttons are on the left edge (`frame.minX < 110`) in both layouts and no `tool-pen` hides behind the keyboard; with the keyboard tool a drag where the area would be leaves nothing; type half a note, tap the pen: the note is on the page; draw three strokes, the last near the bottom: "3 strokes" and the area grew while the row above kept its frame; Pause, draw, Resume, draw: one block, "5 strokes"; Photo: rows in the order ink, photo; draw: a second block; start a clip, draw beside the tile (a stroke is added), drag the tile (none is), end the clip, which closed the block: draw again; eraser across one stroke: one fewer, and the picture and the list on disk agree at the end; erase the rest and tap Done: the block is gone; draw two strokes, Hide: every pixel black, drag on the cover, double-tap: "2 strokes", pen still selected; keyboard tool: `note-field` has the keyboard and the pill is hittable above it; type; switch layout: the ink rows are there at written size; rotate to portrait: `photo`, `video`, `hide`, `stop`, `pause-resume`, every tool hittable; tap the first `ink-row`, add a stroke, Done; Stop.
  - `testPad2ClosedWhileWriting`: draw two strokes, wait three seconds, draw a third and terminate at once; relaunch: the session is listed as cut off and repaired; the block is on the page; reopen it: "3 strokes" or "2 strokes" and the list in `session.json` says the same number; Stop.
  - `testPad3LargestTextInTheDark`: `-uiTestingDark`, largest text; a typed note, a block, a photo; screenshots of both layouts; the block's picture, printed by the script, is still dark ink on white.
  - iPhone: `test7InkOnThePhone`: `-uiTestingSeedInk`; open the session; an `ink-row` labelled "Handwriting made at …" exists in both layouts; no `tool-pen`, no `writing-area`.
- [ ] **Step 4: Rounds with `Walks:`** until each passes; after each, look at every screenshot and every printed picture, and read the checker's report on the iPad folders.
- [ ] **Step 5: Commit** as the work lands: `feat(app): the iPad arrangement and the tool pill`, `feat(app): handwriting blocks on the page`, `test(app): iPad walks`.

### Task 6: Tools, documents, and the full round

**Files:**
- Create: `docs/adr/0006-handwriting.md`, `docs/guides/device-checklist-stage-3.md`
- Modify: `tools/mac-install.sh`, `docs/judgment-calls-2026-12-08.md`, `docs/guides/mac-setup.md`, `README.md`, this plan (execution record)

- [ ] **Step 1: `tools/mac-install.sh ipad app` installs** instead of refusing; `bash -n` passes; the guide's section on the iPad says so.
- [ ] **Step 2: `docs/adr/0006-handwriting.md`:** how a block begins, grows and closes; per-stroke times and where they come from; the two files and what each is for; what editing keeps; that an emptied block's files are deleted, the one exception to "the app never deletes a session's files"; any touch draws and why; what waits for the real stylus.
- [ ] **Step 3: Judgment calls:** a section "iPad and handwriting (branch `stage-3`)" with K-D1 to K-D23 and this plan's rulings, each with *Why* and *If wrong*; in "Most worth a look": a key pressed in handwriting mode types nothing (K-D17), an emptied block's files are deleted (K-D8), no "pencil only" option until the stylus has been tried (K-D15).
- [ ] **Step 4: `docs/guides/device-checklist-stage-3.md`** for the real iPad, in plain language: the stylus draws; a resting hand; writing while recording and listening back; a block across a pause; photo and clip between blocks; erase; hide; rotate; close the app mid-word and reopen; stop, share, run the checker, import into the workbench and compare.
- [ ] **Step 5: `README.md` and `docs/guides/mac-setup.md`** stop saying the app is for the iPhone only.
- [ ] **Step 6: One full push with no `Walks:` line.** Expected: both kinds of Mac pass both jobs; `swift test` on Linux passes; schema and example checks pass. Screenshots and pictures looked at once more.
- [ ] **Step 7: Independent review of the branch** (correctness, the five Review Focus lines, the format contract, plain-language documents), one fix pass, one more full push.
- [ ] **Step 8: Execution record** at the foot of this plan; tick the boxes.

## What this leaves for later

- The real stylus: whether it counts as a pencil, a resting hand, lag. The drawing policy is one line (`InkPolicy.drawing`).
- A handwriting block cannot be deleted except by erasing all of it.
- The workbench still takes ink pictures as field photos (design spec 6.4).
- Very long sessions with many blocks: every picture on the page is decoded as it comes into view; a cache is there for photos and is reused, but has not been measured with ink.

## Execution record

The checkboxes above preserve the original plan. This record draws on the code, test results and screenshots that were reviewed.

- **Tasks 1 and 2.** The Core tests cover stroke times and positions on the audio, how blocks open and close, saving erased strokes, and reopening what reached disk. The later fixes in `fca30de` also cover the wait before saving later strokes, staying on the notebook after a failed ink write at Stop, reusing the same session without reusing an ink number, and finding an unlisted first drawing on reopening. Linux passed all 368 Core tests at this commit.
- **Task 3.** The iPad folder checker looked inside the handwriting pictures on the passing Mac runs. It checked the session record, the files and their checksums, and the pictures' media tags. The walkthrough also checks that ink pictures have no alpha channel.
- **Tasks 4 and 5.** The iPad walkthroughs cover one-finger writing without a page move, scrolling from a note, both layouts, handwriting across a pause, erasing, the cover, upright editing, and recovery. The iPhone handwriting walkthrough passed on both Macs and showed the existing block in both layouts. The iPhone offers typing only. [Focused phone run][stage3-phone-ink]
- **Task 6.** The handwriting decision and the owner's checklist are in the repository. The Mac installer and walkthrough scripts passed Linux shell syntax checks. The eleven iPad page repairs had an independent reading, and the full stage-3 review led to changes to draft visibility, ink saving and recovery. [Independent iPad review][stage3-independent-review]

### How it was checked

- Apple silicon passed all four iPad walkthroughs and the required folder and media checks. On Intel the handwriting recovery and largest-text dark-mode walkthroughs passed. Earlier in the run, the test tool timed out after the pen tap, and the cover check caught the system window grip on an otherwise black screen. Xcode's extra diagnostics later stalled, so the Intel folder and media checks did not run. The screenshots from both Macs were reviewed. [Position-check run][stage3-position-run]
- The next run repeated the two pen and cover walkthroughs. Both passed on both Macs, as did the required folder and media checks. The screenshots showed that the pen opened the writing area, three strokes left the page in place, and the keyboard shortcut brought up the cover. [Pen and cover repeat][stage3-pen-cover-run]
- The independent review run showed the Home Screen and the same five strokes on return, with recording still under way, on both Macs. The upright edit stayed in place after the added stroke was saved. The test's only failure on both Macs was an incorrect simulator state assertion while Home was showing. The walk now captures that screen and checks the recording and the five strokes on return. [Independent review run][stage3-independent-run]
- The full Mac run at `fca30de` passed all eight iPhone and five iPad walks on each kind of Mac, along with the required saved-folder and media checks and the unsigned device compile. The Intel iPad runner lost its connection on the first attempt and passed on a retry of the same commit. I reviewed the screenshots from both Macs. They show the five strokes still there on returning from Home, the complete largest-text draft in dark appearance, and the recovered first drawing on the page. Each iPad run saved nine opaque, white-backed ink pictures. The recovered drawing had three strokes with their original times and no audio position. The stylus, resting hand, and workbench import checks wait for the owner. [Full Mac run][stage3-full-run]
- The follow-up iPad test passed on Apple silicon, but its screenshot showed the header cutting into the active draft. The saved note was complete. The margin recorder now takes less vertical room while the largest text is being typed. The iPad walk checks the draft line's raw position against the bottom of the strip and the top of the keyboard. A full run after that change passed all five iPad walks on both Macs. I checked that both screenshots show the entire draft with the keyboard up. [Follow-up run][stage3-focused-run] · [Verification run][stage3-layout-run]

[stage3-phone-ink]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48445814904
[stage3-independent-review]: ../../reviews/2026-12-08/README.md#independent-review-of-the-ipad-page-repairs-10-december-2026
[stage3-position-run]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48464854451
[stage3-pen-cover-run]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48502246939
[stage3-independent-run]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48520137741
[stage3-full-run]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48525875829
[stage3-focused-run]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48543698093
[stage3-layout-run]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48548383644
