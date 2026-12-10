# Where the work stood when it was paused, 8 December 2026

Work was paused at the owner's request. This page says what is on which
branch, what a Mac has checked, what nobody has checked, and what comes next.
The six files beside it are the reviewers' findings in full.

## Branches

- **stage-2** (video clips), head 3acd604. The clip walk passed on the hosted
  Mac at this commit, and the checker read one photo and five clips the app
  wrote. A run of every walk has not been done: every commit so far limited
  the run to chosen walks.
- **stage-3** (handwriting on the iPad). Contains stage-2 at 3acd604, the
  eleven repairs to the iPad page, the new iPad walks and the phone ink walk.
  The Core tests pass (349). The last Mac run that was read was at 637383c:
  the proof walk drew three strokes, the page stayed still, and the ink
  picture and session file were right; its one failure was in the walk
  itself and is corrected here. The commit that adds this page starts a full
  Mac run of both suites; nobody has read it yet.

## Not yet checked by anyone

- The eleven iPad page repairs (ipad-page-repairs.json reports them done;
  the two independent checks did not run, and no Mac has run them).
- The new iPad walks (testPad1 to testPad3) and test7InkOnThePhone have
  never run on a Mac.
- Nine findings of the video-clips review were never challenged by a second
  reader (listed below).

## Open findings: video clips (review read commit 3e3eb68)

- **blocker** — No Mac round has passed on this branch: the head commit fails the clip walk, and the checker has never read a clip the app wrote. `docs/superpowers/plans/2026-12-08-stage-2-video-clips.md:305`. Status: partly dealt with: the clip walk has now passed and the checker has read five clips the app wrote; a run of every walk is still owed.
- **should-fix** — A clip cut off while the microphone was paused or stopped is reported as a recording that was cut off, and a stopped session comes back as 'Paused'. `Core/Sources/ScrivnerCore/SessionController.swift:214`. Status: open.
- **should-fix** — The camera view still lands on the line being typed when a clip starts on a nearly empty page; the third run will fail the same check. `App/Sources/CameraTile.swift:73`. Status: dealt with since: the line being written now stops short of the camera view, and the clip walk passed on a Mac.
- **should-fix** — A clip that fails or is lost at Stop is never reported: the screen closes with the notice still unread. `App/Sources/SessionView.swift:96`. Status: open.
- **should-fix** — In the small camera view the words 'no sound' are cut off, and in the plain layout that badge is the only visible place they appear. `App/Sources/CameraTile.swift:42`. Status: open.
- **should-fix** — The plan shows every step as not done and has no execution record. `docs/superpowers/plans/2026-12-08-stage-2-video-clips.md:94`. Status: open.
- **should-fix** — The owner's checklist puts steps after the points where the session is no longer recording, including the test it calls the most important. `docs/guides/device-checklist-stage-2.md:17`. Status: open.
- **should-fix** — On the iPhone with the keyboard up, the camera view's 'no sound' is cut off to 'no...', and in the plain layout nothing else on screen says the clip is silent. `App/Sources/CameraTile.swift:42`. Status: open.
- **should-fix** — The Mac guide tells the owner to use branch stage-1b, which has no video clips, while its section 10 says clips work. `docs/guides/mac-setup.md:45`. Status: open.
- **should-fix** — test5AClip still fails at HEAD: the tile starts over the line being typed (run 3, line 582), and no corner can be clear with this tile size. `App/Sources/CameraTile.swift:84`. Status: dealt with since: the same change; the clip walk passed on a Mac.
- **should-fix** — No run of this branch has reached the checker, the other five walks, the device compile or the second Mac: every commit carries a Walks: line. `.github/workflows/mac.yml:38`. Status: partly dealt with: the checker has now read clips the app wrote; a run of every walk, the compile for a device and the second kind of Mac are still owed.
- **should-fix** — Left-the-app check: the bound fails a correct app once the simulator is about twice as slow to report leaving, and stops proving anything when the Video press itself is slow. `App/UITests/WalkthroughTests.swift:689`. Status: open.
- **should-fix** — test1 asserts a button label that exists for about three seconds; in run 2 it was read with under 0.4 s to spare. `App/UITests/WalkthroughTests.swift:313`. Status: open.
- **should-fix** — The drag checks pass if the tile never moves, and no walk drags in the plain layout. `App/UITests/WalkthroughTests.swift:588`. Status: open.
- **should-fix** — Plain layout with the keyboard up: the tile cannot be moved up or down (the writing area is reported with almost no height). `App/Sources/PlainLayout.swift:148`. Status: open.
- **should-fix** — Paused under a clip: the small tile's badge is cut to "0:16 · no…", the plain layout draws only "Paused", and the walk reads accessibility text, not what is on screen. `App/Sources/CameraTile.swift:42`. Status: open.
- **should-fix** — startSessionInTheMarginLayout switches away from the margin layout when the session takes more than 30 s to appear. `App/UITests/WalkthroughTests.swift:158`. Status: open.
- **minor** — Stop pressed while a clip is running, then the app closed before the camera answers: the session stays 'Not finished', nothing repairs it, and the checker's advice does not work. `Core/Sources/ScrivnerCore/SessionController.swift:466`. Status: open.
- **minor** — Title changed while a clip is in flight, then the app is closed: the folder keeps the old title for good. `Core/Sources/ScrivnerCore/SessionController.swift:267`. Status: open.
- **minor** — When the camera gives no file length, a late answer makes the clip longer than it was. `Core/Sources/ScrivnerCore/SessionController.swift:353`. Status: open.
- **minor** — testNoticesAboutClipsAreSentences cannot fail on what its name claims. `Core/Tests/ScrivnerCoreTests/SessionClipTests.swift:545`. Status: open.
- **minor** — A camera that is finishing by itself is reported as failed, mid-write, if Stop, the Video button or leaving the app arrives in that moment. `App/Sources/SessionModel.swift:234`. Status: open.
- **minor** — The format README promises a clip-ended line for every clip that ended unasked; the code writes none in three cases, and 'interruption' is never explained. `format/README.md:53`. Status: open.
- **minor** — The checklist and the judgment calls quote words the plain layout never shows. `docs/guides/device-checklist-stage-2.md:9`. Status: open.
- **minor** — The judgment calls file states a round time the runs contradict and leaves out decisions made after it was written. `docs/judgment-calls-2026-12-08.md:39`. Status: open.
- **minor** — The plan's requirement numbers V1 to V43 point to a list that is not in the repository. `docs/superpowers/plans/2026-12-08-stage-2-video-clips.md:58`. Status: open.
- **minor** — The trace file is never cleared, so on a second run on the same simulator the watcher uses up its three samples on old lines and the printed trace mixes runs. `tools/mac-walkthrough.sh:78`. Status: open.
- **minor** — test6 kills the app a fixed 4 s after "on disk", and "on disk" is true for a header-only file. `App/UITests/WalkthroughTests.swift:734`. Status: open.

