# Handoff, 9 December 2026

For the agent who takes this work over. The owner will come back afterwards to
run the checks on their own devices and to review the code. Read this page,
then `docs/reviews/2026-12-08/README.md`, then the design in
`docs/superpowers/specs/2026-11-23-field-notebook-recorder-design.md`.

## Takeover status, 10 December 2026

The handoff work is on `stage-3`. The full Mac workflow at `fca30de` passed
all eight iPhone and five iPad walks on Apple silicon and Intel.
The required checks of the saved session folders, photos, movies and
handwriting passed. The workflow also built the app for a device without
signing it. All 368 Core tests passed on Linux, and the checker passed the
worked example with media tags enabled. [Full Mac checks][full-mac]

I reviewed the iPhone and iPad screenshots from both kinds of Mac. They show
the complete large-text note in dark appearance, the open block with five
strokes after returning from Home, and an unlisted drawing restored to the
page. The phone shows saved handwriting in both layouts, the recovered clip,
and the lost-clip notice that remains readable after Stop. The Intel iPad
runner lost its connection on the first attempt and passed on a retry of
the same commit. [Full Mac checks][full-mac]

The focused follow-up passed the iPad typing test on Apple silicon, but its
screenshot showed part of the active draft behind the header. The complete
note was saved. The iPad recorder header now uses one line while typing at
the largest size in the margin layout. The test checks the actual text
line against the bottom of the strip, using the raw UIKit position because
the test tool's field frame can be clipped. Both Macs passed all five iPad
walks after this change, and I reviewed both screenshots with the keyboard
up. The whole draft is visible in both. [Follow-up with the clipped
draft][focused-mac] · [Full Mac checks after the layout change][layout-mac]

In that full run, both Macs built the app and passed the other seven iPhone
walks. In the Settings walk, Intel stayed on the list after the tool tapped
Settings, and Apple silicon stayed in Settings after the tool tapped Done.
The screenshots show both missed transitions. The walk now confirms each
screen change and can repeat a missed tap once. It still checks the location
setting, opens the session and deletes it at the end. [Full Mac checks after
the layout change][layout-mac] · [Latest Mac checks][current-mac]

The device checks below still need the owner's trial. The simulator evidence
leaves a few iPad cases open, including resizing a narrow split window while
writing and overlapping PencilKit callbacks near the height limit.
[Independent iPad review][pad-independent-review]

The [stage 2 plan][stage-2-plan] and [stage 3 plan][stage-3-plan] record the
results. The judgment calls, handwriting decision, device checklist and
README reflect the current app.

### Work and verification leading to the full run

The [Mac run before the checker change][latest-mac] finished at `9105d36`. Its logs and
screenshots were read through the Personal GitHub connection.

- All seven phone walks passed on both Macs, including the handwriting
  walk. In both jobs the media checker then flagged the recovered clip's
  length. On the Intel Mac the session listed 6.013 seconds, and the saved
  video track confirmed that length. The header still listed only 1.013
  seconds. There were five more pieces of video after that header.
- The iPad handwriting and recovery walks passed on both Macs. The page
  stability walk passed on Intel. On the other Mac, the test tool timed out
  trying to get a screen snapshot.
- The largest-text dark-mode walk failed on both Macs. Both failure
  screenshots show a note with letters missing from “Large text.” One log
  also shows the shortened note in the saved session.

The checker on a Mac now reads through all the saved pieces of an
interrupted clip. ExifTool still checks the other media tags. The
Linux checker still reads the header length. The 349 Core tests passed on
Linux, the app and tests passed the syntax check, and the checker passed on
the worked example with media tags enabled.

GitHub access was restored on 10 December. The [first hosted run of the
checker change][checker-mac] runs the two phone walks for clip recovery and
handwriting. On the Apple-silicon Mac, both walks and the required media
checks passed. The screenshots show the recovered clip at six seconds and
the saved handwriting in both layouts. The video itself lasts 6.008 seconds,
matching the session. Both walks passed on the Intel Mac too. The recovered
movie lasted 15.020 seconds, matching the session and the screenshot.
The Intel media check failed because the movie header's creation time
was about three seconds later than the time in the session and Apple's
creation-date tag. This is the slow-start timing finding in the video
review. The length check no longer reports a discrepancy. The screenshots
from both Macs were checked.

