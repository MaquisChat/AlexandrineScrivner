import UIKit
import XCTest

/// The walks on an iPad: writing by hand in the page. Run in an iPad simulator by
/// tools/mac-walkthrough.sh with SCRIVNER_SUITE=pad. Each walk sets the way the iPad is held
/// first, taps the tool it needs, and leaves its session finished.
final class PadWalkthroughTests: Walk {
    // MARK: - Helpers for handwriting

    /// What the writing area says of itself: "2 strokes", or "2 strokes, 2 matched" once what was
    /// written has been read back from its file. Nothing if the area is not there.
    private var areaSays: String {
        let area = element("writing-area")
        return area.exists ? ((area.value as? String) ?? "") : ""
    }

    private func strokes(_ count: Int) -> String {
        count == 1 ? "1 stroke" : "\(count) strokes"
    }

    /// The handwriting blocks on the page.
    private var inkRows: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "ink-row")
    }

    /// Draws one line with a finger in the writing area. The two ends are given as parts of the
    /// area's width and height. With a speed, in points a second, the line is drawn that slowly.
    private func draw(from start: CGVector, to end: CGVector, pointsASecond: CGFloat? = nil) {
        let area = element("writing-area")
        guard area.waitForExistence(timeout: 60) else {
            XCTFail("the writing area was not there to be written in")
            return
        }
        let from = area.coordinate(withNormalizedOffset: start)
        let to = area.coordinate(withNormalizedOffset: end)
        if let pointsASecond {
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: XCUIGestureVelocity(rawValue: pointsASecond),
                       thenHoldForDuration: 0.1)
        } else {
            from.press(forDuration: 0.1, thenDragTo: to)
        }
    }

    // MARK: - The walks

    /// The proof the rest of the iPad work stands on: one finger draws in the writing area
    /// without the page moving under it, the page still scrolls from anywhere else, and what was
    /// drawn reaches the session folder as a picture and as strokes with their times.
    func testPad0AStrokeDoesNotMoveThePage() {
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        startSessionInTheMarginLayout()
        XCTAssertTrue(button("tool-keyboard").waitForExistence(timeout: 60), "an iPad offers typing and writing")
        XCTAssertTrue(button("tool-keyboard").isSelected, "typing is the tool the first time")

        // Enough notes that the page is longer than the screen. Typed in one go: Return ends a
        // note and leaves the keyboard up, and a slow Mac takes half a minute over each
        // separate request to type.
        let field = element("note-field")
        XCTAssertTrue(field.waitForExistence(timeout: 60))
        field.tap()
        dismissKeyboardTip()
        field.typeText((1...12).map { String(format: "Line %02d\n", $0) }.joined())
        XCTAssertTrue(note("Line 12").waitForExistence(timeout: 120), "the twelve notes did not reach the page")
        XCTAssertTrue(note("Line 11").exists, "each line became a note of its own")
        shot("pad-typed")

        // The pen: the writing area takes the note field's place, and all of it is in view.
        press(button("tool-pen"), "tool-pen")
        let area = element("writing-area")
        XCTAssertTrue(area.waitForExistence(timeout: 60), "choosing the pen shows the writing area")
        XCTAssertFalse(element("note-field").exists, "the note field makes way for it")
        // The keyboard goes away and the page comes to rest.
        Thread.sleep(forTimeInterval: 4)
        XCTAssertTrue(area.isHittable, "the writing area is on screen")
        XCTAssertTrue(areaSays.hasPrefix("0 strokes"), "it begins empty: \(areaSays)")
        let first = note("Line 01")
        XCTAssertFalse(first.exists && first.isHittable, "the page is longer than the screen")
        let last = note("Line 12")
        XCTAssertTrue(last.exists && last.isHittable, "the last note is just above the writing area")
        let before = last.exists ? last.frame : .zero
        let areaBefore = area.frame
        shot("pad-writing-area")

        // Three strokes, two seconds apart: two quick, one slow. After each, the page is where it was.
        let lines: [(CGVector, CGVector, CGFloat?)] = [
            (CGVector(dx: 0.06, dy: 0.25), CGVector(dx: 0.34, dy: 0.25), nil),
            (CGVector(dx: 0.06, dy: 0.50), CGVector(dx: 0.34, dy: 0.60), nil),
            (CGVector(dx: 0.45, dy: 0.20), CGVector(dx: 0.72, dy: 0.72), 110),
        ]
        for (index, line) in lines.enumerated() {
            let count = index + 1
            if index > 0 {
                Thread.sleep(forTimeInterval: 2)
            }
            draw(from: line.0, to: line.1, pointsASecond: line.2)
            XCTAssertTrue(eventually(within: 30) { areaSays.hasPrefix(strokes(count)) },
                          "after stroke \(count) the area says \"\(areaSays)\"")
            XCTAssertEqual(last.exists ? last.frame : .zero, before, "stroke \(count) moved the page")
            XCTAssertEqual(area.frame.origin, areaBefore.origin, "stroke \(count) moved the writing area")
            XCTAssertEqual(inkRows.count, 0, "the block being written is in the writing area, not also on the page")
        }
        shot("pad-three-strokes")
        describeScreen("pad-three-strokes")

        // What was written is in its file, and its strokes can be told apart there by their times.
        XCTAssertTrue(eventually(within: 30) { areaSays == "3 strokes, 3 matched" },
                      "the three strokes read back from the file: \"\(areaSays)\"")

        // A finger anywhere else still moves the page.
        let middle = note("Line 11")
        if middle.exists && middle.isHittable {
            let from = middle.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 150)))
            // Read from the writing area as well: a line of the page that has gone out of view
            // may no longer be there to be asked.
            XCTAssertTrue(eventually(within: 15) {
                              (area.exists && area.frame.minY > areaBefore.minY + 40)
                                  || (last.exists && last.frame.minY > before.minY + 40)
                          }, "a finger on a note still scrolls the page")
            XCTAssertFalse(button("save-note").exists, "and does not open the note")
        } else {
            XCTFail("the note above the last was not on screen to be dragged")
        }
        shot("pad-page-scrolled")

        // Hide covers handwriting like everything else, and coming back loses none of it.
        press(button("hide"), "hide")
        let cover = element("cover")
        if cover.waitForExistence(timeout: 60) {
            XCTAssertTrue(screenIsEntirelyBlack(), "nothing of the page or the handwriting can be seen")
            shot("pad-hidden")
            cover.doubleTap()
        } else {
            XCTFail("Hide did not cover the page")
        }
        XCTAssertTrue(button("hide").waitForExistence(timeout: 60))
        XCTAssertTrue(eventually(within: 30) { areaSays == "3 strokes, 3 matched" },
                      "the handwriting is still there after the cover: \"\(areaSays)\"")

        // Back to typing: the block closes and is on the page as one row.
        press(button("tool-keyboard"), "tool-keyboard")
        XCTAssertTrue(eventually(within: 30) { inkRows.count == 1 }, "the block is on the page as one row")
        XCTAssertFalse(element("writing-area").exists, "the writing area has gone")
        XCTAssertTrue(element("note-field").waitForExistence(timeout: 30), "the note field is back")
        shot("pad-block-on-the-page")
        stopSession()

        // The finished session, opened to be read: the handwriting is there as it was written.
        press(button("session-row"), "the session just finished")
        XCTAssertTrue(button("close").waitForExistence(timeout: 90), "the finished session opened")
        XCTAssertTrue(eventually(within: 30) { inkRows.count == 1 }, "its handwriting is on the page")
        shot("pad-finished-session")
        describeScreen("pad-finished-session")
        press(button("close"), "close")
        XCTAssertTrue(button("new-session").waitForExistence(timeout: 90))
    }
}