### Never challenged

- **should-fix** — Stop with a clip running: if the clip then breaks, the session closes and the owner is never told. `App/Sources/SessionView.swift:96`.
- **should-fix** — A clip open in the player is shown in the app switcher; the black shade sits underneath the player. `App/Sources/ClipPlayer.swift:43`.
- **should-fix** — The seam gives the camera two different times for one clip: the tap goes inside the file, the first frame goes on the page. `Core/Sources/ScrivnerCore/Hardware.swift:79`.
- **should-fix** — No Mac run has yet looked inside a clip the app wrote, and a slow first start may fail that check when one does. `tools/mac-walkthrough.sh:217`.
- **minor** — The hang watcher is left running if the script is interrupted. `tools/mac-walkthrough.sh:138`.
- **minor** — A clip that ends unasked with no file length is given the time until the camera answered, not the time until it ended. `Core/Sources/ScrivnerCore/SessionController.swift:353`.
- **minor** — A clip can carry a place although its row comes after 'Location off', if location is switched off between the tap and the camera's first frame. `Core/Sources/ScrivnerCore/SessionController.swift:315`.
- **minor** — After the app is closed with only a clip running, the app says the session 'was still recording' although the audio was paused or stopped. `App/Sources/AppModel.swift:89`.
- **minor** — The extra time asked for when the app leaves the screen has no expiry handler. `App/Sources/SessionModel.swift:272`.

