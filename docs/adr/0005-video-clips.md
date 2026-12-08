# 0005. How a video clip begins and ends

- **Status:** Accepted
- **Date:** 2026-12-08

## Context

The design asks for video clips in the middle of a session: one tap starts a clip, a small camera view floats over the page, typing carries on, and the session's audio never stops (design spec, sections 5.1, 5.5 and 5.6). It also says that anything which stops without the owner asking must be visible on the page.

A camera is slow compared with a tap. It takes a moment to begin, it finishes its file some time after it is told to stop, and it can stop by itself: when the app leaves the screen, when the phone locks, when the storage fills, or when it simply fails. The rules for all of that had to be settled once, in the part of the app that does not depend on the camera, so that the real camera cannot get them wrong later.

This stage was built with a stand-in camera, because the real one waits for the device tests. The rules below are the same either way.

## Decision

1. **A clip is asked for, then answered.** At the tap the app hands the camera where to write the clip, the moment and place to write inside it, and whether it may have sound. The camera says when it has begun, and later answers exactly once: the clip ended, or it failed. The answer may come late; a second answer is ignored. Photos already work this way.

2. **The clip is on the page while it records**, at the moment it began, and its row says it is recording.

3. **One clip at a time.**

4. **A clip's sound is decided when it starts.** It has sound only if the audio was being recorded at that moment. A clip made while recording is paused is silent, its row says "no sound", and its file has no sound track; the session checker treats a sound track in such a clip as a fault. Pausing in the middle of a clip does not end the clip: the screen says "video without sound" for as long as the audio is paused, and the real microphone must feed the clip nothing during that time.

5. **A clip that ends without being asked leaves a line on the page where it ended**, and the owner is told when they are next looking: "Video clip ended: the app left the screen", "the screen locked", or "an interruption". The clip is not started again. This adds one kind of line, `clip-ended`, to the session folder format. A clip the owner ended, or that ended with the session, needs no line.

6. **Leaving the screen means the app going to the background.** Pulling down Control Centre, or a system alert, does not end a clip.

7. **Stop stops the audio at once.** If a clip is recording, it is marked as ended by Stop there and then, and the session is made complete as soon as the camera has finished the clip's file. Nothing more is heard after the owner has confirmed Stop.

8. **A clip that breaks is never thrown away.** If the camera left anything on disk, the clip stays on the page, marked as cut short, and the owner is told it may not play. If it left nothing, or only an empty file, the clip is taken off the page, the empty file is removed, the page says "Video clip not saved", and the owner is told.

9. **A clip cut off by the app being closed is kept** if its file holds anything, with the length its file can still tell. The session is complete as it stands when the app next opens, as for audio.

10. **"Finished" means no clip is still recording**, as well as no audio and a checksum for every file. This is one rule, asked in one place by the app, the list of sessions and the checker.

11. **The session's folder is never renamed while a clip is being written into it.**

12. **A finished session stays finished.** A clip made on a stopped session, with or without a photo taken during it, leaves the session complete again once the clip's file is in.

13. **The screen is kept awake while a clip records, and only then.** The design says "while covered"; a phone propped up and filming has nobody touching it either.

## Consequences

- The real camera (stage 1c) plugs into the same four calls. It reports its first frame as the clip's beginning, and works out why a clip ended (background, lock) from what the system tells it.
- The format has one more marker type. The workbench does not read `session.json` yet, so nothing there changes; when it does, `clip-ended` tells it where a clip stopped unasked.
- The checker now looks at whether a clip has a sound track, and the automatic walkthrough fails if anything inside a photo or clip the app wrote disagrees with `session.json`.
- A clip that cannot play can sit on the page until the session is deleted. That is the price of never throwing footage away.
- There is no limit on a clip's length. A clip started and forgotten can fill the phone's storage, which would end the audio recording too. A storage warning while a clip records is on the list for the real camera.
- Still to settle on a real phone: that a real clip's file is readable after the app is closed in the middle of it; that playing a clip while recording does not disturb the session audio; what the phone does when it locks during a clip.