The handoff rerun repeated both phone walks. They passed on both Macs,
and I looked at the screenshots. Both media checks found the recovered
movie header's creation time late again, by about two seconds on Intel
and 34 seconds on Apple silicon. That remains a video review finding.
[Phone rerun][phone-rerun]

The old iPad dark-mode walk had saved a note with missing letters even
though the note field kept the keyboard until the pen was selected. The
walk now types into the note field directly and checks the whole draft
before sending Return separately. It checks the exact same note on the
page after taking up the pen. The Apple-silicon walk and folder checks
passed. Its screenshots show the complete draft and the saved note
beside the handwriting and photo, and the saved session has the full
text. On Intel, the draft already read “Laretx.” before Return. The
saved note matched that draft, so taking up the pen and saving the note
did not cause this failure. I looked at the Intel screenshots as well.
[Focused iPad run][pad-dark-mac]

The diagnostic run kept the same typing and checks. Intel's trace shows
that all eleven characters reached the note field, and the app wrote an
older, shorter draft over four of them before the edits finished. The
failure screenshots show the resulting partial note. The fix leaves the
field alone until it has handed over the edit, then reads the current
draft instead of a copy from the last redraw. The unchanged typing
sequence passed on both Macs with the fix. Intel's trace shows all eleven
characters in the field at Return with no rewrites. Its screenshots and
session file show the full saved note beside the handwriting and photo.
Both Macs passed the required folder and media checks.
[Fix verification][pad3-fix-mac]

The iPad walks now use positions to tell what is in view. Page drags
begin in a visible part of the chosen row, and the checks still ask
whether the controls can be reached. The typing trace was removed
after verification.
The largest draft is partly clipped by the header in some screenshots
while the keyboard is up. Check that in the full stage-3 review.

The [position-check run][pad-position-mac] passed all four iPad walks
and the required folder and media checks on Apple silicon. On Intel,
handwriting recovery and the largest-text dark-mode walk passed. I
looked at both sets of screenshots. In the dark-mode images the full
“Large text.” draft is visible and the saved note sits beside handwriting
and a photo.

Intel hit two earlier problems. The first walk tapped the pen, then
the test tool timed out while asking whether the writing area was
there. It had not reached the position checks. The longer walk failed
the black-screen check after the keyboard shortcut. Its failure image
shows only the little system window grip at the corner of the black
cover. Xcode then stalled after its extra simulator diagnostics timed
out, and the job hit its four-hour limit. GitHub kept the screenshots
and the log. The Intel folder checks did not run.

The repeat focuses on those two walks. The pen now lets the note field
give up its keyboard as the canvas takes its place. The black-screen
check allows the system overlay to fade and keeps the actual image if
it still fails. Xcode skips the extra diagnostic collection. The walks
still keep their screenshots and their own trace.

Both walks passed on both Macs in the [focused repeat][pad-followup-mac].
I looked at the screenshots and checked that the keyboard shortcut was
used on both machines. The pen opened the writing area, the page stayed
in place during three strokes, and the saved handwriting was readable
after Stop. Both Macs passed the required folder and media checks. The
two walks finished without splitting the longer one or caching room
between strokes. The short pen trace was removed after the repeat.

The video changes distinguish a clip cut off while audio was paused or
stopped from a recording that was cut off. If Stop had already been
pressed, reopening finishes the session, keeps any usable part of the
clip, and updates the folder name. If a clip fails while Stop is saving
it, the notebook stays open so the owner can read the notice. The
camera view and the plain page show when video has no sound. The
player has its own privacy cover when the app leaves the front.

Both dates inside a stand-in movie now match the time on the page,
including after recovery. The Mac checker reads the saved pieces of a
cut-off movie to measure its length, including one that was still saving
at Stop. Linux passed 361 Core tests and the checker passed the worked
example with media tags enabled. The next phone run checks the video
walks, including a deliberately lost clip at Stop, and reads the saved
files. The video checklist now puts the checks that need recording
before Stop, and the Mac guide names `stage-3`.

