import UIKit
import XCTest

/// Drives the app the way a person would, with stand-in hardware, and photographs each screen.
///
/// The walks on an iPhone, run in name order. The third clears the sessions that were there; the
/// sessions left at the end are copied out of the simulator by tools/mac-walkthrough.sh and given
/// to the session checker.
/// The simulator on a hosted Mac is slow, so waits are generous and typed lines are short.
final class WalkthroughTests: Walk {
    // MARK: - Helpers for the last walk

    /// The row of the list whose words contain these, wherever it is in the list. The list only
    /// builds the rows that are in view, so it is moved up a few times if the row is not found.
    private func sessionRow(saying words: String) -> XCUIElement {
        let rows = app.buttons.matching(identifier: "session-row")
            .matching(NSPredicate(format: "label CONTAINS %@", words))
        if !rows.firstMatch.waitForExistence(timeout: 15) {
            for _ in 0..<3 {
                if rows.firstMatch.exists || anything(saying: words).exists { break }
                app.swipeUp()
            }
        }
        // However the system has grouped the row's words: the row itself, or the words inside it.
        return rows.firstMatch.exists ? rows.firstMatch : anything(saying: words)
    }

    /// True if anything has opened over the page: an editor, a player, the session's details, or
    /// anything to write by hand with.
    private var somethingHasOpened: Bool {
        element("writing-area").exists || button("tool-pen").exists || button("ink-done").exists
            || button("save-note").exists || element("clip-player").exists || button("details-save").exists
    }

    /// An iPhone shows handwriting and offers nothing to write or change it with: the block is on
    /// the page, there is no pen and no writing area, and tapping the block opens nothing.
    private func handwritingIsShownAndNoMore(in layout: String, picture: String) {
        let ink = all("ink-row", startingWith: "Handwriting made at").firstMatch
        if !ink.waitForExistence(timeout: 30) || !ink.isHittable {
            // The page builds its rows as they come into view, and opens at its foot: look further up it.
            app.swipeDown()
        }
        XCTAssertTrue(ink.waitForExistence(timeout: 30), "the handwriting is on the page in the \(layout)")
        XCTAssertFalse(button("tool-pen").exists, "an iPhone offers no pen (\(layout))")
        XCTAssertFalse(element("writing-area").exists, "an iPhone has no writing area (\(layout))")
        shot(picture)
        if ink.exists && ink.isHittable {
            ink.tap()
            XCTAssertFalse(eventually(within: 4) { somethingHasOpened },
                           "tapping handwriting on an iPhone opens nothing (\(layout))")
            XCTAssertTrue(button("close").exists && button("close").isHittable,
                          "after the tap the session's page is still what is showing (\(layout))")
        } else if ink.exists {
            XCTFail("the handwriting is on the page in the \(layout), but not where a finger can reach it")
            describeScreen("ink-on-the-phone-out-of-reach")
        }
    }

    // MARK: - The walks

    /// Wait for the sheet to reach its destination before using any controls on the next screen.
    /// A simulator can miss a tap while changing screens. Retry once if the same control is still there.
    private func changeSettingsScreen(tapping control: XCUIElement, until arrived: () -> Bool) -> Bool {
        for _ in 0..<2 {
            if arrived() { return true }
            guard eventually(within: 30, { control.exists && control.isHittable }) else { break }
            control.tap()
            if eventually(within: 8, arrived) { return true }
        }
        return eventually(within: 45, arrived)
    }

    /// The list when empty, settings, and a session started with location off; then deleting it.
    func test1ListSettingsAndDeleting() {
        // This walk's camera stops by itself two seconds into a clip, to show what the owner is told.
        app.launchArguments = ["-uiTesting", "-resetSessions", "-uiTestingClipBreaks"]
        launch()
        XCTAssertTrue(app.staticTexts["No sessions yet"].exists)
        XCTAssertTrue(element("trial-banner").exists, "the list says this version records nothing real")
        shot("empty-list")

        let done = button("settings-done")
        guard changeSettingsScreen(tapping: button("settings"), until: { done.exists && done.isHittable }) else {
            XCTFail("Settings did not open")
            return
        }
        let toggle = app.switches["location-default"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 60))
        XCTAssertEqual(toggle.value as? String, "1", "location should be on when the app is first installed")
        if toggle.switches.firstMatch.exists {
            toggle.switches.firstMatch.tap()
        } else {
            toggle.tap()
        }
        XCTAssertEqual(toggle.value as? String, "0")
        shot("settings")
        let newSession = button("new-session")
        guard changeSettingsScreen(tapping: done, until: { !done.exists && newSession.isHittable }) else {
            XCTFail("Settings did not close")
            return
        }

