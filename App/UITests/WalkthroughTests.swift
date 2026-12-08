import UIKit
import XCTest

/// Drives the app the way a person would, with stand-in hardware, and photographs each screen.
///
/// Four walks, run in name order. The third leaves a finished session behind, which
/// tools/mac-walkthrough.sh copies out of the simulator and gives to the session checker.
/// The simulator on a hosted Mac is slow, so waits are generous and typed lines are short.
final class WalkthroughTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        // One failed check should not hide what the rest of a long walk would have shown.
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-resetSessions"]
    }

    private var firstFailureShown = false

    /// The screen as it was when the first check failed, which says more about why than anything
    /// written afterwards.
    override func record(_ issue: XCTIssue) {
        if !firstFailureShown {
            firstFailureShown = true
            shot("first-failure")
        }
        super.record(issue)
    }

    // MARK: - Helpers

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// True when the whole screen is black, pixel for pixel: the cover must show nothing at all.
    private func screenIsEntirelyBlack() -> Bool {
        guard let picture = XCUIScreen.main.screenshot().image.cgImage else { return false }
        let width = 90, height = 195
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return false }
        for index in stride(from: 0, to: pixels.count, by: 4)
        where pixels[index] > 10 || pixels[index + 1] > 10 || pixels[index + 2] > 10 {
            return false
        }
        return true
    }

    /// Keeps a text description of everything on screen, for working out a failure afterwards.
    private func describeScreen(_ name: String) {
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = "screen-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Everything with this identifier whose words begin a certain way.
    private func all(_ identifier: String, startingWith prefix: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: identifier)
            .matching(NSPredicate(format: "label BEGINSWITH %@", prefix))
    }

    /// A line the recorder wrote on the page itself: "Recording started", "Paused" and so on.
    private func marker(_ prefix: String) -> XCUIElement {
        all("marker", startingWith: prefix).firstMatch
    }

    /// A note on the page.
    private func note(_ prefix: String) -> XCUIElement {
        all("note", startingWith: prefix).firstMatch
    }

    /// Any element whose label contains the words, however the system has grouped it.
    private func anything(saying words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// What the recorder says it is doing, in lower case ("recording", "paused", "stopped").
    /// The margin layout says it in words of its own; the plain layout says it on its pill.
    private var recorderState: String {
        (recorderWords.components(separatedBy: " · ").first ?? "").lowercased()
    }

    /// Everything the recorder says: its state and, while a clip records, whether the clip has
    /// sound ("Recording · with video", "Paused · video without sound").
    private var recorderWords: String {
        let word = element("recorder-state")
        if word.exists {
            return word.label
        }
        let pause = button("pause-resume")
        let pill = pause.exists ? ((pause.value as? String) ?? "") : ""
        return pill.components(separatedBy: ",").first ?? ""
    }

    // MARK: - Helpers for video clips

    /// How long the clip being recorded has run, in seconds, as the camera tile says it.
    private var clipSeconds: Int? {
        let tile = element("camera-tile")
        guard tile.exists else { return nil }
        let label = tile.label
        guard let found = label.range(of: "recording [0-9]+:[0-9][0-9]", options: .regularExpression) else { return nil }
        let parts = label[found].dropFirst("recording ".count).split(separator: ":")
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]) else { return nil }
        return minutes * 60 + seconds
    }

    /// Waits until the clip being recorded has run for at least this long.
    private func clipHasRun(_ seconds: Int) -> Bool {
        eventually(within: 90) { (self.clipSeconds ?? -1) >= seconds }
    }

    /// The clip rows on screen whose label contains the words.
    private func clipRows(saying words: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "clip-row")
            .matching(NSPredicate(format: "label CONTAINS %@", words))
    }

    /// A clip row's length in seconds, read from its value ("0:48"). Nil when it has none.
    private func lengthInSeconds(_ row: XCUIElement) -> Int? {
        guard row.exists, let value = row.value as? String,
              value.range(of: "^[0-9]+:[0-9][0-9]$", options: .regularExpression) != nil else { return nil }
        let parts = value.split(separator: ":")
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]) else { return nil }
        return minutes * 60 + seconds
    }

    private func frame(_ identifier: String) -> CGRect {
        let found = element(identifier)
        return found.exists ? found.frame : .zero
    }

    /// The camera tile is on screen and lies over none of these.
    private func tileIsClear(of identifiers: [String]) -> Bool {
        let tile = frame("camera-tile")
        guard tile != .zero else { return false }
        return !identifiers.contains { identifier in
            let other = frame(identifier)
            return other != .zero && tile.intersects(other)
        }
    }

    /// The top of the keyboard, or the foot of the screen when no keyboard is showing.
    private var keyboardTop: CGFloat {
        let keyboard = app.keyboards.firstMatch
        return keyboard.exists ? keyboard.frame.minY : app.frame.maxY
    }

    /// Starts a new session from the list, in whichever layout was last used, and makes sure the
    /// margin layout is the one showing.
    private func startSessionInTheMarginLayout() {
        press(button("new-session"), "new-session")
        if !element("recorder-state").waitForExistence(timeout: 30) {
            press(button("layout-switch"), "layout-switch")
        }
        XCTAssertTrue(element("recorder-state").waitForExistence(timeout: 90), "the session did not open")
    }

    private func hasKeyboard(_ element: XCUIElement) -> Bool {
        (element.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
    }

    /// Waits for a text box to have the keyboard without being tapped.
    private func takesKeyboard(_ identifier: String, within seconds: TimeInterval = 20) -> Bool {
        let field = element(identifier)
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if field.exists && hasKeyboard(field) {
                dismissKeyboardTip()
                return true
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    private func noteFieldTakesKeyboard() -> Bool {
        takesKeyboard("note-field")
    }

    /// A fresh simulator covers its keyboard with a tip about sliding to type, the first time.
    private func dismissKeyboardTip() {
        let button = app.buttons["Continue"].firstMatch
        if button.exists {
            button.tap()
            // Keys typed while the keyboard is still settling can be lost.
            Thread.sleep(forTimeInterval: 3)
        }
    }

    /// A button, by its identifier or its words. Always the first match: the system sometimes
    /// lists one button twice (an alert's, for one), and asking to tap "the" button then fails.
    private func button(_ name: String) -> XCUIElement {
        app.buttons[name].firstMatch
    }

    /// Taps something once it is there. If it never appears, that is a failure, and the walk
    /// carries on, so that one missing control does not hide everything after it.
    @discardableResult
    private func press(_ element: XCUIElement, _ what: String, within seconds: TimeInterval = 60) -> Bool {
        guard element.waitForExistence(timeout: seconds) else {
            XCTFail("\(what) was not there to be tapped")
            describeScreen("missing-" + what.replacingOccurrences(of: " ", with: "-"))
            return false
        }
        element.tap()
        return true
    }

    /// Waits until something is true. The hosted Mac can be several times slower from one run to
    /// the next, and what was typed a moment ago may not have reached the page yet.
    private func eventually(within seconds: TimeInterval = 60, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 1)
        }
        return condition()
    }

    /// What is in the note field just now, or nothing if the field is not there.
    private var typedSoFar: String {
        let field = element("note-field")
        return field.exists ? ((field.value as? String) ?? "") : ""
    }

    /// The words of an element, or nothing if it is not there. (Asking a missing element for its
    /// words ends the whole walk.)
    private func words(_ element: XCUIElement) -> String {
        element.exists ? element.label : ""
    }

    /// The note field should have the keyboard already. If it has not, that is a failure, and the
    /// field is tapped so that the rest of the walk still means something.
    private func expectKeyboard(_ why: String) {
        if !noteFieldTakesKeyboard() {
            XCTFail(why)
            element("note-field").tap()
        }
    }

    private func launch() {
        app.launch()
        XCTAssertTrue(button("new-session").waitForExistence(timeout: 120), "the list did not appear")
    }

    private func startSession() {
        button("new-session").tap()
        XCTAssertTrue(element("recorder-state").waitForExistence(timeout: 120), "the session did not open")
    }

    private func write(_ line: String) {
        let field = element("note-field")
        XCTAssertTrue(field.waitForExistence(timeout: 60))
        field.tap()
        dismissKeyboardTip()
        field.typeText(line + "\n")
        if !note(line).waitForExistence(timeout: 60) {
            XCTFail("\"\(line)\" did not reach the page")
            describeScreen("did-not-reach-the-page")
            shot("did-not-reach-the-page")
        }
    }

    private func stopSession() {
        press(button("stop"), "stop")
        press(button("confirm-stop"), "confirm-stop")
        XCTAssertTrue(button("new-session").waitForExistence(timeout: 90), "stopping did not return to the list")
    }

    // MARK: - The walks

    /// The list when empty, settings, and a session started with location off; then deleting it.
    func test1ListSettingsAndDeleting() {
        // This walk's camera stops by itself two seconds into a clip, to show what the owner is told.
        app.launchArguments = ["-uiTesting", "-resetSessions", "-uiTestingClipBreaks"]
        launch()
        XCTAssertTrue(app.staticTexts["No sessions yet"].exists)
        XCTAssertTrue(element("trial-banner").exists, "the list says this version records nothing real")
        shot("empty-list")

        press(button("settings"), "settings")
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
        press(button("settings-done"), "settings-done")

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
        XCTAssertTrue(eventually { self.words(self.button("video")) == "Stop clip" }, "the clip did not start")
        XCTAssertTrue(eventually { !self.element("camera-tile").exists && self.words(self.button("video")) == "Record video" },
                      "a clip that stops by itself must not go on looking as if it records")
        XCTAssertTrue(marker("Video clip ended: an interruption").waitForExistence(timeout: 60))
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

        // Dragged at the header, it stops below it; dragged at the bottom bar, it stops above the keyboard.
        element("camera-tile").press(forDuration: 0.4, thenDragTo: button("pause-resume"))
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
        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(eventually { self.recorderWords.contains("with video") }, recorderWords)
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
        let asked = Date()
        press(button("video"), "video")
        XCTAssertTrue(clipHasRun(2), "the clip did not start")
        XCUIDevice.shared.press(.home)
        // Long enough away to tell a clip that ended on leaving from one that ended on coming
        // back, even on a hosted Mac, where the simulator can take several seconds to tell the
        // app it has left the screen (seven, in one run).
        Thread.sleep(forTimeInterval: 25)
        // The clip began after it was asked for. If it ended on leaving, it ended some twenty-five
        // seconds before now, give or take that delay; if it ended on coming back, it is as long
        // as the whole time since it began.
        let longestItCanBe = Date().timeIntervalSince(asked) - 25 + 12
        app.activate()
        XCTAssertTrue(marker("Video clip ended: the app left the screen").waitForExistence(timeout: 90), "the page says why the clip ended")
        XCTAssertTrue(eventually { self.words(self.element("notice")).contains("left the screen") }, "and the owner is told")
        XCTAssertEqual(words(button("video")), "Record video"); XCTAssertFalse(element("camera-tile").exists)
        XCTAssertNotEqual(button("video").value as? String, "screen kept awake")
        XCTAssertEqual(recorderState, "recording", "the audio carried on")
        let left = clipRows(saying: "ended when the app left the screen").firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 60))
        if let length = lengthInSeconds(left) {
            XCTAssertLessThanOrEqual(Double(length), longestItCanBe,
                                     "the clip ended when the app was left, not when it came back")
        } else {
            XCTFail("the clip that ended by itself says how long it is")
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
    /// is complete as it stands, and it is left for the checker. Runs last, without a reset.
    func test6ClosedDuringAClip() {
        app.launchArguments = ["-uiTesting"]
        launch()
        startSessionInTheMarginLayout()
        write("Before it closed.")
        press(button("video"), "video")
        XCTAssertTrue(clipHasRun(3), "the clip did not start")
        // A camera keeps the first moments of a clip to itself before anything reaches the disk.
        // The walk waits until something has, and a little longer, so that what is cut off is a
        // clip with something in it.
        XCTAssertTrue(eventually(within: 120) {
                          let tile = self.element("camera-tile")
                          return tile.exists && (tile.value as? String) == "on disk"
                      },
                      "two minutes into the clip the camera had still written nothing to disk")
        Thread.sleep(forTimeInterval: 4)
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
}
