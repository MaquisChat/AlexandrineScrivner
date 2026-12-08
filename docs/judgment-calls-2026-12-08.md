# Judgment calls made while building, 8 December 2026

Everything below was decided without asking, because the instruction was to proceed as fast as possible. Each entry says what was decided, why, and what it costs if it was the wrong call. None of it is hard to change. The earlier record is `docs/judgment-calls-2026-11-24.md`.

## Most worth a look

1. **Video clips and the iPad stage are being built before the real microphone and camera.** Both run on stand-in hardware in the simulator, as the screens did. *Why:* your Mac was not connected, and neither stage depends on how the real audio turns out. *If wrong:* nothing is lost; the real camera plugs into the same places.
2. **A clip that ends without being asked now writes a line on the page.** This adds one kind of line to the session folder format. *Why:* the design says so, and a clip's own row sits far up the page where it began. *If wrong:* one line type to take back out.
3. **The screen is kept awake whenever a clip is recording**, not only while the page is hidden as the design said. *Why:* a phone propped up and filming has nobody touching it. *If wrong:* a clip started and forgotten keeps the screen lit and readable, and uses the battery, until the clip is ended.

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
- **Pausing in the middle of a clip does not end the clip.** The recorder then says "Paused · video without sound" and the camera view says "no sound". *Why:* the design says clips work while paused. *If wrong:* pausing could end the clip instead.
- **The checker now treats sound inside a clip that the page calls silent as a fault.** *Why:* it is the one fault here that records something you believed was off.

**How a clip ends**

- **"Leaving the screen" means the app going to the background.** Control Centre or a system alert does not end a clip. *Why:* a real camera keeps running through those. *If wrong:* a clip carries on under Control Centre.
- **Stop stops the audio at once**, and the session closes when the clip's file is in. *Why:* nothing more must be heard after you have confirmed Stop.
- **A clip that breaks but left something behind stays on the page**, marked as cut short; one that left nothing is taken off. Either way the page and a notice say so. An empty clip file is removed, because it holds nothing; no other file is ever deleted. *Why:* footage is never thrown away. *If wrong:* a clip that cannot play sits on the page until the session is deleted.
- **A clip cut off when the app is closed is kept**, with whatever length its file can still tell.
- **The line "Video clip ended" is drawn like the location lines, not in the recording red.** *Why:* the audio carried on.

**How it was checked**

- **The plan was written here and then attacked by two independent reviewers** before anything was built. They found no blockers and forty-three defects, which were repaired in the plan. An earlier attempt to have two planners draft it in parallel hit the account's usage limit and stopped the session for some hours; after that, writing was done in one place and the reviewing kept independent.
- **Both kinds of hosted Mac are asked for on every round**, an Intel one and an Apple-silicon one, because on some days one kind has no machine to give. A round limited to the walks being worked on takes a few minutes instead of half an hour.
- **A fault inside a photo or clip the app wrote now fails the automatic walkthrough.** Before, that report was for information only.
- **A throwaway branch called `ci-probe` is still on GitHub.** It was used once to see which hosted Macs exist; this session is not allowed to delete branches there. It can be deleted from the GitHub website and nothing depends on it.

*Left for later:*

- Whether a real clip can be read back after the app is closed in the middle of it can only be seen on a real phone.
- Reading every file through at Stop happens in one go; with real clips of hundreds of megabytes that will take seconds. To be moved out of the way before real clips exist.
- Playing a clip while the session is recording is allowed; whether that disturbs the session audio can only be heard on a real phone.