        startSession()
        XCTAssertEqual(recorderState, "recording")
        XCTAssertTrue(element("trial-banner").exists, "the session says this version records nothing real")
        XCTAssertEqual(words(element("location-state")), "Location off")
        XCTAssertTrue(marker("Recording started").waitForExistence(timeout: 60))
        XCTAssertTrue(marker("Location off").exists, "a session started with location off says so on its page")
        XCTAssertTrue(noteFieldTakesKeyboard(), "a new session opens ready to be typed into")
        shot("untitled-session")
        write("A short session.")

        // A clip whose camera fails: the tile goes, the button is "Record video" again, and both the
        // page and a notice say what happened.
        press(button("video"), "video")
        XCTAssertTrue(marker("Video clip ended: an interruption").waitForExistence(timeout: 60))
        XCTAssertTrue(eventually { !self.element("camera-tile").exists && self.words(self.button("video")) == "Record video" },
                      "a clip that stops by itself must not go on looking as if it records")
        XCTAssertTrue(eventually { self.words(self.element("notice")).contains("stopped because of a problem") })
        XCTAssertTrue(clipRows(saying: "ended by an interruption").firstMatch.exists, "what was recorded is kept")
        shot("clip-that-broke")
        press(button("dismiss-notice"), "dismiss-notice")
        stopSession()

