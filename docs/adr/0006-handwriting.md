# 0006. Handwriting on the iPad

- **Status:** Accepted
- **Date:** 2026-12-08

## Context

The design asks for one page that takes typed notes, photos, video clips and handwriting, all placed on the session's audio (design spec, sections 5.2 and 6). Handwriting is for the iPad: its screen is large enough to write on, and the owner has a stylus for it. The stylus is not an Apple Pencil, and it has not been tried yet, so nothing here may depend on the iPad telling a stylus from a finger.

Handwriting differs from a typed note in three ways that had to be settled before any screen was built. It has no natural end: a person stops writing without saying so. It is made of strokes, each with its own moment, and a page of writing can take minutes. And it can be changed afterwards by erasing, which a recording of what happened should survive honestly.

This stage was built and checked in a simulated iPad on a hosted Mac, drawing with simulated fingers. What only a real iPad and the real stylus can show is listed at the end.

## Decision

1. **Handwriting is offered on an iPad only.** An iPhone shows handwriting that is already in a session, as a picture, and offers no way to write or change it.

2. **A tool is always in hand: typing, or one of three that write** (pen, highlighter, eraser). The four stand in a strip at the foot of the page. With typing, the page is as on the iPhone. With a writing tool, the note field makes way for a writing area at the foot of the page, and keys pressed on an attached keyboard type nothing until typing is chosen again. The iPad remembers the tool; the first time it is typing, and a session never opens with the eraser in hand.

3. **Any touch draws.** A finger writes, and so does a stylus the iPad takes for a finger. There is no "pencil only" setting until the owner's stylus has been tried, because such a setting would lock out a stylus the iPad does not recognise as a pencil. The rule is set in one place in the app.

4. **A finger in the writing area never moves the page; a finger anywhere else does.** This was proved first, before anything else was built on it.

5. **A block of handwriting begins with its first stroke.** Nothing is made, and no file name is used, until there is a stroke. The block's time on the page is the time that stroke began.

6. **The writing area grows as it fills.** It starts 240 points high and grows by 160 points whenever writing ends within 80 points of its bottom edge, never in the middle of a stroke, up to 1200 points. Once it is 1200 points high, writing within 80 points of its bottom edge closes the current block and opens a fresh area beneath it. Growing never moves the page under the hand.

7. **A block is closed by** Done, by choosing typing, by taking a photo or starting a clip (so that the page stays in the order things were made), by changing layout, by turning the iPad or otherwise changing the page's width, by Stop and by Close. **It is not closed by** Pause, Hide or the app leaving the screen, and there is no time-out: a person who stops to listen for five minutes and then carries on is still writing the same block.

8. **Every stroke has its own time and its own place on the audio.** The time is the stroke's own, as the drawing keeps it. Its place on the audio is worked out from that time. A stroke made while recording is paused has a time and no place on the audio. A block can therefore run across a pause, and the workbench can show which words were written while which sentence was being spoken.

9. **A block is two files with one number.** The picture (`ink/ink-0001.png`) is what people and the workbench look at. The drawing (`ink/ink-0001.drawing`) keeps the strokes so the block can be changed later. A number stays reserved for that notebook while the app runs, even after the notebook is closed and reopened. When the app is relaunched, it counts the blocks still saved.

10. **The picture is always dark ink on solid white**, at two pixels to the point, whatever the iPad's appearance. In dark appearance the page shows that same picture on a white card. It carries the block's time and the device that made it, and never a place: the session checker treats a place inside a handwriting picture as a fault.

11. **Handwriting is saved as it is made.** The first stroke and erasures are written immediately. The first pending edit starts a two-second deadline for later strokes. The files are written before the session's record lists the strokes. If a write fails, the app keeps the drawing open for another attempt.

12. **A block can be changed afterwards**, on an iPad, by tapping it. It opens in the writing area at the foot of the page; its picture stays where it is on the page and says that it is being changed below. A block that is wider than the page now is (one written with the iPad turned the other way) is shown smaller, whole, and written on at that size. It keeps its time and its place on the page even if its first stroke is erased. Added strokes carry their own times. The eraser removes whole strokes. Nothing records that a block was changed, and nothing records what was erased.

13. **A block that is emptied is removed, with both its files.** This is the one case in which the app deletes a file of a session it is keeping. The reason is that erased handwriting must not be shared or imported by accident.

14. **Hide covers handwriting like everything else**, and what was being written is saved first. Coming back, the block is still open with the same tool in hand.

15. **After the app has been closed in the middle of a block**, the block is on the page when the session is next opened, with every stroke that had reached its drawing file. The app rebuilds the picture if the first drawing reached disk before its picture or row. If the picture and the record disagree with the drawing, the drawing wins, the picture is drawn again, and the owner is told that some handwriting was brought back in line with what was saved. A recovered stroke keeps its time and has no place on the audio.

16. **On a wide window the page's buttons stand in a column at the left edge**: photo, video and, at the bottom, hide. This is what iPadOS calls a regular-width window: the iPad held either way, alone on the screen. In a narrow window (beside another app) the iPhone's arrangement is used, with the tools' strip added.

17. **A finished session stays finished.** Handwriting added to, or changed in, a session that has been stopped leaves it complete again once the block is closed.

## Consequences

- The session folder format already had handwriting blocks; this stage says what their stroke boxes mean (points on the block's own canvas, from its top-left corner) and adds nothing else.
- The workbench takes a handwriting picture as it takes a photo. Showing strokes against the audio is for a later version of the workbench; the times it needs are in `session.json` now.
- A block cannot be deleted except by erasing all of it.
- There is no undo. A shake or a three-finger swipe does nothing.
- One colour of ink and fixed widths. The drawing uses only what the first version of Apple's drawing format can hold, so that any later system can read it.

## Still to settle on the real iPad

- Whether the owner's stylus draws at all, and whether the iPad takes it for a pencil or a finger.
- Whether a hand resting on the screen leaves marks, and if so whether a "stylus only" setting is possible with this stylus.
- Whether writing keeps up with the stylus while the app is also recording.
