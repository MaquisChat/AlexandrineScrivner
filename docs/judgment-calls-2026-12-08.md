# Judgment calls made while building, 8 December 2026

Everything below was decided without asking, because the instruction was to proceed as fast as possible. Each entry says what was decided, why, and what it costs if it was the wrong call. None of it is hard to change. The earlier record is `docs/judgment-calls-2026-11-24.md`.

## Most worth a look

1. **Video clips and the iPad stage are being built before the real microphone and camera.** Both run on stand-in hardware in the simulator, as the screens did. *Why:* your Mac was not connected, and neither stage depends on how the real audio turns out. *If wrong:* nothing is lost; the real camera plugs into the same places.
2. **A clip that ends without being asked now writes a line on the page.** This adds one kind of line to the session folder format. *Why:* the design says so, and a clip's own row sits far up the page where it began. *If wrong:* one line type to take back out.
3. **The screen is kept awake whenever a clip is recording**, not only while the page is hidden as the design said. *Why:* a phone propped up and filming has nobody touching it. *If wrong:* a clip started and forgotten keeps the screen lit and readable, and uses the battery, until the clip is ended.
4. **On the iPad, any touch writes: a finger, or a stylus the iPad takes for a finger.** There is no "pencil only" setting yet. *Why:* your stylus has not been tried, and such a setting would lock out a stylus the iPad does not recognise as a pencil. *If wrong:* a resting hand may leave marks; the iPad checklist asks you to look for exactly that, and the rule is set in one place.
5. **With a pen in hand, keys pressed on an attached keyboard type nothing** until typing is chosen again. *Why:* a stray key press should not pull the page out from under the hand. *If wrong:* a key press could switch to typing by itself; say which you want.
6. **A block of handwriting that is erased completely is removed, with its files.** It is the one case where the app deletes a file of a session it is keeping. *Why:* erased handwriting must not be shared or imported by accident. *If wrong:* the files could be kept and only the line on the page removed.
7. **A block of handwriting is changed at the foot of the page, not where it sits.** Tapping it opens it in the writing area, and its picture says "Being changed below". *Why:* one writing area that never moves is what was proved not to fight with scrolling. *If wrong:* it could open in place, which needs its own proof.

## Video clips (branch `stage-2`)

**What a clip is**

- **The camera is a stand-in.** It writes a small real video file that says "Stand-in video", and the floating view says "Stand-in camera". The red trial line now names clips. *If wrong:* removed with the other stand-ins when the real camera goes in.
- **One clip at a time.** *Why:* one camera. *If wrong:* nothing to change until there is a second camera.
- **No captions, rear camera only, no controls on the camera view.** *Why:* the format has no caption, and the design gives flip and zoom only to the photo view. *If wrong:* added later.
- **No limit on a clip's length.** *Why:* the design sets none. *If wrong:* a forgotten clip can fill the phone's storage and end the audio recording with it. A storage warning while a clip records is on the list for the real camera.
- **Tapping a finished clip plays it**, in the system's own player; it does not start by itself. *Why:* both mockups draw a play button on a clip. *If wrong:* one file to remove.
- **Two quick taps on Video start one clip; they do not start and end one.** A second tap within a second of the first is taken to be the same tap.

**Sound**

- **A clip's sound is decided when it starts.** A clip made while recording is paused is silent and says so. *Why:* the format has one value per clip. *If wrong:* the format would need to say when a clip's sound stopped.
- **Pausing in the middle of a clip does not end the clip.** The margin recorder says “Paused · video without sound”. The plain page says “Video without sound”, and the camera view puts “No sound” on its own line. *Why:* the design says clips work while paused. *If wrong:* pausing could end the clip instead.
- **The checker now treats sound inside a clip that the page calls silent as a fault.** *Why:* it is the one fault here that records something you believed was off.

**How a clip ends**

- **"Leaving the screen" means the app going to the background.** Control Centre or a system alert does not end a clip. *Why:* a real camera keeps running through those. *If wrong:* a clip carries on under Control Centre.
- **Stop stops the audio at once.** The notebook normally closes once its files are ready. If a clip failed during Stop, it stays open with the notice. *Why:* nothing more must be heard after you have confirmed Stop, and a failure matters to the person who just filmed it.
- **A clip that breaks but left something behind stays on the page**, marked as cut short. If it left nothing, the app removes its row and any empty file. The app shows a notice either way. *Why:* footage is kept even when it may not play. *If wrong:* a clip that cannot play sits on the page until the session is deleted.
- **A clip cut off when the app is closed is kept**, with whatever length its file can still tell.
- **The line “Video clip ended” is drawn like the location lines.** When only a clip was cut off, the page keeps the audio's previous Paused or Stopped state.

**How it was checked**

