# Checklist for video clips on the iPhone

This is for you to run on the real iPhone once the real camera and microphone are in the app (the red "Trial version" line will be gone). Until then the app's clips are stand-ins and this checklist cannot be run.

Each step says what to do and what you should see. If something is different, write down which step and what happened; that is all that is needed.

Start a new session in the margin layout and leave it recording. After playing a clip, tap Done to return to the page.

1. **A clip while typing.** Type half a sentence. Tap Video. A small camera view appears over the page and shows what the camera sees; the Video button says "Stop clip"; the recorder says "Recording · with video". Carry on typing: the letters still arrive. Tap "Stop clip". The camera view goes, and a clip row appears on the page with its length.
2. **Move the camera view.** Start another clip. Drag the camera view about. It stays on the page: never over the buttons at the top, never under the keyboard. Stop the clip.
3. **A photo during a clip.** Start a clip, take a photo, stop the clip. Both are on the page. Play the clip: the picture does not freeze or jump at the moment of the photo.
4. **Pause during a clip.** Start a clip. Say a few words aloud. Tap Pause, say "this is off the record", tap Resume, say a few more words. Stop the clip. While paused, the page showed that the clip had no sound. Play the clip and check that the words spoken during the pause are absent.
5. **A clip made while paused.** Tap Pause. Start a clip, speak, then stop it. The camera view says "No sound" while the clip runs, and the finished row says "no sound". Play it to check that it is silent. Tap Resume.
6. **Hide.** Start a clip. Tap Hide. The whole screen is black; nothing of the camera view shows. Double-tap. The camera view is back and the clip is still recording. Stop it. Its length covers the time it was hidden.
7. **Leave the app.** Start a clip. Go to the Home Screen, wait ten seconds, come back. The clip has ended; the page says "Video clip ended: the app left the screen"; a notice at the top says the same; the Video button says "Video" again. The recorder still says Recording. Play the clip.
8. **Lock the phone.** Start a clip. Press the side button to lock the phone. Wait ten seconds and unlock. The page says "Video clip ended: the screen locked". The audio is still recording.
9. **The screen stays on only while filming.** Start a clip and leave the phone untouched for longer than its auto-lock time. The screen stays on. Stop the clip and leave it again. Now it dims and locks as usual, and the audio carries on. Unlock the phone and return to the session.
10. **Playing while recording.** With the session recording, tap an earlier clip and play it for a few seconds. When you listen to the session's audio in step 14, check for a gap across that moment.
11. **Record audio to check for glitches.** This is the one that matters most. Keep the session recording for two minutes of someone talking steadily. While they talk, start and stop two clips and take two photos. Listen to this stretch in step 14 and check for clicks, gaps or dips where the clips and photos were taken.
12. **Stop with a clip running.** Start a clip and tap Stop, then confirm. The session closes. In the list it does not say "Not finished".
13. **Close the app.** Start a new session and start a clip. Wait five seconds, then swipe the app away in the app switcher. Open the app again. The list says the session was still recording when the app was closed. Open the session and find the clip marked "ended by an interruption". Play it. If it will not play, write that down. Close the session to return to the list.
14. **Share, listen, check and import.** Share both sessions to the Mac. Listen to the first session's audio across the clip playback and the two-minute stretch from steps 10 and 11. Ask Claude to run the session checker (`tools/mac-check-session.sh`) on both folders. It should say `SESSION CHECK OK`. Import the folders into the research workbench and compare what arrives with each page. Each clip should be there with the right time and, if location was on, the right place.