## Open findings: the iPad walks (read before the walks were joined)

All four say the walks are too slow for the hosted Intel Mac. Done so far:
the iPad suite is allowed 90 minutes a walk and the job four hours. Still
open: split testPad1WritingByHand in three, remember the measured room
between strokes instead of measuring again, and skip the wait when the
writing area is already there.

- testPad1WritingByHand cannot finish inside its 15 minutes on the Intel Mac. `App/UITests/PadWalkthroughTests.swift:546`.
- Every stroke now costs 16 requests to the app, 11 of them only to measure; this slows testPad0 too, which has not yet passed. `App/UITests/PadWalkthroughTests.swift:149`.
- The 900-second allowance and the 60-minute job cannot hold the iPad suite on the Intel Mac. `tools/mac-walkthrough.sh:214`.
- testPad1WritingByHand needs far longer than the 15 minutes each walk is allowed; testPad2 is at or over it, and the iPad job will pass its 60-minute limit. `tools/mac-walkthrough.sh:214`.

## The iPad page findings and the fixes of 8 December

- ipad-page-findings.json: eleven findings, all repaired in code, unchecked
  as said above.
- fixes-of-8-december.json: four findings, all four applied.

## Observations made while reading the Mac runs

- The test tool's "can be tapped" answer was true for a row scrolled off the
  top of the screen. The new walks still use it to mean "is on screen" in
  places; those should compare positions instead.
- The writing area grows downwards past the foot of the screen and the page
  does not follow. The design says growing never moves the page under the
  hand; whether to follow after a pause in writing is the owner's decision.
- The clip walk once failed at "starting a clip leaves the keyboard where it
  was" and passed at the next run with no change to the app. The record
  added since shows the simulator's keyboard service once taking the keyboard
  away after the app returned to the front. Likely the cause; not proven.

## Next, in order

1. Read the full Mac run of stage-3.
2. Make the iPad walks fit the Mac (the three open points above).
3. Video clips: the open should-fix findings, then a run of every walk, then
   the plan's execution record.
4. An independent check of the eleven repairs.
5. A review of stage-3, "How it was checked", the plan records.
6. Tidying: old working copies, the leftover ci-probe branch.
7. What needs the owner's Mac and devices: the first install, the device
   checklists, and the import into the workbench.

## Independent review of the iPad page repairs, 10 December 2026

A reader who had not written the repairs compared all eleven findings with
what the app and the hosted walks do. The numbers follow
`docs/reviews/2026-12-08/ipad-page-findings.json` in order.

| Findings | Evidence and limits |
|---|---|
| 1 and 3. Leaving the app and the widths used for its picture | The width check only closes a block while the app is active. It checks the width again on return. The new Home and return check starts with five strokes in an open block and uses the existing photo to close it afterwards. |
| 2, 6 and 11. Rebuilding the page when the window changes | Both window arrangements keep the chosen page in the same place. A change to the measured width closes the old block. The hosted walks turn the iPad and view both layouts. Actual resizing beside another app with a block open still needs a check. An independent reader also found that a text-size change delivered with a width change could reset the width measurement. That combination has no simulator result. |
| 4. Growing the canvas and returning to its usual size | The canvas updates its content size when its bounds change or an older block is fitted to the page. The upright edit shows the block whole and accepts a new stroke. Growth near the far edge of an enlarged, fitted block still needs a check. |
| 5. Scrolling alongside tall handwriting | The plain page leaves a strip at the right of the writing area. The existing walk shows scrolling from a note in the margin layout. It does not measure a drag up that right strip while a block fills the screen. |
| 7. The rail beside the keyboard | The largest-text dark-mode screenshots show the top and bottom rail controls above the keyboard. |
| 8. The words “Being changed below” on a small block | The label has its own width. It is readable in the upright editing screenshots. A very small block next to media at the largest text size still needs a check. |
| 9. A row moves when the edit is saved | The app holds the earlier row frame while the block is open. The new upright edit check waits until the added stroke is written before measuring the row and the writing area again. |
| 10. A full area is cleared while a new stroke is under way | The app waits for the tool to lift before closing a full block. The Core tests check the height limit. The timing of overlapping PencilKit callbacks with the owner's stylus still needs a device check. |
