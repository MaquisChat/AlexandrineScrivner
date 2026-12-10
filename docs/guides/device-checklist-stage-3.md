# Checklist for handwriting on the iPad

This is for you to run on the real iPad with your stylus. The app's recordings, photos and clips are still stand-ins at this stage (the red "Trial version" line says so), but the handwriting is real: what you write is what is saved.

Each step says what to do and what you should see. If something is different, write down which step and what happened; that is all that is needed. The first three steps matter most, because they are the ones no simulator can answer.

Hold the iPad on its side (landscape). Start a new session, use the page with times in the margin, and leave it recording.

1. **The stylus writes.** Tap the pen in the row of tools at the bottom. A white writing area appears at the foot of the page. Write a word with the stylus. The ink follows the tip without lagging behind it.
2. **A resting hand.** Write a line with the side of your hand resting on the screen, as you would on paper. Write down whether your hand left any marks, and whether the page jumped or scrolled while you wrote.
3. **A finger.** Draw a line with a fingertip in the writing area. It draws. Now slide on the “Recording started” line above the writing area. Your drawing stays as it was. When the page is longer than the screen, this slide scrolls it.
4. **Writing while recording.** Say a sentence aloud while you write a few words. Tap Done. The writing is on the page as a picture, with the time you began it in the margin.
5. **The area grows.** Tap the pen and write down to the bottom of the writing area. When you lift the stylus near the bottom, the area gets taller. The notes above it do not move.
6. **Across a pause.** While a block is open, tap Pause, write a word, tap Resume, write another. Tap Done. It is one block.
7. **A photo in between.** Write a word, take a photo, write another word, and tap Done. The page shows the first word, then the photo, then the second word in a separate block.
8. **A clip in between.** Write a word, start a clip, write beside the camera view, stop the clip, write again. Nothing you wrote is lost, and the camera view can be dragged without drawing a line.
9. **Erase.** Choose the eraser and run it across one stroke. That whole stroke goes. Erase everything in the block and tap Done: the block is gone from the page.
10. **Change a block.** Tap a block of handwriting already on the page. Its picture says "Being changed below", and the block opens in the writing area at the foot of the page. Add a word, tap Done. It is in the same place on the page, with the same time, and the new word is in it.
11. **Hide.** Start a new block with the pen and make a stroke, then tap Hide. The whole screen is black. Double-tap. Your writing is there and the pen is still chosen.
12. **Typing again.** Tap the keyboard in the row of tools. The keyboard comes up and typing works as before. The row of tools stays above the keyboard.
13. **Turn the iPad.** Tap the pen and write a word, then turn the iPad upright (portrait). The block you were writing closes and appears on the page. Photo, Video, Hide, Stop, Pause and the tools are still within reach. Write a word while upright and tap Done. Still upright, tap the block you wrote while the iPad was on its side. If the block is wider than the page, it opens smaller so you can write on it. Add a stroke, tap Done, then turn the iPad back on its side.
14. **The other layout.** Switch layout with the button at the top. The handwriting is on the page at the size you wrote it, or smaller if it needs to fit a narrower page.
15. **Close the app in the middle of a word.** Write a few strokes, then at once swipe the app away in the app switcher. Open the app again and open the session. The block comes back with every stroke that reached its drawing file. A stroke made just before closing may still have been waiting to save.
16. **Share, check and import.** If the recovered session shows Close, tap it to return to the list. If the session is still recording or paused and unfinished, tap Stop and confirm. Swipe left on the session in the list and tap Share. Open the zip on the Mac and ask Claude to run the session checker on the folder (`tools/mac-check-session.sh`). It should say `SESSION CHECK OK`. Open the pictures in the session's `ink` folder. They should be dark ink on white, even if the iPad was in dark appearance. Then import the folder into the research workbench and check that the ink pictures appear as photos and agree with the page.
17. **On the iPhone.** If Scrivner is installed on the iPhone, open it once to make its Sessions folder. In Files, copy the whole unzipped session folder into **On My iPhone → Scrivner → Sessions**. Return to Scrivner and open the copied session. The handwriting shows on the page as a picture. The iPhone offers typing only.