The [first phone run of the video changes][video-mac] passed the list,
whole session, clip and clip recovery walks on both Macs. I looked at
the screenshots from both. They show the complete “No sound” label,
the words “Video without sound” on the plain page, and the recovered
clip after the app was closed.

The lost-clip walk correctly left the stopped notebook open with its
notice on both Macs. The test failed because the simulator could still
find the sessions list behind the notebook. The screenshots show the
notice before Close and the list after Close. The test now checks the
visible notice and checks that Close returns to the list. A separate
read of the saved files confirmed both creation dates and checksums on
all seven movies on each Mac. The recovered video on Intel lasts 2.115
seconds, matching the page. Its header only describes the first 1.007
seconds. A hosted repeat checks the video files after the walks pass.

The [focused phone repeat][video-repeat-mac] passed clip recording,
clip recovery and the lost-clip notice on both Macs. I reviewed the
screenshots. The lost clip is off the page, its notice remains until
the owner closes the notebook, and the session is finished in the
list. The required checks of the session folders, photos and videos
passed. The player has its own cover in the app. The system's picture
of the player in the app switcher still needs a check on a device.

The old review claim that no Mac had read a saved clip is out of date.
Earlier runs on both Macs read the media and exposed the late movie date.
The stand-in stamps the time and place when Video is tapped. The questions
about stamping the real camera's first frame and switching location off
between the tap and that frame belong with the real camera work.

An independent reader challenged all eleven iPad page repairs. The
[review record][pad-independent-review] says what the code and earlier
screenshots show and what still needs evidence. In the [focused iPad
review run][pad-independent-mac], both Macs showed the Home Screen,
then the same five strokes still in the writing area with recording
under way. The upright edit stayed where it was after the new stroke
reached disk on both Macs. The simulator reported the wrong state for
the app while displaying Home. The walk now saves that screen and
checks the recording and the five strokes on return.

The broader stage-3 review found an occasional clipped draft with the
largest text. The app now keeps the draft or caret in sight while the
owner is typing on an iPad. Growing the handwriting area still leaves
the page in place.

The two-second wait for later strokes now begins with the first pending
change. The first stroke and erasures are written at once. A
failed write leaves the block open for a retry. Stop ends the audio
and any clip before waiting for the ink, and the notebook stays until
the drawing can be saved. Strokes that have reached only memory can be
lost if the app is forced to close during an ongoing storage failure.
Closing and reopening a notebook in the same run keeps its used ink
numbers reserved.

If a first drawing reached disk before its picture or row, reopening
recovers the block at the first stroke's time. The recovered strokes
keep their times and have no place on the audio. The full run recovered the
same three strokes on both Macs, and both saved an opaque picture with a
white background. [Full Mac checks][full-mac]

