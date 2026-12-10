import UIKit
import XCTest

/// What every walk through the app shares: launching it, finding things on screen, waiting,
/// typing, and keeping pictures. The walks themselves are in WalkthroughTests (the iPhone) and
/// PadWalkthroughTests (the iPad).
class Walk: XCTestCase {
    var app: XCUIApplication!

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

    func shot(_ name: String) {
        // The Mac running the walk takes the picture when it has offered to. Asking XCTest for
        // one can time out on a slow Mac, and that ends the walk on the spot.
        if macPicture(name) != nil {
            return
        }
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The folder in which the Mac running the walk listens for requests for a picture of the
    /// simulator's screen, when it does (tools/mac-walkthrough.sh).
    private static let macPictures: URL? = {
        // Told by the script through the environment, or failing that through a note it leaves.
        let told = ProcessInfo.processInfo.environment["SCRIVNER_SHOT_REQUESTS"]
            ?? (try? String(contentsOfFile: "/tmp/scrivner-shots-current", encoding: .utf8))
        guard let path = told?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }()
    private static var picturesAsked = 0
    /// True once a request has gone unanswered: nobody is listening, so nobody is asked again.
    private static var macIsNotAnswering = false

    /// Asks the Mac for a picture of the screen and waits for it. Nil when no Mac is listening,
    /// or it could not take one in time.
    func macPicture(_ name: String, within seconds: TimeInterval = 45) -> URL? {
        guard let folder = Self.macPictures, !Self.macIsNotAnswering else { return nil }
        Self.picturesAsked += 1
        let stem = String(format: "%03d-", Self.picturesAsked) + name.replacingOccurrences(of: "/", with: "-")
        let request = folder.appendingPathComponent(stem + ".request")
        let picture = folder.appendingPathComponent(stem + ".png")
        let failed = folder.appendingPathComponent(stem + ".failed")
        guard FileManager.default.createFile(atPath: request.path, contents: Data()) else { return nil }
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: picture.path) {
                return picture
            }
            if FileManager.default.fileExists(atPath: failed.path) {
                return nil
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        try? FileManager.default.removeItem(at: request)
        Self.macIsNotAnswering = true
        return nil
    }

    /// True when the whole screen is black, pixel for pixel: the cover must show nothing at all.
    func screenIsEntirelyBlack() -> Bool {
        for attempt in 1...3 {
            let saved = macPicture("check-black")
            let image = saved.flatMap { UIImage(contentsOfFile: $0.path) } ?? XCUIScreen.main.screenshot().image
            if let picture = image.cgImage, isBlack(picture) { return true }
            if attempt < 3 {
                // The system can still be fading out its window grip after the cover appears.
                Thread.sleep(forTimeInterval: 1)
            } else if let saved {
                let name = saved.lastPathComponent.replacingOccurrences(of: "check-black", with: "cover-not-black")
                try? FileManager.default.copyItem(at: saved, to: saved.deletingLastPathComponent().appendingPathComponent(name))
            } else {
                let attachment = XCTAttachment(image: image)
                attachment.name = "cover-not-black"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
        return false
    }

    private func isBlack(_ picture: CGImage) -> Bool {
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
    func describeScreen(_ name: String) {
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = "screen-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Everything with this identifier whose words begin a certain way.
    func all(_ identifier: String, startingWith prefix: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: identifier)
            .matching(NSPredicate(format: "label BEGINSWITH %@", prefix))
    }

    /// A line the recorder wrote on the page itself: "Recording started", "Paused" and so on.
    func marker(_ prefix: String) -> XCUIElement {
        all("marker", startingWith: prefix).firstMatch
    }

    /// A note on the page.
    func note(_ prefix: String) -> XCUIElement {
        all("note", startingWith: prefix).firstMatch
    }

    /// Any element whose label contains the words, however the system has grouped it.
    func anything(saying words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// What the recorder says it is doing, in lower case ("recording", "paused", "stopped").
    /// The margin layout says it in words of its own; the plain layout says it on its pill.
    var recorderState: String {
        (recorderWords.components(separatedBy: " · ").first ?? "").lowercased()
    }

    /// Everything the recorder says: its state and, while a clip records, whether the clip has
    /// sound ("Recording · with video", "Paused · video without sound").
    var recorderWords: String {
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
    var clipSeconds: Int? {
        let tile = element("camera-tile")
        guard tile.exists else { return nil }
        let label = tile.label
        guard let found = label.range(of: "recording [0-9]+:[0-9][0-9]", options: .regularExpression) else { return nil }
        let parts = label[found].dropFirst("recording ".count).split(separator: ":")
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]) else { return nil }
        return minutes * 60 + seconds
    }

    /// Waits until the clip being recorded has run for at least this long.
    func clipHasRun(_ seconds: Int) -> Bool {
        eventually(within: 90) { (self.clipSeconds ?? -1) >= seconds }
    }

    /// The clip rows on screen whose label contains the words.
    func clipRows(saying words: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "clip-row")
            .matching(NSPredicate(format: "label CONTAINS %@", words))
    }

    /// A clip row's length in seconds, read from its value ("0:48"). Nil when it has none.
    func lengthInSeconds(_ row: XCUIElement) -> Int? {
        guard row.exists, let value = row.value as? String,
              value.range(of: "^[0-9]+:[0-9][0-9]$", options: .regularExpression) != nil else { return nil }
        let parts = value.split(separator: ":")
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]) else { return nil }
        return minutes * 60 + seconds
    }

    func frame(_ identifier: String) -> CGRect {
        let found = element(identifier)
        return found.exists ? found.frame : .zero
    }

    /// The camera tile is on screen and lies over none of these.
    func tileIsClear(of identifiers: [String]) -> Bool {
        let tile = frame("camera-tile")
        guard tile != .zero else { return false }
        return !identifiers.contains { identifier in
            let other = frame(identifier)
            return other != .zero && tile.intersects(other)
        }
    }

    /// The top of the keyboard, or the foot of the screen when no keyboard is showing.
    var keyboardTop: CGFloat {
        let keyboard = app.keyboards.firstMatch
        return keyboard.exists ? keyboard.frame.minY : app.frame.maxY
    }

    /// Starts a new session from the list, in whichever layout was last used, and makes sure the
    /// margin layout is the one showing.
    func startSessionInTheMarginLayout() {
        press(button("new-session"), "new-session")
        let layout = element("layout-switch")
        guard layout.waitForExistence(timeout: 90) else {
            XCTFail("the session did not open")
            return
        }
        if words(layout).hasPrefix("Layout: plain page") {
            press(button("layout-switch"), "layout-switch")
        }
        XCTAssertTrue(element("recorder-state").waitForExistence(timeout: 90), "the times-in-the-margin page did not appear")
    }

    func hasKeyboard(_ element: XCUIElement) -> Bool {
        (element.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
    }

    /// Waits for a text box to have the keyboard without being tapped.
    func takesKeyboard(_ identifier: String, within seconds: TimeInterval = 20) -> Bool {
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

    func noteFieldTakesKeyboard() -> Bool {
        takesKeyboard("note-field")
    }

    /// A fresh simulator covers its keyboard with a tip about sliding to type, the first time.
    func dismissKeyboardTip() {
        let button = app.buttons["Continue"].firstMatch
        if button.exists {
            button.tap()
            // Keys typed while the keyboard is still settling can be lost.
            Thread.sleep(forTimeInterval: 3)
        }
    }

    /// A button, by its identifier or its words. Always the first match: the system sometimes
    /// lists one button twice (an alert's, for one), and asking to tap "the" button then fails.
    func button(_ name: String) -> XCUIElement {
        app.buttons[name].firstMatch
    }

    /// Taps something once it is there. If it never appears, that is a failure, and the walk
    /// carries on, so that one missing control does not hide everything after it.
    @discardableResult
    func press(_ element: XCUIElement, _ what: String, within seconds: TimeInterval = 60) -> Bool {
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
    func eventually(within seconds: TimeInterval = 60, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 1)
        }
        return condition()
    }

    /// What is in the note field just now, or nothing if the field is not there.
    var typedSoFar: String {
        let field = element("note-field")
        return field.exists ? ((field.value as? String) ?? "") : ""
    }

    /// The words of an element, or nothing if it is not there. (Asking a missing element for its
    /// words ends the whole walk.)
    func words(_ element: XCUIElement) -> String {
        element.exists ? element.label : ""
    }

    /// The note field should have the keyboard already. If it has not, that is a failure, and the
    /// field is tapped so that the rest of the walk still means something.
    func expectKeyboard(_ why: String) {
        if !noteFieldTakesKeyboard() {
            XCTFail(why)
            element("note-field").tap()
        }
    }

    func launch() {
        app.launch()
        XCTAssertTrue(button("new-session").waitForExistence(timeout: 120), "the list did not appear")
    }

    func startSession() {
        button("new-session").tap()
        XCTAssertTrue(element("recorder-state").waitForExistence(timeout: 120), "the session did not open")
    }

    func write(_ line: String) {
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

    func stopSession() {
        press(button("stop"), "stop")
        press(button("confirm-stop"), "confirm-stop")
        XCTAssertTrue(button("new-session").waitForExistence(timeout: 90), "stopping did not return to the list")
    }
}