        let row = button("session-row")
        XCTAssertTrue(row.waitForExistence(timeout: 60))
        XCTAssertFalse(anything(saying: "Not finished").exists)
        XCTAssertTrue(anything(saying: "Not shared yet").exists)
        shot("list-with-a-session")
        row.swipeLeft()
        XCTAssertTrue(button("delete").waitForExistence(timeout: 60))
        press(button("delete"), "delete")
        let confirm = button("confirm-delete")
        XCTAssertTrue(confirm.waitForExistence(timeout: 60), "nothing is deleted without being asked")
        XCTAssertTrue(row.exists)
        press(confirm, "the confirmation")
        XCTAssertTrue(app.staticTexts["No sessions yet"].waitForExistence(timeout: 60))
    }

    /// The app is closed mid-recording and opened again: the session is put right at once, the
    /// list says so, and the session can be read, added to and stopped.
    func test2ComingBackAfterBeingClosed() {
        launch()
        startSession()
        write("Typed before closing.")
        app.terminate()                                                          // swiped away mid-recording
        app.launchArguments = ["-uiTesting"]
        launch()

        let notice = element("launch-notice")
        XCTAssertTrue(notice.waitForExistence(timeout: 60), "the list says what was put right")
        XCTAssertTrue(words(notice).contains("was still recording when the app was last closed"))
        XCTAssertTrue(button("session-row").waitForExistence(timeout: 60))
        XCTAssertFalse(anything(saying: "Not finished").exists, "the session is complete without being opened")
        XCTAssertTrue(anything(saying: "Not shared yet").exists)
        shot("list-after-being-closed")
        press(button("dismiss-launch-notice"), "dismiss-launch-notice")
        XCTAssertFalse(element("launch-notice").exists)

        press(button("session-row"), "session-row")
        XCTAssertTrue(marker("Interrupted (the app was closed unexpectedly)").waitForExistence(timeout: 60))
        XCTAssertTrue(note("Typed before closing").exists)
        XCTAssertEqual(recorderState, "paused")
        shot("recovered-session")

        // It can be carried on with, and stopped properly this time.
        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(marker("Resumed").waitForExistence(timeout: 60))
        XCTAssertEqual(recorderState, "recording")
        write("Typed after coming back.")
        stopSession()
        XCTAssertFalse(anything(saying: "Not finished").exists)
    }

    /// A whole session: notes, editing, photos, location, pause and resume, both layouts, hiding, and stop.
    func test3AWholeSession() {
        app.launchArguments = ["-uiTesting", "-resetSessions", "-uiTestingLocation"]
        launch()
        startSession()
        XCTAssertEqual(recorderState, "recording")
        XCTAssertEqual(words(element("location-state")), "Location on")

        // Two notes typed straight off, Return between them, without touching the screen.
        let field = element("note-field")
        XCTAssertTrue(field.waitForExistence(timeout: 60))
        expectKeyboard("a new session opens ready to be typed into")
        app.typeText("Stall since 2009.\nPrices by hand.\n")
        XCTAssertTrue(note("Prices by hand").waitForExistence(timeout: 60))
        XCTAssertEqual(all("note", startingWith: "Stall since 2009").count, 1, "each note is on the page once")
        XCTAssertEqual(all("note", startingWith: "Prices by hand").count, 1)

        // The same words twice are two notes.
        app.typeText("Yes.\nYes.\n")
        XCTAssertTrue(eventually { all("note", startingWith: "Yes.").count == 2 }, "a repeated note is kept, not dropped")
        XCTAssertEqual(all("note", startingWith: "Yes.").count, 2, "and it is on the page once, not twice")
        describeScreen("four-notes")

        // An older note is changed: it opens with the cursor at its end, keeps its place, and is
        // marked as edited.
        press(note("Prices by hand"), "Prices by hand")
        let editor = element("note-editor")
        XCTAssertTrue(editor.waitForExistence(timeout: 60))
        if !takesKeyboard("note-editor") {
            XCTFail("a note opened for changing is ready to be typed into")
            press(editor, "note-editor")
        }
        app.typeText(" Always.")
        shot("editing-a-note")
        press(button("save-note"), "save-note")
        let changed = note("Prices by hand. Always.")
        XCTAssertTrue(changed.waitForExistence(timeout: 60), "the change did not reach the page, at the end of the note")
        XCTAssertTrue(words(changed).contains("edited"), "a changed note says it was edited")

        // And one is deleted, after being asked.
        press(note("Yes."), "Yes.")
        XCTAssertTrue(button("delete-note").waitForExistence(timeout: 60))
        press(button("delete-note"), "delete-note")
        let confirmDelete = button("confirm-delete-note")
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 60), "no note is deleted without being asked")
        press(confirmDelete, "confirm-delete-note")
        XCTAssertTrue(element("recorder-state").waitForExistence(timeout: 60))
        XCTAssertTrue(eventually { all("note", startingWith: "Yes.").count == 1 }, "the deleted note is gone and the other stays")

        // Title and participants.
        press(element("session-title"), "session-title")
        let title = app.textFields["title-field"]
        XCTAssertTrue(title.waitForExistence(timeout: 60))
        press(title, "title-field")
        title.typeText("Market stall holders, second visit")
        let who = app.textFields["participants-field"]
        press(who, "participants-field")
        who.typeText("P-014")
        press(button("details-save"), "details-save")
        XCTAssertTrue(element("recorder-state").waitForExistence(timeout: 60))
        XCTAssertTrue(words(element("session-title")).contains("Market stall"))
        XCTAssertTrue(words(element("session-title")).contains("P-014"))

        // A photo with location on; then location off, which asks first, and a photo without.
        press(button("photo"), "photo")
        XCTAssertTrue(element("photo-row").waitForExistence(timeout: 60))
        press(element("location-state"), "location-state")
        let turnOff = app.alerts.buttons["Turn off"].firstMatch
        XCTAssertTrue(turnOff.waitForExistence(timeout: 60), "location is not switched without being asked")
        XCTAssertEqual(words(element("location-state")), "Location on")
        press(turnOff, "Turn off")
        XCTAssertTrue(marker("Location off").waitForExistence(timeout: 60))
        XCTAssertEqual(words(element("location-state")), "Location off")
        press(button("photo"), "photo")

        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(marker("Paused").waitForExistence(timeout: 60))
        XCTAssertEqual(recorderState, "paused")
        write("Off the record.")
        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(marker("Resumed").waitForExistence(timeout: 60))
        XCTAssertEqual(recorderState, "recording")
        XCTAssertFalse(element("notice").exists, "nothing went wrong along the way")
        XCTAssertTrue(noteFieldTakesKeyboard(), "the keyboard stays up when a line is added to a page longer than the screen")
        shot("margin-layout")

        // The same page, drawn the other way, with the keyboard carried over.
        press(button("layout-switch"), "layout-switch")
        XCTAssertTrue(words(element("layout-switch")).hasPrefix("Layout: plain page"))
        XCTAssertTrue(note("Off the record").waitForExistence(timeout: 60))
        XCTAssertEqual(recorderState, "recording")
        XCTAssertEqual(words(element("location-state")), "Location off", "the plain layout says whether location is on")
        expectKeyboard("switching layout while writing keeps the keyboard")
        shot("plain-layout")

        // Hide while half way through a note.
        app.typeText("Half a thought")
        XCTAssertTrue(button("hide").isHittable, "Hide can be reached while writing")
        shot("plain-layout-writing")
        press(button("hide"), "hide")
        let cover = element("cover")
        if cover.waitForExistence(timeout: 60) {
            XCTAssertFalse(note("Off the record").exists, "nothing of the page can be read out")
            XCTAssertTrue(screenIsEntirelyBlack(), "nothing of the page can be seen")
            shot("hidden")
            cover.tap()                                                          // a single tap does nothing
            XCTAssertTrue(cover.exists)
            cover.doubleTap()
        } else {
            XCTFail("Hide did not cover the page")
        }
        XCTAssertTrue(button("hide").waitForExistence(timeout: 60))
        XCTAssertFalse(element("cover").exists)
        XCTAssertTrue(eventually { typedSoFar == "Half a thought" }, "the half-typed note is still there")
        expectKeyboard("coming back from the cover carries on where the writing was")
        app.typeText(", finished.")
        XCTAssertTrue(eventually { typedSoFar == "Half a thought, finished." }, "typing carries on after the cover: \(typedSoFar)")

        // The same from an attached keyboard: Command-Shift-B hides, and brings the page back.
        app.typeKey("b", modifierFlags: [.command, .shift])
        if cover.waitForExistence(timeout: 60) {
            XCTAssertTrue(screenIsEntirelyBlack())
            app.typeKey("b", modifierFlags: [.command, .shift])
            XCTAssertTrue(button("hide").waitForExistence(timeout: 60))
            XCTAssertFalse(element("cover").exists, "the shortcut brings the page back")
        } else {
            XCTFail("Command-Shift-B did not hide the page")
        }

        // Paused, seen on the plain layout.
        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(marker("Paused").waitForExistence(timeout: 60))
        XCTAssertEqual(recorderState, "paused")
        shot("plain-layout-paused")
        press(button("pause-resume"), "pause-resume")
        XCTAssertEqual(recorderState, "recording")

        // One short clip, so that the next walk reads a session with a clip in it.
        press(button("video"), "video")
        XCTAssertTrue(clipHasRun(2), "the clip did not start")
        press(button("video"), "video")
        XCTAssertTrue(eventually { self.clipRows(saying: "Video clip made").count == 1 }, "the clip did not finish")

        // Stopped from the plain layout. The layout stays as chosen.
        stopSession()
        XCTAssertTrue(button("session-row").waitForExistence(timeout: 60))
        XCTAssertTrue(anything(saying: "Market stall").exists)
        XCTAssertTrue(anything(saying: "Not shared yet").exists)
        shot("list-after-a-whole-session")
    }

    /// The session the last walk left, read again in the dark appearance with the phone's text
    /// size at its very largest, in both layouts. The layout chosen in the last walk is still the
    /// one shown. It only looks: the session is left exactly as it was, for the checker.
    func test4LargestTextInTheDark() {
        app.launchArguments = ["-uiTesting", "-uiTestingDark",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch()
        let row = button("session-row")
        XCTAssertTrue(row.waitForExistence(timeout: 60))
        shot("largest-text-list")
        press(row, "the session in the list")
        XCTAssertTrue(button("pause-resume").waitForExistence(timeout: 60))
        XCTAssertTrue(words(element("layout-switch")).hasPrefix("Layout: plain page"), "the layout is remembered between launches")
        XCTAssertEqual(recorderState, "stopped")
        for control in ["photo", "video", "hide", "pause-resume", "layout-switch", "close", "location-state"] {
            XCTAssertTrue(button(control).isHittable, "\(control) is pushed off the screen in the plain layout")
        }
        XCTAssertTrue(clipRows(saying: "Video clip made").firstMatch.waitForExistence(timeout: 60), "the clip is on the page")
        shot("largest-text-plain")

        press(button("layout-switch"), "layout-switch")
        XCTAssertTrue(words(element("layout-switch")).hasPrefix("Layout: times in the margin"))
        XCTAssertEqual(recorderState, "stopped")
        for control in ["photo", "video", "hide", "pause-resume", "layout-switch", "close", "location-state", "session-title"] {
            XCTAssertTrue(button(control).isHittable, "\(control) is pushed off the screen in the margin layout")
        }
        shot("largest-text-margin")

        press(button("close"), "close")
        XCTAssertTrue(button("new-session").waitForExistence(timeout: 60))
    }

    /// Video clips: one made while typing, with the tile dragged, the layout switched and the
    /// screen hidden; one across a pause, with a photo; one made while paused; one that ends when
    /// the app is left; and one still running when the session is stopped. Launched without a
    /// reset, so the session it leaves joins the earlier walk's for the checker.
    func test5AClip() {
        app.launchArguments = ["-uiTesting", "-uiTestingLocation"]
        launch()
        startSessionInTheMarginLayout()
        XCTAssertTrue(words(element("trial-banner")).contains("video clips"), "the trial line names clips")
        expectKeyboard("a new session opens ready to be typed into")
        app.typeText("Before the clip")
        XCTAssertTrue(eventually { self.typedSoFar == "Before the clip" })

        XCTAssertTrue(noteFieldTakesKeyboard(), "the keyboard is still up once the first words are typed")

        // Two quick taps start one clip; they do not start and end one.
        button("video").doubleTap()
        XCTAssertTrue(eventually { self.words(self.button("video")) == "Stop clip" }, "the clip did not start")
        XCTAssertTrue(element("camera-tile").waitForExistence(timeout: 60))
        XCTAssertEqual(recorderState, "recording")
        XCTAssertTrue(recorderWords.contains("with video"), recorderWords)
        XCTAssertTrue(clipRows(saying: "Video clip recording").firstMatch.waitForExistence(timeout: 60))
        XCTAssertEqual(button("video").value as? String, "screen kept awake")
        XCTAssertTrue(noteFieldTakesKeyboard(), "starting a clip leaves the keyboard where it was")
        app.typeText(" and during")
        XCTAssertTrue(eventually { self.typedSoFar == "Before the clip and during" }, "typing carries on under the tile: \(typedSoFar)")

        // Where the tile starts: inside the page, above the keyboard, over no control and not over the line being typed.
        XCTAssertTrue(tileIsClear(of: ["video", "photo", "hide", "pause-resume", "stop", "session-title", "note-field"]),
                      "the tile at \(frame("camera-tile")) lies over a control or the line being written")
        XCTAssertLessThanOrEqual(frame("camera-tile").maxY, keyboardTop + 1)
        shot("clip-recording-margin")

        // Drag toward the left of the header so the tile must move even if it starts at the top.
        let marginStart = frame("camera-tile")
        let marginGrip = element("camera-tile").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let headerLeft = button("session-title").coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
        marginGrip.press(forDuration: 0.4, thenDragTo: headerLeft)
        XCTAssertLessThan(frame("camera-tile").midX, marginStart.midX - 40, "dragging moves the tile across the margin page")
        XCTAssertGreaterThanOrEqual(frame("camera-tile").minY, frame("session-title").maxY - 1)
        element("camera-tile").press(forDuration: 0.4, thenDragTo: button("photo"))
        XCTAssertLessThanOrEqual(frame("camera-tile").maxY, min(keyboardTop, frame("photo").minY) + 1)
        XCTAssertTrue(tileIsClear(of: ["video", "photo", "hide", "pause-resume", "stop", "session-title"]))
        XCTAssertTrue(noteFieldTakesKeyboard(), "dragging the tile leaves the keyboard where it was")
        XCTAssertEqual(typedSoFar, "Before the clip and during")

        // The other layout: the clip, the tile and the button carry on.
        press(button("layout-switch"), "layout-switch")
        XCTAssertTrue(eventually { self.words(self.element("layout-switch")).hasPrefix("Layout: plain page") })
        XCTAssertTrue(element("camera-tile").waitForExistence(timeout: 60))
        XCTAssertEqual(words(button("video")), "Stop clip")
        XCTAssertTrue(clipRows(saying: "Video clip recording").firstMatch.waitForExistence(timeout: 60))
        XCTAssertTrue(noteFieldTakesKeyboard(), "the keyboard stays up in the plain layout")
        let plainTile = element("camera-tile")
        let centre = CGVector(dx: 0.5, dy: 0.5)
        plainTile.coordinate(withNormalizedOffset: centre)
            .press(forDuration: 0.4, thenDragTo: button("layout-switch").coordinate(withNormalizedOffset: centre))
        let plainTop = frame("camera-tile")
        XCTAssertGreaterThanOrEqual(plainTop.minY, frame("location-state").maxY - 1)
        plainTile.coordinate(withNormalizedOffset: centre)
            .press(forDuration: 0.4, thenDragTo: button("photo").coordinate(withNormalizedOffset: centre))
        XCTAssertGreaterThan(frame("camera-tile").midY, plainTop.midY + 8, "the tile can move down the plain page while the keyboard is up")
        XCTAssertTrue(tileIsClear(of: ["video", "photo", "hide", "pause-resume", "stop", "layout-switch"]),
                      "the tile at \(frame("camera-tile")) lies over a control in the plain layout")
        XCTAssertLessThanOrEqual(frame("camera-tile").maxY, min(keyboardTop, frame("video").minY) + 1)
        shot("clip-recording-plain")

        // Hidden: nothing of the clip shows, and it carries on.
        press(button("hide"), "hide")
        let cover = element("cover")
        if cover.waitForExistence(timeout: 60) {
            XCTAssertTrue(screenIsEntirelyBlack(), "nothing of the page or the tile can be seen")
            XCTAssertFalse(element("camera-tile").exists, "the tile is not read out while hidden")
            shot("hidden-during-a-clip")
            cover.doubleTap()
        } else {
            XCTFail("Hide did not cover the page")
        }
        XCTAssertTrue(element("camera-tile").waitForExistence(timeout: 60), "the clip is still recording after the cover")

        // Two quick taps end it, once.
        button("video").doubleTap()
        XCTAssertTrue(eventually { !self.element("camera-tile").exists && self.words(self.button("video")) == "Record video" },
                      "the clip did not end")
        let first = clipRows(saying: "Video clip made").firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 60))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "clip-row").count, 1, "one clip, not two")
        XCTAssertFalse(words(first).contains("no sound")); XCTAssertFalse(words(first).contains("ended"))
        XCTAssertNotNil(lengthInSeconds(first), "a finished clip says how long it is")
        XCTAssertFalse(element("notice").exists, "nothing went wrong")
        XCTAssertNotEqual(button("video").value as? String, "screen kept awake", "the screen may dim again once the clip has ended")
        XCTAssertEqual(typedSoFar, "Before the clip and during", "ending a clip leaves the note being typed alone")
        shot("clip-finished-plain")
        press(button("layout-switch"), "layout-switch")
        XCTAssertTrue(eventually { self.words(self.element("layout-switch")).hasPrefix("Layout: times in the margin") })
        XCTAssertTrue(clipRows(saying: "Video clip made").firstMatch.waitForExistence(timeout: 60))
        shot("clip-finished-margin")

        // A second clip, with a pause in the middle and a photo: while recording is paused the screen says the clip has no sound.
        press(button("video"), "video")
        XCTAssertTrue(clipHasRun(1), "the second clip did not start")
        XCTAssertTrue(recorderWords.contains("with video"), recorderWords)
        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(eventually { self.recorderWords.contains("video without sound") }, "paused under a clip: \(recorderWords)")
        XCTAssertTrue(words(element("camera-tile")).contains("no sound"))
        XCTAssertEqual(recorderState, "paused")
        shot("clip-while-paused")
        press(button("layout-switch"), "layout-switch")
        let silentStatus = app.staticTexts["video-without-sound"]
        XCTAssertTrue(silentStatus.waitForExistence(timeout: 60), "the plain page visibly says the clip has no sound")
        XCTAssertEqual(words(silentStatus), "Video without sound")
        let statusFrame = frame("video-without-sound")
        XCTAssertTrue(!statusFrame.isEmpty && app.frame.contains(statusFrame) && statusFrame.maxY <= keyboardTop + 1,
                      "the words about sound are on screen above the keyboard")
        XCTAssertTrue(tileIsClear(of: ["video-without-sound"]), "the words about sound are clear of the camera tile")
        shot("clip-while-paused-plain")
        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(eventually { self.recorderWords.contains("with video") }, recorderWords)
        XCTAssertTrue(eventually { !silentStatus.exists }, "the words about silence go when sound returns")
        press(button("layout-switch"), "layout-switch")
        XCTAssertTrue(eventually { self.words(self.element("layout-switch")).hasPrefix("Layout: times in the margin") })
        press(button("photo"), "photo")
        XCTAssertTrue(element("photo-row").waitForExistence(timeout: 60))
        XCTAssertTrue(element("camera-tile").exists, "a photo does not end the clip")
        press(button("video"), "video")
        XCTAssertTrue(eventually { !self.element("camera-tile").exists }, "the second clip did not end")

        // A clip made while recording is paused has no sound, and its row says so.
        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(eventually { self.recorderState == "paused" })
        press(button("video"), "video")
        XCTAssertTrue(clipHasRun(2), "the paused clip did not start")
        XCTAssertTrue(recorderWords.contains("video without sound"), recorderWords)
        press(button("video"), "video")
        let silent = clipRows(saying: "no sound").firstMatch
        XCTAssertTrue(silent.waitForExistence(timeout: 60), "a clip made while paused says it has no sound")
        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(eventually { self.recorderState == "recording" })

        // Tapping a finished clip plays it.
        press(silent, "the clip with no sound")
        if element("clip-player").waitForExistence(timeout: 60) {
            shot("clip-playing")
            press(button("clip-player-done"), "clip-player-done")
        } else {
            XCTFail("tapping a finished clip did not open the player")
        }
        XCTAssertTrue(button("video").waitForExistence(timeout: 60))

        // The app is left in the middle of a clip: the clip ends there, the page says so, and it is not started again.
        press(button("video"), "video")
        XCTAssertTrue(clipHasRun(2), "the clip did not start")
        let sampledAt = ProcessInfo.processInfo.systemUptime
        let lengthBeforeLeaving = clipSeconds
        XCUIDevice.shared.press(.home)
        let timeToLeave = ProcessInfo.processInfo.systemUptime - sampledAt
        // On a slow simulator the callback for leaving can arrive well after the Home press.
        // Stay away longer than that allowance so an end on return would still fail the check.
        Thread.sleep(forTimeInterval: 40)
        app.activate()
        XCTAssertTrue(marker("Video clip ended: the app left the screen").waitForExistence(timeout: 90), "the page says why the clip ended")
        XCTAssertTrue(eventually { self.words(self.element("notice")).contains("left the screen") }, "and the owner is told")
        XCTAssertEqual(words(button("video")), "Record video"); XCTAssertFalse(element("camera-tile").exists)
        XCTAssertNotEqual(button("video").value as? String, "screen kept awake")
        XCTAssertEqual(recorderState, "recording", "the audio carried on")
        let left = clipRows(saying: "ended when the app left the screen").firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 60))
        if let length = lengthInSeconds(left), let lengthBeforeLeaving {
            // A second for the rounded display, plus time for the simulator's callback.
            let longestItCanBe = Double(lengthBeforeLeaving) + timeToLeave + 21
            XCTAssertLessThanOrEqual(Double(length), longestItCanBe,
                                     "the clip ended when the app was left, not when it came back")
        } else {
            XCTFail("the clip shows a length both before leaving and after it ends")
        }
        shot("clip-ended-by-leaving")
        press(button("dismiss-notice"), "dismiss-notice")

        // Stop with a clip running: the clip is ended, and the session is complete.
        press(button("video"), "video")
        XCTAssertTrue(clipHasRun(2), "the last clip did not start")
        stopSession()
        XCTAssertTrue(anything(saying: "5 clips").waitForExistence(timeout: 60), "five clips, each on the page once")
        XCTAssertFalse(anything(saying: "Not finished").exists, "a session stopped with a clip running is complete")
        XCTAssertNotEqual(button("new-session").value as? String, "screen kept awake", "the screen is not left awake behind a closed session")
        shot("list-after-clips")
    }

    /// The app is closed in the middle of a clip. What the camera had written is kept, the session
    /// is complete as it stands, and it is left for the checker. Runs without a reset.
    func test6ClosedDuringAClip() {
        app.launchArguments = ["-uiTesting"]
        launch()
        startSessionInTheMarginLayout()
        write("Before it closed.")
        press(button("video"), "video")
        XCTAssertTrue(clipHasRun(3), "the clip did not start")
        // Wait for video that can be read, not merely for the file's header to appear.
        XCTAssertTrue(eventually(within: 120) {
                          let tile = self.element("camera-tile")
                          return tile.exists && (tile.value as? String) == "on disk"
                      },
                      "two minutes into the clip there was still no video that could be read")
        app.terminate()                                                          // swiped away mid-clip
        launch()

        XCTAssertTrue(element("launch-notice").waitForExistence(timeout: 60), "the list says what was put right")
        XCTAssertFalse(anything(saying: "Not finished").exists, "the session is complete without being opened")
        shot("list-after-being-closed-mid-clip")
        press(button("dismiss-launch-notice"), "dismiss-launch-notice")
        press(button("session-row"), "the newest session")
        XCTAssertTrue(marker("Interrupted (the app was closed unexpectedly)").waitForExistence(timeout: 90))
        let cut = clipRows(saying: "ended by an interruption").firstMatch
        XCTAssertTrue(cut.waitForExistence(timeout: 60), "the clip that was cut off is on the page")
        if let length = lengthInSeconds(cut) {
            XCTAssertGreaterThan(length, 0, "what the camera had written could be read back")
        } else {
            XCTFail("the cut-off clip has no length: its file could not be read back")
        }
        shot("recovered-with-a-clip")
        press(button("close"), "close")
        XCTAssertTrue(button("new-session").waitForExistence(timeout: 60))
    }

    /// A session with handwriting in it, as an iPhone shows it. The app makes the session itself
    /// when it is launched this way (in the simulator only): finished, titled "Seeded handwriting",
    /// with one block of handwriting between two notes. An iPhone shows the block in both layouts
    /// and offers nothing to write or change it with. Runs without a reset, so the seeded
    /// session joins the others for the checker.
    func test7InkOnThePhone() {
        app.launchArguments = ["-uiTesting", "-uiTestingSeedInk"]
        launch()
        let row = sessionRow(saying: "Seeded handwriting")
        guard row.waitForExistence(timeout: 60) else {
            XCTFail("the list has no session called \"Seeded handwriting\"")
            describeScreen("no-seeded-session")
            shot("no-seeded-session")
            return
        }
        shot("list-with-the-seeded-session")
        row.tap()
        guard button("close").waitForExistence(timeout: 90) else {
            XCTFail("the seeded session did not open as a finished session, with Close")
            describeScreen("seeded-session-not-open")
            shot("seeded-session-not-open")
            return
        }
        XCTAssertFalse(button("stop").exists, "a finished session shows Close and not Stop")

        // The layout it opens in, whichever was used last; then the other.
        let opensInTheMargin = words(element("layout-switch")).hasPrefix("Layout: times in the margin")
        handwritingIsShownAndNoMore(in: opensInTheMargin ? "margin layout" : "plain page",
                                    picture: opensInTheMargin ? "ink-on-the-phone-margin" : "ink-on-the-phone-plain")
        press(button("layout-switch"), "layout-switch")
        let other = opensInTheMargin ? "Layout: plain page" : "Layout: times in the margin"
        XCTAssertTrue(eventually { words(element("layout-switch")).hasPrefix(other) }, "the other layout did not appear")
        handwritingIsShownAndNoMore(in: opensInTheMargin ? "plain page" : "margin layout",
                                    picture: opensInTheMargin ? "ink-on-the-phone-plain" : "ink-on-the-phone-margin")

        // Back in the layout it opened in, and closed.
        press(button("layout-switch"), "layout-switch")
        XCTAssertTrue(eventually { !words(element("layout-switch")).hasPrefix(other) }, "the first layout did not come back")
        press(button("close"), "close")
        XCTAssertTrue(button("new-session").waitForExistence(timeout: 60), "closing did not return to the list")
    }

    /// A clip goes missing while Stop is waiting for its file. The notebook stays open so the
    /// owner can read what happened, then Close returns to the list.
    func test8LostClipAtStop() {
        app.launchArguments = ["-uiTesting", "-uiTestingLoseClipAtStop"]
        launch()
        startSessionInTheMarginLayout()
        press(button("video"), "video")
        XCTAssertTrue(clipHasRun(2), "the clip did not start")
        XCTAssertTrue(clipRows(saying: "Video clip recording").firstMatch.exists, "the running clip is on the page")

        press(button("stop"), "stop")
        press(button("confirm-stop"), "confirm-stop")
        let close = button("close")
        guard close.waitForExistence(timeout: 90) else {
            XCTFail("Stop should leave the notebook open when a clip goes missing")
            shot("lost-clip-at-stop-could-not-read-notice")
            return
        }

        let notice = "The video clip could not be saved and is not on the page."
        XCTAssertTrue(eventually { words(element("notice")) == notice }, "the lost clip is reported")
        let noticeFrame = frame("notice")
        XCTAssertTrue(!noticeFrame.isEmpty && app.frame.contains(noticeFrame), "the notice is visible in the notebook")
        XCTAssertEqual(recorderState, "stopped")
        XCTAssertFalse(element("camera-tile").exists, "the camera is closed")
        XCTAssertFalse(clipRows(saying: "Video clip").firstMatch.exists, "the missing clip is off the page")
        XCTAssertTrue(close.isHittable, "the owner can close the notebook after reading the notice")
        shot("lost-clip-at-stop-notice")

        press(close, "close")
        XCTAssertTrue(eventually { !close.exists && button("new-session").isHittable }, "Close returns to the list")
        XCTAssertTrue(button("session-row").waitForExistence(timeout: 60), "the stopped session is listed")
        XCTAssertFalse(anything(saying: "Not finished").exists, "the lost clip does not keep the session unfinished")
        shot("lost-clip-at-stop-list")
    }
}