[full-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48525875829

[focused-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48543698093

[layout-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48548383644

[current-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/workflows/mac.yml?query=branch%3Astage-3

[stage-2-plan]: superpowers/plans/2026-12-08-stage-2-video-clips.md#execution-record

[stage-3-plan]: superpowers/plans/2026-12-08-stage-3-ipad-and-handwriting.md#execution-record

[pad-independent-review]: reviews/2026-12-08/README.md#independent-review-of-the-ipad-page-repairs-10-december-2026

[pad-independent-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48520137741

[video-repeat-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48514985973

[video-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48509188314

[pad-followup-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48502246939

[pad-position-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48464854451

[pad3-fix-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48460043754
[Diagnostic Mac run][pad3-input-mac]

[pad3-input-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48456465567

[phone-rerun]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48445814904

[pad-dark-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48450182059

[checker-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48440584690

[latest-mac]: https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48359251637

## The owner

- Not a programmer. Report in plain language, briefly, with no jargon.
- Refer to the owner as "they".
- Their devices: an iPhone 17 Pro and an iPad mini (6th generation) with an
  off-brand stylus, both on version 27; an M-series Mac. A free developer
  account. None of these has been connected to this work yet.

## Rules that must be kept

- The repository is public. No personal names, email addresses, team ids,
  device names or identifiers in any commit, file or log.
- Never commit audio, video or photos from test runs.
- Do not open a pull request and do not merge anything into `main` unless the
  owner asks. The owner wants to review the code first.
- Never push to `main`. Never force-push. Do not create throwaway branches on
  GitHub.
- If a permission is refused, do not work around it; say what is blocked.
- The workbench ("amanuensis", `MaquisChat/AlexandrineOxiana`) is read-only
  for this work unless the owner gives write access.
- Writing in the repository is plain English a non-programmer can follow. Look
  at the existing documents and comments and match them.

## What exists

| Part | Where | State |
|---|---|---|
| Design | `docs/superpowers/specs/` | Done |
| Plans, one per stage | `docs/superpowers/plans/` | Stages 2 and 3 include their execution records |
| Decisions | `docs/adr/`, `docs/judgment-calls-*.md` | Updated through the 10 December review |
| Session folder format, with a worked example | `format/` | Done |
| Logic with no screen or hardware (Swift package) | `Core/` | 368 tests pass on Linux |
| Session checker | `Core/` (`scrivner-check`), `tools/mac-check-session.sh` | Done |
| The app (SwiftUI, UIKit, PencilKit; project made by XcodeGen) | `App/` | Every screen exists; see below |
| Stage 0 test app | `spike/` | Written and compiled; never run on a device |
| Owner's guides | `docs/guides/` | Mac setup points to `stage-3`. The stage 2 and 3 device checklists were corrected and still need the owner's trials. |

**The microphone, the camera and location in the app are stand-ins.** The app
writes a silent recording, a drawn picture and a drawn clip, and stores no
place. Handwriting is real. The real hardware is to be wired in only after the
stage 0 trial has run on the owner's iPhone, because that trial decides how the
audio is built (design, section 7). There is no plan written for that stage yet.

## Branches

All work is on `stage-3`. It contains every earlier branch (`foundations`,
`checker`, `stage-1a`, `stage-1b`, `stage-2`). `main` has none of it.
`stage-0-spike` holds the test app. `ci-probe` is a leftover and can be
ignored; do not delete branches without asking the owner.

Work on `stage-3`, in small commits.

## How to check your work

There is no Mac here. Three levels of checking:

1. **Linux, at once.** `tools/dev/linux-swift.sh` installs Swift. Then
   `swift test --package-path Core`. The app cannot be compiled on Linux, but
   its files can be checked for syntax:
   `swiftc -frontend -parse App/Sources/*.swift App/UITests/*.swift`.
2. **A Mac hosted by GitHub, on every push** (the workflow "Mac checks",
   `.github/workflows/mac.yml`). It compiles the app and walks through it in an
   iPhone simulator ("phone" suite) and an iPad mini simulator ("pad" suite,
   the walks named `testPad…`). The walks are in `App/UITests/`.
3. **The owner's devices.** Not available to you.

Using the hosted Mac:

- A line `Walks: test5AClip testPad3LargestTextInTheDark` in the newest
  commit's message runs only those walks and skips the compile checks. With no
  such line, everything runs.
- A new push to a branch cancels that branch's run in progress. Wait for a run
  before pushing again.
- The workflow asks for Intel (`macos-15-intel`) and Apple silicon
  (`macos-latest`). Runner availability and walk times vary. A runner that
  loses its connection can be retried at the same commit.
- Downloads of saved files from a run may be blocked. Everything needed is
  printed into the job's log, including small screenshots.
  `tools/dev/mac-round.sh FULL_SHA` waits for a run and saves the logs;
  `python3 tools/dev/extract-shots.py LOG OUT_DIR` pulls the screenshots and
  screen descriptions out of a log. If `mac-round.sh` returns while a job is
  still going, ask directly:
  `gh api repos/MaquisChat/AlexandrineScrivner/actions/runs/<id>/jobs`, then
  `gh api repos/MaquisChat/AlexandrineScrivner/actions/jobs/<job>/logs`.
- Look at the screenshots yourself. Several past faults were visible only
  there.
- The test tool's "can be tapped" answer has been true for a row scrolled off
  the screen. To ask whether something is on screen, compare positions.
- In the simulator the app writes a trace file (`App/Sources/Trace.swift`);
  the script prints it into the log when a walk fails.

## An earlier full Mac run (commit dd748a4)

These were the results before the fixes recorded above.

- **iPad suite:** `testPad0AStrokeDoesNotMoveThePage`, `testPad1WritingByHand`
  and `testPad2ClosedWhileWriting` passed (349 s, 573 s, 274 s). That is the
  first time the eleven page repairs and these walks have run, and they are
  much quicker than the review feared.
  `testPad3LargestTextInTheDark` failed at
  `App/UITests/PadWalkthroughTests.swift:1059`: "the typed note is on the
  page". With the largest text, in the dark appearance, the note typed before
  taking the pen was not found within a minute. Not yet looked into: it may be
  the walk (the note is off screen and is not reported) or the app (the note
  was not kept). The log has the screenshots.
- **Phone suite:** failed without a verdict. The walk step never reported an
  end after 49 minutes and GitHub no longer has the log. Run it again; if it
  repeats, run the walks in two or three groups with `Walks:` lines to find
  the one that hangs. The phone walks last passed singly on `stage-2`
  (`test5AClip` at 3acd604); `test7InkOnThePhone` has never run.

## The work, in order

This is the original takeover list. The results above and the linked plans
record how each item was resolved and which checks still need a device.

1. **Get a verdict on the phone suite** and make `test7InkOnThePhone` pass.
2. **`testPad3LargestTextInTheDark`:** find the cause and correct it.
3. **The iPad walks:** the open points in the review (split `testPad1` in
   three; remember the measured room between strokes; skip the wait when the
   writing area is already there) are now less pressing, since the walks fit.
   Do them only if the walks prove unreliable. Do replace "can be tapped" with
   positions wherever it is used to mean "on screen".
4. **Video clips: the open findings** listed in
   `docs/reviews/2026-12-08/README.md` (24 open, plus nine that no second
   reader challenged; challenge those before acting on them). The largest:
   - A clip cut off while the microphone was paused or stopped is reported as
     an interrupted recording, and a stopped session comes back as "Paused".
     The correction was decided: a marker for a clip that ended by itself,
     separate from the one for cut-off audio, in
     `Core/Sources/ScrivnerCore/SessionController.swift`, with its own
     sentences in the app. Write the Core tests first.
   - A clip that fails or is lost at Stop is never reported
     (`App/Sources/SessionView.swift`).
   - "no sound" is cut short in the small camera view, and in the plain layout
     it is the only place the words appear (`App/Sources/CameraTile.swift`).
   - The owner's stage 2 checklist has steps in an order that cannot be
     followed; `docs/guides/mac-setup.md` names the wrong branch.
5. **An independent check of the eleven iPad page repairs**
   (`ipad-page-findings.json` and `ipad-page-repairs.json` in the review
   folder). Have a reader who did not write them try to show each is wrong.
6. **A review of the whole of `stage-3`** against its plan and
   `docs/adr/0006-handwriting.md`, then correct what stands.
7. **One clean run of everything** with no `Walks:` line.
8. **Records:** the execution record in the stage 2 and stage 3 plans, a
   "How it was checked" section, the judgment calls brought up to date, the
   owner's checklists for stages 2 and 3 read once more against the app as it
   now is, and the README.
9. **Update this page** with what you did, what you left and why.

## Leave for the owner

- **A decision:** on the iPad the writing area grows past the foot of the
  screen and the page does not follow. The design says growing never moves the
  page under the hand. The other choice is to follow after a pause in writing.
  Do not change this; the owner has been asked.
- **The stage 0 trial** on the iPhone and the stylus trial on the iPad
  (`docs/spike/test-protocol.md`, `docs/guides/mac-setup.md`).
- **The real microphone, camera and location.** If time allows, you may write
  the plan for this stage so it is ready, marked as waiting on the trial's
  results. Do not build it on guesses.
- **The device checklists** in `docs/guides/`.
- **The importer in the workbench** (design, section 9;
  `docs/compatibility/`). Only with the owner's say and write access there.
- **Merging into `main`.**

## When you finish

Tell the owner, in plain language: what now passes on the hosted Mac, what you
changed, what you chose not to do and why, and anything that looked wrong but
that you could not settle. They will then install the app and review the code.