- **The plan was written here and then attacked by two independent reviewers** before anything was built. They found no blockers and forty-three defects, which were repaired in the plan. An earlier attempt to have two planners draft it in parallel hit the account's usage limit and stopped the session for some hours; after that, writing was done in one place and the reviewing kept independent.
- **Both kinds of hosted Mac are asked for on every round**, an Intel one and an Apple-silicon one, because on some days one kind has no machine to give. Limiting a round to the walks being worked on leaves out unrelated walks. The focused iPad repeat took about 25 minutes on Apple silicon and 42 minutes on Intel. [iPad repeat](https://github.com/MaquisChat/AlexandrineScrivner/actions/runs/48502246939)
- **A fault inside a photo or clip the app wrote now fails the automatic walkthrough.** Before, that report was for information only.
- **A throwaway branch called `ci-probe` is still on GitHub.** It was used once to see which hosted Macs exist; this session is not allowed to delete branches there. It can be deleted from the GitHub website and nothing depends on it.

*Left for later:*

- Whether a real clip can be read back after the app is closed in the middle of it can only be seen on a real phone.
- Reading every file through at Stop happens in one go; with real clips of hundreds of megabytes that will take seconds. To be moved out of the way before real clips exist.
- Playing a clip while the session is recording is allowed; whether that disturbs the session audio can only be heard on a real phone.

## iPad and handwriting (branch `stage-3`)

The full reasoning is in `docs/adr/0006-handwriting.md`. What you would try on the real iPad is in `docs/guides/device-checklist-stage-3.md`.

**The iPad's page**

- **The iPad may be held either way; the iPhone stays upright.** The approved picture is of the iPad on its side, so that is the one the automatic walk photographs. *If wrong:* one setting.
- **The buttons stand down the left edge whenever the window is what iPadOS calls wide**, which is the iPad alone on the screen, held either way. Beside another app the iPhone's arrangement is used. The plan said "about 700 points wide"; the system's own word for it was used instead, because it leaves the iPhone's screens exactly as they were. *If wrong:* one line.
- **Handwriting is offered on an iPad only.** An iPhone shows handwriting already in a session as a picture and has no tools.
- **The four tools are the mockup's**: pen, highlighter, eraser and typing, in a strip of the app's own at the foot of the page. One colour of ink, fixed widths, no colour picker, ruler, lasso or undo. *Why:* the mockup shows these four, and the drawing is kept to what the first version of Apple's drawing format holds so that any later system can read it. *If wrong:* tools are added.
- **A session opens with the tool last used on that iPad**, typing the first time, and never the eraser.
- **With a writing tool in hand, keys pressed on an attached keyboard type nothing** until typing is chosen. *If wrong:* a key press could switch to typing by itself. This one is worth your saying which you want.
- **The session list shows no count of handwriting blocks.**

**Writing**

- **Any touch draws: a finger, or a stylus the iPad takes for a finger.** There is no "pencil only" setting. *Why:* your stylus has not been tried, and such a setting would lock out a stylus the iPad does not recognise as a pencil. The rule is set in one place. *If wrong:* a resting hand may leave marks; the checklist asks you to look for that.
- **A block begins with its first stroke, and its time is when that stroke began.** The writing area starts 240 points high and grows by 160 when writing ends near its bottom, up to 1200. Then a new block is begun beneath.
- **Growing never scrolls the page.** *Why:* a page that moves under the hand spoils the next stroke. *If wrong:* you scroll by hand to reach the new room; it could follow instead.
- **A block is closed by** Done, by choosing typing, by a photo or a clip, by changing layout, by turning the iPad, by Stop and by Close. **Not by** Pause, Hide or leaving the app, and there is no time-out. *Why:* a photo or clip made in the middle must sit between what was written before and after; a pause in writing is not an end.
- **Turning the iPad closes the block being written.** *Why:* the writing area changes width, and a block keeps the width it was written at. *If wrong:* the block could stay open and be shown smaller, as a block being changed is.
- **The eraser removes whole strokes.**
- **There is no undo.**

**What is kept**

- **Every stroke has its own time, and its own place on the audio** when it was made while recording. A stroke made during a pause has a time and no place on the audio.
- **A block is a picture and the drawing itself**, with one number. The picture is always dark ink on solid white, whatever the iPad's appearance, and carries no place.
- **A block that is emptied is removed, with both its files.** This is the one case where the app deletes a file of a session it is keeping. *Why:* erased handwriting must not be shared or imported by accident. *If wrong:* the files could be kept and only the row removed.
- **Nothing records that a block was changed, or what was erased.** Added strokes carry their own times. *If wrong:* the format would need a line for it.
- **A changed block keeps its time and its place on the page**, even if its first stroke is erased.
- **A block number stays reserved until the app is closed**, even if its block was erased and the notebook was closed and reopened. After relaunch, the app starts with the files and rows still present. *Why:* the session format has no counter.
- **The first stroke and erasures save immediately.** The first pending ordinary edit starts the two-second wait, and later edits share it. If a write fails, the drawing stays open for retry. Stop ends audio and video before waiting for the drawing.

**Changing a block**

- **A block is changed in the writing area at the foot of the page**, not where it sits. Its picture stays in place and says "Being changed below". *Why:* one writing area that never moves is what was proved not to fight with scrolling; a second canvas in the middle of the page was not. *If wrong:* it could open in place.
- **A block wider than the page is shown smaller, whole**, and written on at that size.
- **A full writing area does not close a block that is being changed.** It closes only a new one.

**After the app is closed in the middle of writing**

- **The block is on the page when the session is next opened**, with every stroke that had reached its files. This includes a first drawing saved before its picture and page row. If the picture or the record disagrees with the drawing, the drawing wins and you are told. A recovered stroke keeps its time and has no place on the audio.

**In the plain layout**

- **A block sits in the flow of the page at the size it was written, like a paragraph**, with no time shown; photos made straight after it sit beside it as they do beside a note.

**The wording**

- **“This phone” became “this device”** wherever the app might be on an iPad. Session metadata uses the hardware model, system version and app version.

*Left for later, because only the real iPad and stylus can answer:*

- Whether your stylus draws at all, and whether the iPad takes it for a pencil or a finger.
- Whether a resting hand leaves marks, and so whether a "stylus only" setting is wanted and possible.
- Whether writing keeps up with the stylus while the app is also recording.
