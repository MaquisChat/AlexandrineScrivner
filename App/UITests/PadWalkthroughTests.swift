import UIKit
import XCTest

/// One line drawn in the writing area: its two ends, in points from the area's top-left corner,
/// and where the area stood on the screen when the line was drawn.
private struct InkLine {
    let from: CGPoint
    let to: CGPoint
    let areaWas: CGRect
}

/// The walks on an iPad: writing by hand in the page. Run in an iPad simulator by
/// tools/mac-walkthrough.sh with SCRIVNER_SUITE=pad, in name order. Each walk sets the way the
/// iPad is held first, takes up the tool it needs, leaves its session finished and ends on the
/// list. Only the first clears the sessions that were there; the others add to them, and the
/// script gives every session folder left at the end to the checker.
final class PadWalkthroughTests: Walk {
    // MARK: - Helpers for handwriting

    /// A finger keeps this far inside the part of the writing area it may use.
    private let edge: CGFloat = 8
    /// A stroke that ends within 80 points of the foot of the writing area makes the area taller.
    /// Unless a walk means that to happen, its strokes keep this far above the foot.
    private let clearOfTheFoot: CGFloat = 100
    /// The least room a walk needs to write in, in points.
    private let leastRoom = CGSize(width: 160, height: 48)

    /// What the writing area says of itself: "2 strokes", or "2 strokes, 2 matched" once what was
    /// written has been read back from its file. Nothing if the area is not there.
    private var areaSays: String {
        let area = element("writing-area")
        return area.exists ? ((area.value as? String) ?? "") : ""
    }

    private func strokes(_ count: Int) -> String {
        count == 1 ? "1 stroke" : "\(count) strokes"
    }

    /// How many strokes the writing area says it holds. Nil if the area is not there.
    private var strokeCount: Int? {
        Int(areaSays.prefix { $0.isNumber })
    }

    /// How many of them were read back from the block's file and paired with the session's own
    /// list. Nil until the file has been written (and when the area is not there).
    private var matchedCount: Int? {
        let says = areaSays
        guard let comma = says.range(of: ", ") else { return nil }
        return Int(says[comma.upperBound...].prefix { $0.isNumber })
    }

    /// The handwriting blocks on the page. Only those in or near view exist for a walk: the page
    /// builds its rows as they come into view.
    private var inkRows: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "ink-row")
    }

    private func frame(of found: XCUIElement) -> CGRect {
        found.exists ? found.frame : .zero
    }

    /// Where the page can be seen between the header and the tools.
    private func pageInView() -> CGRect {
        let screen = app.frame
        var top = max(screen.minY, frame("location-state").maxY)
        let dismiss = frame("dismiss-notice")
        if !dismiss.isEmpty {
            let notices = app.staticTexts.matching(identifier: "notice").allElementsBoundByIndex
            let lastLine = notices.reduce(dismiss.maxY) { bottom, notice in max(bottom, frame(of: notice).maxY) }
            // The notice still covers the page for six points below its words and button.
            top = max(top, lastLine + 6)
        }
        let tools = frame(of: button("tool-pen"))
        // The capsule covers the page for six points above the buttons inside it.
        let bottom = tools.isEmpty ? screen.maxY : min(screen.maxY, tools.minY - 6)
        return CGRect(x: screen.minX, y: top, width: screen.width, height: max(0, bottom - top))
    }

    /// The handwriting block lowest on the screen, which is the newest of those in view; with
    /// `thatCanBeTapped`, the lowest whose middle is on screen and not under anything.
    private func lowestInkRow(thatCanBeTapped: Bool = false) -> (row: XCUIElement, frame: CGRect)? {
        let rows = inkRows
        let count = min(rows.count, 8)
        guard count > 0 else { return nil }
        let page = pageInView()
        var lowest: (row: XCUIElement, frame: CGRect)?
        for index in 0..<count {
            let row = rows.element(boundBy: index)
            let place = frame(of: row)
            guard !page.intersection(place).isEmpty else { continue }
            if thatCanBeTapped {
                guard page.contains(CGPoint(x: place.midX, y: place.midY)), row.isHittable else { continue }
            }
            if let found = lowest, found.frame.minY >= place.minY { continue }
            lowest = (row, place)
        }
        return lowest
    }

    /// The handwriting block that stands directly above something else on the page (a note, a
    /// clip): its frame, or nil if no block in view does.
    private func inkRow(directlyAbove below: XCUIElement) -> CGRect? {
        guard below.exists, let found = lowestInkRow() else { return nil }
        let gap = below.frame.minY - found.frame.maxY
        return gap > 0 && gap < 60 ? found.frame : nil
    }

    /// Waits until something on screen has stopped moving (the keyboard going away, the page
    /// scrolling, the iPad being turned). Gives its frame, or zero if it is not there.
    @discardableResult
    private func comesToRest(_ identifier: String, within seconds: TimeInterval = 12) -> CGRect {
        var last = frame(identifier)
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.5)
            let now = frame(identifier)
            if now == last, now != .zero { return now }
            last = now
        }
        return last
    }

    /// Whether a tool ("pen", "highlighter", "eraser", "keyboard") is the one in hand.
    private func isInHand(_ tool: String) -> Bool {
        let found = button("tool-" + tool)
        guard found.exists else { return false }
        return (found.value as? String) == "selected" || found.isSelected
    }

    /// Takes up a tool, unless it is in hand already, and waits until the tools say it is.
    private func take(_ tool: String) {
        if isInHand(tool) { return }
        let wanted = button("tool-" + tool)
        guard wanted.waitForExistence(timeout: 60) else {
            XCTFail("the \(tool) tool was not there to be taken up")
            describeScreen("missing-tool-" + tool)
            return
        }
        wanted.tap()
        XCTAssertTrue(eventually(within: 30) { isInHand(tool) }, "the \(tool) tool was tapped but is not the one in hand")
    }

    /// The part of the writing area a finger may be put on: what is on screen of it, below the
    /// header, above the tools, clear of the camera tile while a clip records, and a little in
    /// from every edge. Unless `reachingTheFoot`, it also stops well above the foot of the area,
    /// so that a stroke made in it never makes the area taller. Also gives where the whole area
    /// stands on screen. Nil, with a failure that says why, when there is too little room.
    private func roomToWrite(reachingTheFoot: Bool) -> (room: CGRect, area: CGRect)? {
        guard element("writing-area").waitForExistence(timeout: 60) else {
            XCTFail("the writing area was not there to be written in")
            describeScreen("no-writing-area")
            return nil
        }
        var found = measuredRoom(reachingTheFoot: reachingTheFoot)
        if let first = found, first.width < leastRoom.width || first.height < leastRoom.height {
            // Most likely the page was left pulled down after a look further up it.
            bringTheWritingAreaBack()
            found = measuredRoom(reachingTheFoot: reachingTheFoot)
        }
        guard let place = found else { return nil }
        guard place.width >= leastRoom.width, place.height >= leastRoom.height else {
            XCTFail("only \(Int(place.width)) by \(Int(place.height)) points of the writing area are on screen and free to be written in; the walk needs \(Int(leastRoom.width)) by \(Int(leastRoom.height))")
            describeScreen("too-little-room-to-write")
            shot("too-little-room-to-write")
            return nil
        }
        return (CGRect(x: place.left, y: place.top, width: place.width, height: place.height), place.area)
    }

    /// The measuring behind `roomToWrite`: the room as it is now, however small. Nil, with a
    /// failure, only if the writing area or the tools are not on screen at all.
    private func measuredRoom(reachingTheFoot: Bool) -> (left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat, area: CGRect)? {
        // Where the area is once the page has come to rest.
        var whole = frame("writing-area")
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 0.3)
            let again = frame("writing-area")
            if again == whole { break }
            whole = again
        }
        guard whole != .zero else {
            XCTFail("the writing area went away before it could be written in")
            return nil
        }
        let tools = frame(of: button("tool-pen"))
        guard tools != .zero else {
            XCTFail("the tools were not on screen, so the walk could not tell where the writing area ends")
            describeScreen("no-tools")
            return nil
        }
        var left = whole.minX + edge
        var right = whole.maxX - edge
        var top = whole.minY + edge
        var bottom = min(whole.maxY, tools.minY) - edge
        // The header ends with the line that says whether location is on; a notice, when there
        // is one, lies under that.
        let header = max(frame("location-state").maxY, frame("dismiss-notice").maxY)
        if header > 0 {
            top = max(top, header + edge)
        }
        if !reachingTheFoot {
            bottom = min(bottom, whole.maxY - clearOfTheFoot)
        }
        // While a clip records, the camera tile floats over the page: the biggest piece beside,
        // above or below it is the one used.
        let tile = frame("camera-tile")
        if tile != .zero {
            let keepOut = tile.insetBy(dx: -12, dy: -12)
            if keepOut.maxX > left, keepOut.minX < right, keepOut.maxY > top, keepOut.minY < bottom {
                let pieces: [(left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat)] = [
                    (left, top, min(right, keepOut.minX), bottom),
                    (max(left, keepOut.maxX), top, right, bottom),
                    (left, top, right, min(bottom, keepOut.minY)),
                    (left, max(top, keepOut.maxY), right, bottom),
                ]
                // A piece too small to write in counts for nothing.
                func worth(_ piece: (left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat)) -> CGFloat {
                    let width = piece.right - piece.left
                    let height = piece.bottom - piece.top
                    return width >= leastRoom.width && height >= leastRoom.height ? width * height : 0
                }
                var best = pieces[0]
                for piece in pieces where worth(piece) > worth(best) {
                    best = piece
                }
                left = best.left
                top = best.top
                right = best.right
                bottom = best.bottom
            }
        }
        return (left, top, max(0, right - left), max(0, bottom - top), whole)
    }

    /// Draws one line with a finger in the writing area. The two ends are given as parts of the
    /// width and height of the room there is to write in (see `roomToWrite`), so a finger is
    /// never put where the area is off screen or under the tools or the camera tile. With a
    /// speed, in points a second, the line is drawn that slowly. Gives where the line was drawn,
    /// or nil, with a failure, if it could not be.
    @discardableResult
    private func draw(from start: CGVector, to end: CGVector, pointsASecond: CGFloat? = nil,
                      reachingTheFoot: Bool = false) -> InkLine? {
        guard let place = roomToWrite(reachingTheFoot: reachingTheFoot) else { return nil }
        func point(_ part: CGVector) -> CGPoint {
            CGPoint(x: place.room.minX + part.dx * place.room.width - place.area.minX,
                    y: place.room.minY + part.dy * place.room.height - place.area.minY)
        }
        let line = InkLine(from: point(start), to: point(end), areaWas: place.area)
        let corner = element("writing-area").coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        let from = corner.withOffset(CGVector(dx: line.from.x, dy: line.from.y))
        let to = corner.withOffset(CGVector(dx: line.to.x, dy: line.to.y))
        if let pointsASecond {
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: XCUIGestureVelocity(rawValue: pointsASecond),
                       thenHoldForDuration: 0.1)
        } else {
            from.press(forDuration: 0.1, thenDragTo: to)
        }
        return line
    }

    /// Draws one line, waits until the writing area counts it, and checks that the page did not
    /// move under the finger. The count only changes when the stroke has ended, which on a slow
    /// Mac can be a second or more after it began.
    @discardableResult
    private func stroke(from start: CGVector, to end: CGVector, reachingTheFoot: Bool = false,
                        makes count: Int, _ what: String) -> InkLine? {
        guard let line = draw(from: start, to: end, reachingTheFoot: reachingTheFoot) else { return nil }
        XCTAssertTrue(eventually(within: 40) { strokeCount == count },
                      "\(what): the writing area should say \(strokes(count)), and says \"\(areaSays)\"")
        XCTAssertEqual(frame("writing-area").origin, line.areaWas.origin, "\(what) moved the page instead of only drawing")
        return line
    }

    /// Rubs out one stroke with the eraser in hand: a short drag across the middle of the line,
    /// at right angles to it. The eraser takes whole strokes, so the walks draw theirs far enough
    /// apart that this crosses only the one that is meant.
    private func rubOut(_ line: InkLine?, leaves count: Int, _ what: String) {
        guard let line else {
            XCTFail("\(what): the stroke to be rubbed out was never drawn")
            return
        }
        guard let place = roomToWrite(reachingTheFoot: true) else { return }
        let along = CGVector(dx: line.to.x - line.from.x, dy: line.to.y - line.from.y)
        let length = max(1, (along.dx * along.dx + along.dy * along.dy).squareRoot())
        let reach: CGFloat = 24
        let across = CGVector(dx: -along.dy / length * reach, dy: along.dx / length * reach)
        let middle = CGPoint(x: (line.from.x + line.to.x) / 2, y: (line.from.y + line.to.y) / 2)
        let ends = [CGPoint(x: middle.x - across.dx, y: middle.y - across.dy),
                    CGPoint(x: middle.x + across.dx, y: middle.y + across.dy)]
        for end in ends where !place.room.contains(CGPoint(x: place.area.minX + end.x, y: place.area.minY + end.y)) {
            XCTFail("\(what): the stroke to be rubbed out is not on screen")
            describeScreen("stroke-not-on-screen")
            return
        }
        let corner = element("writing-area").coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        corner.withOffset(CGVector(dx: ends[0].x, dy: ends[0].y))
            .press(forDuration: 0.1, thenDragTo: corner.withOffset(CGVector(dx: ends[1].x, dy: ends[1].y)))
        XCTAssertTrue(eventually(within: 40) { strokeCount == count },
                      "\(what): the writing area should say \(strokes(count)), and says \"\(areaSays)\"")
    }

    /// Moves the page under a finger: down, which brings rows further up the page into view, or
    /// (with a distance below zero) back up. The finger is put on a row, never on the writing
    /// area, where it would draw, and stays between the header and the tools. False
    /// if nothing on the page could be dragged; whoever asked says what could then not be done.
    @discardableResult
    private func moveThePage(by distance: CGFloat) -> Bool {
        let page = pageInView()
        for identifier in ["photo-row", "clip-row", "note", "marker", "ink-row"] {
            let rows = app.descendants(matching: .any).matching(identifier: identifier)
            for index in (0..<min(rows.count, 6)).reversed() {
                let row = rows.element(boundBy: index)
                if dragThePage(from: row, in: page, by: distance) { return true }
            }
        }
        describeScreen("nothing-to-drag")
        return false
    }

    /// Starts the drag near the middle of the row, or in the part still in view if it is clipped.
    private func dragThePage(from row: XCUIElement, in page: CGRect, by distance: CGFloat) -> Bool {
        let place = frame(of: row)
        let visible = page.intersection(place)
        guard !visible.isEmpty else { return false }
        // Stay just inside the visible part, even when only a thin strip of the row shows.
        let grip = visible.insetBy(dx: min(1, visible.width / 4), dy: min(1, visible.height / 4))
        let touch = CGPoint(
            x: min(max(place.minX + 0.3 * place.width, grip.minX), grip.maxX),
            y: min(max(place.midY, grip.minY), grip.maxY)
        )
        let far = distance > 0
            ? min(distance, page.maxY - touch.y - 4)
            : max(distance, page.minY - touch.y + 4)
        guard abs(far) >= 40 else { return false }
        let offset = CGVector(dx: (touch.x - place.minX) / place.width, dy: (touch.y - place.minY) / place.height)
        let from = row.coordinate(withNormalizedOffset: offset)
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: far)))
        return true
    }

    /// After the page was pulled down for a look further up it: moves it back until the foot of
    /// the writing area is above the tools again. (Not for an area that has grown taller than
    /// the screen has room for: that one is written in where it stands.)
    private func bringTheWritingAreaBack() {
        for _ in 0..<2 {
            let area = frame("writing-area")
            let tools = frame(of: button("tool-pen"))
            guard area != .zero, tools != .zero else { return }
            let hidden = area.maxY - tools.minY
            guard hidden > 0, moveThePage(by: -(hidden + 24)) else { return }
            comesToRest("writing-area", within: 6)
        }
    }

    /// Waits for a handwriting block to be in view. If none is, the page is pulled down to look
    /// for one further up.
    private func anInkRowIsInView(within seconds: TimeInterval = 8) -> Bool {
        if eventually(within: seconds, { lowestInkRow() != nil }) { return true }
        for _ in 0..<2 {
            guard moveThePage(by: 170) else { return false }
            if eventually(within: 6, { lowestInkRow() != nil }) { return true }
        }
        return false
    }

    /// Taps the handwriting block lowest on the screen, which opens it to be changed. If none
    /// has its middle in view, the page is pulled down first. False, with a failure, if none
    /// could be tapped.
    private func tapTheLowestInkRow() -> Bool {
        for attempt in 0..<3 {
            if let found = lowestInkRow(thatCanBeTapped: true) {
                found.row.tap()
                return true
            }
            if attempt < 2, !moveThePage(by: 120) { break }
        }
        XCTFail("no handwriting on the page was where it could be tapped")
        describeScreen("no-handwriting-to-tap")
        return false
    }

    /// Turns the iPad and waits until the screen has turned with it and come to rest. The pause
    /// button is at the right-hand end of the header in both layouts, so where its right edge is
    /// tells how wide the screen now is.
    private func turn(to way: UIDeviceOrientation, _ held: String) {
        let before = frame(of: button("pause-resume")).maxX
        XCUIDevice.shared.orientation = way
        let turned = eventually(within: 40) {
            let now = frame(of: button("pause-resume")).maxX
            return now > 0 && abs(now - before) > 150
        }
        XCTAssertTrue(turned, "the screen did not turn when the iPad was held \(held)")
        comesToRest("pause-resume")
    }

    /// Presses Command and a key, with Shift as well if asked, as an attached keyboard would. In
    /// a simulator with no keyboard attached the press may do nothing, or be refused outright
    /// when nothing is being typed into; neither is counted against the walk, which judges only
    /// by what the screen then shows.
    private func keys(_ key: String, withShift: Bool = false) {
        let allowed = XCTExpectedFailure.Options()
        allowed.isStrict = false
        XCTExpectFailure("a simulator may refuse a key press when nothing is being typed into", options: allowed) {
            if withShift {
                app.typeKey(key, modifierFlags: [.command, .shift])
            } else {
                app.typeKey(key, modifierFlags: .command)
            }
        }
    }

    /// Keeps a few words for whoever reads the run afterwards. The script prints them with the
    /// descriptions of the screens.
    private func record(_ name: String, _ words: String) {
        XCTContext.runActivity(named: words) { _ in }
        let attachment = XCTAttachment(string: words)
        attachment.name = "note-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Photo, Video and Hide run down the left edge of the screen.
    private func captureButtonsAreOnTheLeft(in layout: String) {
        for name in ["photo", "video", "hide"] {
            let found = button(name)
            if found.waitForExistence(timeout: 30) {
                XCTAssertLessThan(found.frame.minX, 110, "\(name) is not on the left edge of the screen in the \(layout)")
            } else {
                XCTFail("\(name) is missing in the \(layout)")
            }
        }
    }

    /// The tools can be reached, and stand above the keyboard when it is up, not behind it.
    private func toolIsAboveTheKeyboard(_ tool: String, in layout: String) {
        let found = button("tool-" + tool)
        guard found.waitForExistence(timeout: 30) else {
            XCTFail("the \(tool) tool is missing in the \(layout)")
            return
        }
        // The tools ride up with the keyboard: they are looked at once they have stopped.
        comesToRest("tool-" + tool, within: 6)
        XCTAssertTrue(found.isHittable, "the \(tool) tool cannot be reached while typing in the \(layout)")
        XCTAssertLessThanOrEqual(found.frame.maxY, keyboardTop + 1, "the tools are behind the keyboard in the \(layout)")
    }

    /// Every one of these buttons is on screen where a finger can reach it.
    private func canAllBeReached(_ controls: [String], _ when: String) {
        for control in controls {
            let found = button(control)
            XCTAssertTrue(found.exists && found.isHittable, "\(control) cannot be reached \(when)")
        }
    }

    /// Leaves a session that was opened from the list: by Close when it is finished, as it should
    /// be; by Stop if it is not, so that no walk leaves an unfinished session behind it.
    private func leaveForTheList() {
        if button("close").exists {
            press(button("close"), "close")
        } else if button("stop").exists {
            press(button("stop"), "stop")
            press(button("confirm-stop"), "confirm-stop")
        }
        XCTAssertTrue(button("new-session").waitForExistence(timeout: 90), "the list did not come back")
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
        shot("pad-typed")

        // The pen: the writing area takes the note field's place, and all of it is in view.
        take("pen")
        let area = element("writing-area")
        guard area.exists || area.waitForExistence(timeout: 60) else {
            XCTFail("choosing the pen did not show the writing area")
            return
        }
        XCTAssertFalse(element("note-field").exists, "the note field makes way for it")
        // The keyboard goes away and the page comes to rest.
        Thread.sleep(forTimeInterval: 4)
        let page = pageInView()
        let areaBefore = frame(of: area)
        XCTAssertTrue(!areaBefore.isEmpty && page.contains(areaBefore), "the whole writing area is on screen")
        XCTAssertTrue(areaSays.hasPrefix("0 strokes"), "it begins empty: \(areaSays)")
        // Asked of where the line is, not of whether it can be touched: on a Mac a line that has
        // been scrolled off the top of the screen was still said to be touchable.
        let first = note("Line 01")
        let pageTop = frame("session-title").maxY
        XCTAssertTrue(!first.exists || first.frame.maxY <= pageTop + 1,
                      "the page is longer than the screen: its first line is at \(first.exists ? first.frame : .zero), and the page begins at \(pageTop)")
        let last = note("Line 12")
        let before = frame(of: last)
        XCTAssertTrue(!page.intersection(before).isEmpty && before.maxY <= areaBefore.minY + 1,
                      "the last note is on screen above the writing area")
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
        if dragThePage(from: middle, in: pageInView(), by: 150) {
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

    /// Writing by hand from the first stroke to Stop: the capture buttons down the left edge and
    /// the tools at the foot of the page in both layouts; a block that grows as it is written,
    /// runs on across a pause, and is closed by a photo, by a clip, by Done and by taking up the
    /// keyboard; the highlighter and the eraser; the cover; both layouts; and the iPad turned
    /// upright, where a block already on the page is opened and added to. Launched without a
    /// reset, so the session it leaves joins the first walk's for the checker.
    func testPad1WritingByHand() {
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-uiTesting"]
        launch()
        startSessionInTheMarginLayout()
        guard button("tool-keyboard").waitForExistence(timeout: 60) else {
            XCTFail("an iPad offers typing and writing, but the tools are not on the session's screen")
            describeScreen("pad1-no-tools")
            stopSession()
            return
        }

        // 1. Photo, Video and Hide run down the left edge in both layouts, and the tools stand
        //    above the keyboard, where they can be reached while typing.
        take("keyboard")
        if !noteFieldTakesKeyboard() {
            press(element("note-field"), "note-field")
        }
        captureButtonsAreOnTheLeft(in: "margin layout")
        toolIsAboveTheKeyboard("pen", in: "margin layout")
        shot("pad1-margin-typing")
        press(button("layout-switch"), "layout-switch")
        XCTAssertTrue(eventually { words(element("layout-switch")).hasPrefix("Layout: plain page") }, "the plain page did not appear")
        captureButtonsAreOnTheLeft(in: "plain page")
        toolIsAboveTheKeyboard("pen", in: "plain page")
        shot("pad1-plain-typing")
        press(button("layout-switch"), "layout-switch")
        XCTAssertTrue(eventually { words(element("layout-switch")).hasPrefix("Layout: times in the margin") },
                      "the margin layout did not come back")
        XCTAssertTrue(element("recorder-state").waitForExistence(timeout: 60), "the margin layout did not come back")

        // 2. With the keyboard in hand a finger does not write: a drag where the writing area
        //    would stand leaves nothing.
        let field = element("note-field")
        if field.waitForExistence(timeout: 60) {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: field.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
        } else {
            XCTFail("the note field is not there while the keyboard is the tool in hand")
        }
        XCTAssertFalse(eventually(within: 3) { element("writing-area").exists || inkRows.count > 0 },
                       "with the keyboard in hand, a finger dragged across the foot of the page leaves nothing")

        // 3. Half a note is typed and the pen is taken up: the note goes on the page as it is,
        //    and the writing area stands where the note field stood.
        if !noteFieldTakesKeyboard() {
            press(field, "note-field")
        }
        app.typeText("Half a note")
        XCTAssertTrue(eventually { typedSoFar == "Half a note" }, "what was typed is in the note field: \"\(typedSoFar)\"")
        take("pen")
        guard element("writing-area").waitForExistence(timeout: 60) else {
            XCTFail("taking up the pen did not show the writing area")
            describeScreen("pad1-no-writing-area")
            shot("pad1-no-writing-area")
            stopSession()
            return
        }
        XCTAssertTrue(eventually(within: 30) { !element("note-field").exists }, "the note field makes way for the writing area")
        let half = note("Half a note")
        XCTAssertTrue(half.waitForExistence(timeout: 60), "the half-typed note is on the page as a note")
        XCTAssertTrue(eventually(within: 30) { areaSays == "0 strokes" }, "the writing area begins empty: \"\(areaSays)\"")

        // 4. Three strokes. The first two are well above the foot of the writing area and leave
        //    it as it is. The third ends in its lowest fifth: the area grows by one step, down
        //    the page, and nothing above it moves.
        let areaBefore = comesToRest("writing-area")
        let noteBefore = frame(of: half)
        XCTAssertNotEqual(noteBefore, .zero, "the note just typed is in view above the writing area")
        if let place = roomToWrite(reachingTheFoot: true) {
            XCTAssertGreaterThan(place.room.maxY, place.area.maxY - 60,
                                 "taking up the pen brings the whole writing area into view, down to its foot")
        }
        shot("pad1-writing-area")
        stroke(from: CGVector(dx: 0.05, dy: 0.25), to: CGVector(dx: 0.30, dy: 0.25), makes: 1, "the first stroke")
        stroke(from: CGVector(dx: 0.05, dy: 0.75), to: CGVector(dx: 0.30, dy: 0.75), makes: 2, "the second stroke")
        XCTAssertEqual(frame("writing-area").height, areaBefore.height, accuracy: 1,
                       "two strokes well above its foot leave the writing area as tall as it was")
        stroke(from: CGVector(dx: 0.36, dy: 0.30), to: CGVector(dx: 0.46, dy: 0.90), reachingTheFoot: true, makes: 3,
               "the third stroke, which ends near the foot of the writing area")
        XCTAssertTrue(eventually(within: 30) { frame("writing-area").height > areaBefore.height + 100 },
                      "a stroke that ends near the foot of the writing area makes the area taller")
        let areaGrown = frame("writing-area")
        XCTAssertEqual(areaGrown.height, areaBefore.height + 160, accuracy: 6, "the writing area grows by 160 points at a time")
        XCTAssertEqual(areaGrown.origin, areaBefore.origin, "the writing area grows down the page and its top stays where it was")
        XCTAssertEqual(frame(of: half), noteBefore, "the note above the writing area stayed where it was when the area grew")
        XCTAssertEqual(inkRows.count, 0, "the block being written is in the writing area, not also on the page")
        shot("pad1-three-strokes")

        // 5. Recording is paused, a stroke is made, recording goes on, another stroke is made:
        //    all five are one block, still in the writing area.
        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(eventually { recorderState == "paused" }, "recording did not pause")
        stroke(from: CGVector(dx: 0.05, dy: 0.48), to: CGVector(dx: 0.30, dy: 0.52), makes: 4, "a stroke made while recording is paused")
        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(eventually { recorderState == "recording" }, "recording did not go on")
        stroke(from: CGVector(dx: 0.36, dy: 0.15), to: CGVector(dx: 0.48, dy: 0.15), makes: 5, "a stroke made after recording went on")
        XCTAssertEqual(inkRows.count, 0, "what is written across a pause is one block, in the writing area, and not yet a row of the page")
        shot("pad1-across-a-pause")

        // Leave and come back without closing the app or turning the iPad. The block stays open.
        XCUIDevice.shared.press(.home)
        // The simulator reported the wrong running state while showing the Home Screen.
        shot("pad1-on-home-screen")
        app.activate()
        XCTAssertTrue(eventually(within: 40) { recorderState == "recording" && strokeCount == 5 },
                      "recording and all five strokes in the open writing area remain after coming back")
        XCTAssertEqual(inkRows.count, 0, "leaving the app did not put the open block on the page")
        shot("pad1-after-returning")

        // 6. A photo closes the block: the handwriting is on the page, and the photo after it.
        press(button("photo"), "photo")
        let photo = element("photo-row")
        XCTAssertTrue(photo.waitForExistence(timeout: 60), "the photo is on the page")
        XCTAssertTrue(eventually(within: 30) { areaSays == "0 strokes" },
                      "a photo closes the block, so the writing area is empty again: \"\(areaSays)\"")
        XCTAssertTrue(anInkRowIsInView(within: 6), "the block the photo closed is on the page")
        XCTAssertEqual(inkRows.count, 1, "one block of handwriting, on the page once")
        if let first = lowestInkRow(), photo.exists {
            XCTAssertLessThan(first.frame.minY, photo.frame.minY, "the handwriting comes before the photo that closed it")
        } else {
            XCTFail("the handwriting and the photo were not both in view to see which comes first")
            describeScreen("pad1-handwriting-then-photo")
        }
        shot("pad1-handwriting-then-photo")

        // 7. A second block; a clip closes it. While the clip records, a stroke made clear of the
        //    camera tile begins a third block, and dragging the tile writes nothing. After the
        //    clip the same block goes on, with the pen and then the highlighter.
        bringTheWritingAreaBack()
        stroke(from: CGVector(dx: 0.05, dy: 0.50), to: CGVector(dx: 0.30, dy: 0.50), makes: 1, "the first stroke of a second block")
        press(button("video"), "video")
        XCTAssertTrue(eventually { words(button("video")) == "Stop clip" }, "the clip did not start")
        let recordingClip = clipRows(saying: "Video clip recording").firstMatch
        XCTAssertTrue(recordingClip.waitForExistence(timeout: 60), "the clip is on the page while it records")
        XCTAssertTrue(eventually(within: 30) { areaSays == "0 strokes" },
                      "a clip closes the block, so the writing area is empty again: \"\(areaSays)\"")
        _ = anInkRowIsInView(within: 10)
        if let second = inkRow(directlyAbove: recordingClip) {
            let photoNow = frame(of: photo)
            XCTAssertTrue(photoNow == .zero || second.minY > photoNow.minY,
                          "the second block is on the page after the photo and before the clip")
        } else {
            XCTFail("the second block is not on the page directly above the clip that closed it")
            describeScreen("pad1-second-block")
        }
        XCTAssertTrue(clipHasRun(2), "the clip did not run")
        let duringTheClip = stroke(from: CGVector(dx: 0.05, dy: 0.25), to: CGVector(dx: 0.25, dy: 0.25), makes: 1,
                                   "a stroke made clear of the camera tile, which begins a third block")
        let heldBeforeTheDrag = strokeCount
        let tile = element("camera-tile")
        let tileBefore = frame(of: tile)
        if !tileBefore.isEmpty && pageInView().contains(CGPoint(x: tileBefore.midX, y: tileBefore.midY)) {
            let grip = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            grip.press(forDuration: 0.4, thenDragTo: grip.withOffset(CGVector(dx: -80, dy: 60)))
            XCTAssertTrue(eventually(within: 15) { frame("camera-tile") != .zero && frame("camera-tile") != tileBefore },
                          "the camera tile moves when it is dragged")
        } else {
            XCTFail("the camera tile is not on screen while the clip records")
        }
        XCTAssertFalse(eventually(within: 3) { strokeCount != heldBeforeTheDrag }, "dragging the camera tile writes nothing: \"\(areaSays)\"")
        shot("pad1-writing-during-a-clip")
        press(button("video"), "video")
        XCTAssertTrue(eventually { !element("camera-tile").exists && words(button("video")) == "Record video" }, "the clip did not end")
        let finishedClip = clipRows(saying: "Video clip made").firstMatch
        XCTAssertTrue(finishedClip.waitForExistence(timeout: 60), "the finished clip is on the page")
        let afterTheClip = stroke(from: CGVector(dx: 0.05, dy: 0.75), to: CGVector(dx: 0.25, dy: 0.75), makes: 2,
                                  "a stroke made after the clip ended, which goes on with the same block")
        take("highlighter")
        let highlighted = stroke(from: CGVector(dx: 0.36, dy: 0.45), to: CGVector(dx: 0.52, dy: 0.45), makes: 3,
                                 "a stroke made with the highlighter")
        shot("pad1-pen-and-highlighter")

        // 8. The eraser takes one whole stroke, and what is left is written to the block's file
        //    at once. Nothing brings it back. From an attached keyboard, Command-Shift-B covers
        //    the page and uncovers it while a tool that writes is in hand.
        take("eraser")
        rubOut(afterTheClip, leaves: 2, "rubbing out one stroke of three")
        XCTAssertTrue(eventually(within: 30) { areaSays == "2 strokes, 2 matched" },
                      "what is left after rubbing out is written to the block's file at once: \"\(areaSays)\"")
        keys("z")
        XCTAssertFalse(eventually(within: 4) { areaSays != "2 strokes, 2 matched" },
                       "Command-Z brings nothing back: \"\(areaSays)\"")
        take("pen")
        keys("b", withShift: true)
        let cover = element("cover")
        if cover.waitForExistence(timeout: 15) {
            XCTAssertTrue(screenIsEntirelyBlack(), "Command-Shift-B covers the page, the handwriting and the tools")
            keys("b", withShift: true)
            if !eventually(within: 20, { !cover.exists }) {
                XCTFail("Command-Shift-B covered the page but did not bring it back")
                if cover.exists {
                    cover.doubleTap()
                }
            }
            XCTAssertTrue(button("hide").waitForExistence(timeout: 60), "the page is back")
            XCTAssertTrue(eventually(within: 30) { areaSays == "2 strokes, 2 matched" },
                          "the handwriting is as it was after the keyboard's cover: \"\(areaSays)\"")
        } else {
            // A simulator with no keyboard attached may never pass the keys on. That is not the
            // app's doing, so it is written down for whoever reads the run, and the walk goes on.
            record("pad1-keyboard-shortcut", "Command-Shift-B did not cover the page in this run, so that shortcut was not checked while a tool that writes was in hand. A simulator with no keyboard attached may not pass the keys on to the app.")
            describeScreen("pad1-no-cover-from-the-keyboard")
        }

        // 9. The rest is rubbed out and Done is tapped: the block is gone, with nothing left on
        //    the page for it. (The script's list of files shows whether its two files went too.)
        take("eraser")
        rubOut(duringTheClip, leaves: 1, "rubbing out the second stroke")
        rubOut(highlighted, leaves: 0, "rubbing out the last stroke")
        press(button("ink-done"), "ink-done")
        XCTAssertTrue(eventually(within: 30) { areaSays == "0 strokes" && !button("ink-done").exists },
                      "Done on a block with nothing left in it clears the writing area: \"\(areaSays)\"")
        XCTAssertLessThanOrEqual(inkRows.count, 2, "an emptied block leaves no row on the page")
        if finishedClip.exists {
            if let last = lowestInkRow() {
                XCTAssertLessThan(last.frame.minY, finishedClip.frame.minY,
                                  "the clip is still the last thing on the page: the emptied block left nothing after it")
            }
        } else {
            XCTFail("the finished clip was not in view above the writing area, so the walk could not see what follows it")
            describeScreen("pad1-emptied-block")
        }
        shot("pad1-emptied-block-gone")

        // 10. Two strokes, then Hide: nothing can be seen, a finger dragged over the cover writes
        //     nothing, and a double tap brings everything back as it was.
        take("pen")
        stroke(from: CGVector(dx: 0.05, dy: 0.20), to: CGVector(dx: 0.30, dy: 0.20), makes: 1, "the first stroke of a new block")
        stroke(from: CGVector(dx: 0.05, dy: 0.60), to: CGVector(dx: 0.30, dy: 0.60), makes: 2, "its second stroke")
        XCTAssertTrue(eventually(within: 30) { areaSays == "2 strokes, 2 matched" },
                      "the two strokes are in the block's file: \"\(areaSays)\"")
        let underTheCover = roomToWrite(reachingTheFoot: true)?.room
        press(button("hide"), "hide")
        if cover.waitForExistence(timeout: 60) {
            XCTAssertTrue(screenIsEntirelyBlack(), "nothing of the page, the handwriting or the tools can be seen")
            shot("pad1-hidden")
            // Across the middle of the cover, and then across the place where the writing area lies under it.
            cover.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: cover.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))
            if let under = underTheCover, cover.exists {
                let corner = cover.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                let origin = cover.frame.origin
                let height = under.minY + 0.3 * under.height - origin.y
                corner.withOffset(CGVector(dx: under.minX + 0.55 * under.width - origin.x, dy: height))
                    .press(forDuration: 0.1,
                           thenDragTo: corner.withOffset(CGVector(dx: under.minX + 0.9 * under.width - origin.x, dy: height)))
            }
            if cover.exists {
                cover.doubleTap()
            }
        } else {
            XCTFail("Hide did not cover the page")
        }
        XCTAssertTrue(button("hide").waitForExistence(timeout: 60), "a double tap brings the page back")
        XCTAssertTrue(eventually(within: 30) { areaSays == "2 strokes, 2 matched" },
                      "a finger dragged over the cover wrote nothing, and nothing was lost: \"\(areaSays)\"")
        XCTAssertTrue(isInHand("pen"), "the pen is still the tool in hand after the cover")

        // 11. The keyboard is taken up: the note field has the keyboard at once, the tools stand
        //     above it, and a note is typed. (That this closed the block is seen in the next
        //     step, with the keyboard out of the way: in landscape it leaves little of the page in view.)
        take("keyboard")
        if !noteFieldTakesKeyboard() {
            XCTFail("taking up the keyboard gives the note field the keyboard")
            press(element("note-field"), "note-field")
        }
        toolIsAboveTheKeyboard("keyboard", in: "margin layout")
        app.typeText("Then typed again.\n")
        shot("pad1-typing-after-writing")

        // 12. Both layouts show the block at the size it was written. The pen is taken up again
        //     first, which puts the keyboard away and leaves room to see the page.
        take("pen")
        let typed = note("Then typed again")
        XCTAssertTrue(typed.waitForExistence(timeout: 60), "what was typed after the handwriting is on the page")
        XCTAssertTrue(eventually(within: 30) { areaSays == "0 strokes" },
                      "taking up the keyboard closed the block, so the writing area is empty: \"\(areaSays)\"")
        _ = anInkRowIsInView(within: 10)
        let inTheMargin = inkRow(directlyAbove: typed)
        XCTAssertNotNil(inTheMargin, "the block closed by taking up the keyboard is on the page, just before the note typed after it")
        shot("pad1-margin-with-handwriting")
        press(button("layout-switch"), "layout-switch")
        XCTAssertTrue(eventually { words(element("layout-switch")).hasPrefix("Layout: plain page") }, "the plain page did not appear")
        XCTAssertTrue(typed.waitForExistence(timeout: 60), "the typed note is on the plain page")
        XCTAssertTrue(anInkRowIsInView(), "the handwriting is on the plain page")
        let onThePlainPage = inkRow(directlyAbove: typed)
        if let inTheMargin, let onThePlainPage {
            XCTAssertEqual(onThePlainPage.width, inTheMargin.width, accuracy: 2, "a block is as wide on the plain page as in the margin layout")
            XCTAssertEqual(onThePlainPage.height, inTheMargin.height, accuracy: 2, "a block is as tall on the plain page as in the margin layout")
        } else {
            XCTFail("the newest block was not in view in both layouts, just before the note typed after it, to be measured")
            describeScreen("pad1-block-in-both-layouts")
        }
        shot("pad1-plain-with-handwriting")

        // 13. The iPad is turned upright: every control can still be reached, with the keyboard
        //     up. A block on the page is tapped, which opens it in the writing area, and its row
        //     says it is being changed; a stroke is added; after Done the block is still on the
        //     page and no longer says so. (Where the stroke went in the block's record is for a
        //     person to read: the walk writes down where it drew it.)
        turn(to: .portrait, "upright")
        take("keyboard")
        _ = noteFieldTakesKeyboard()
        // Hide rides up with the keyboard: the controls are looked at once it has stopped.
        comesToRest("hide", within: 6)
        canAllBeReached(["photo", "video", "hide", "stop", "pause-resume",
                         "tool-pen", "tool-highlighter", "tool-eraser", "tool-keyboard"], "with the iPad held upright")
        shot("pad1-upright")
        if tapTheLowestInkRow() {
            let changing = inkRows.matching(NSPredicate(format: "value == %@", "being changed")).firstMatch
            XCTAssertTrue(changing.waitForExistence(timeout: 30), "the block that was tapped says it is being changed")
            XCTAssertTrue(eventually(within: 30) { (strokeCount ?? 0) > 0 },
                          "the writing area holds the strokes of the block that was tapped: \"\(areaSays)\"")
            let had = strokeCount ?? 0
            shot("pad1-upright-changing-a-block")
            let rowBefore = frame(of: changing)
            let areaBefore = frame("writing-area")
            XCTAssertFalse(rowBefore.isEmpty, "the row being changed has a frame before the stroke")
            if let added = stroke(from: CGVector(dx: 0.55, dy: 0.30), to: CGVector(dx: 0.80, dy: 0.30), makes: had + 1,
                                  "a stroke added to a block that was already on the page") {
                XCTAssertTrue(eventually(within: 40) { matchedCount == had + 1 },
                              "the changed block has been written and read back")
                // The walk may scroll to find room before drawing. Account for that move only.
                let rowAtTheStroke = rowBefore.offsetBy(dx: added.areaWas.minX - areaBefore.minX,
                                                       dy: added.areaWas.minY - areaBefore.minY)
                XCTAssertEqual(frame(of: changing), rowAtTheStroke, "saving the change does not move or resize its row")
                XCTAssertEqual(frame("writing-area").origin, added.areaWas.origin,
                               "saving the change does not move the writing area")
                record("pad1-stroke-added-upright", "With the iPad upright, a stroke was added to a block that then held \(strokes(had)). It was drawn from \(Int(added.from.x)), \(Int(added.from.y)) to \(Int(added.to.x)), \(Int(added.to.y)), in points from the top-left corner of the writing area as it stood on screen. The newest stroke of that block in session.json should have its box there.")
            }
            press(button("ink-done"), "ink-done")
            XCTAssertTrue(eventually(within: 30) { !changing.exists && inkRows.count > 0 },
                          "after Done the block is still on the page and no longer says it is being changed")
            shot("pad1-upright-after-changing")
        }

        // 14. Turned back on its side, put back in the layout it began in, and stopped.
        turn(to: .landscapeLeft, "on its side again")
        press(button("layout-switch"), "layout-switch")
        XCTAssertTrue(eventually { words(element("layout-switch")).hasPrefix("Layout: times in the margin") },
                      "the margin layout did not come back")
        stopSession()
        XCTAssertFalse(anything(saying: "Not finished").exists, "no session in the list is left unfinished")
    }

    /// The app is closed, three ways, while handwriting is open, and each time the handwriting
    /// is there when the app is opened again. Each part is a session of its own. Launched
    /// without a reset, so the three sessions join the earlier walks' for the checker.
    ///
    /// What none of the three parts can see is the session's own record (session.json): whether
    /// each stroke kept its time and its place on the audio. The script prints that record for a
    /// person to read, and the checker reads the folders.
    func testPad2ClosedWhileWriting() {
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-uiTesting"]
        launch()

        // Part one: closed while recording, a moment after a stroke.
        //
        // What it shows: the two strokes that had reached the block's file are there afterwards;
        // the session was put right and made complete as the app opened, and the list says so;
        // the block can be opened, added to and closed, and the session is complete again.
        // What it cannot show: whether the third stroke should have survived. The app writes a
        // block's file at most every two seconds, so a stroke made in the last moment may or may
        // not be in it; two or three strokes are both right. Which one this run got is written
        // down for whoever reads it.
        startSessionInTheMarginLayout()
        take("pen")
        stroke(from: CGVector(dx: 0.05, dy: 0.20), to: CGVector(dx: 0.30, dy: 0.20), makes: 1, "the first stroke")
        stroke(from: CGVector(dx: 0.05, dy: 0.45), to: CGVector(dx: 0.30, dy: 0.45), makes: 2, "the second stroke")
        XCTAssertTrue(eventually(within: 40) { areaSays == "2 strokes, 2 matched" },
                      "the first two strokes are in the block's file: \"\(areaSays)\"")
        let third = draw(from: CGVector(dx: 0.05, dy: 0.70), to: CGVector(dx: 0.30, dy: 0.70))
        let thirdShowed = eventually(within: 40) { strokeCount == 3 }
        app.terminate()                                                          // swiped away with a block open
        XCTAssertTrue(third != nil && thirdShowed, "the third stroke was drawn before the app was closed")
        launch()

        let notice = element("launch-notice")
        XCTAssertTrue(notice.waitForExistence(timeout: 60), "the list says what was put right")
        XCTAssertTrue(words(notice).contains("was still recording when the app was last closed"),
                      "the list says the session was still recording when the app was closed: \"\(words(notice))\"")
        let saidBroughtBack = anything(saying: "brought back in line").exists
        XCTAssertFalse(anything(saying: "Not finished").exists, "the session is complete without being opened")
        shot("pad2-list-after-being-closed-while-writing")
        press(button("dismiss-launch-notice"), "dismiss-launch-notice")
        press(button("session-row"), "the session that was cut off")
        XCTAssertTrue(button("close").waitForExistence(timeout: 90),
                      "a session that was recording when the app was closed opens complete, with Close and not Stop")
        XCTAssertTrue(anInkRowIsInView(), "the handwriting is on the page")
        XCTAssertEqual(inkRows.count, 1, "one block of handwriting, on the page once")
        shot("pad2-recovered-with-handwriting")
        if tapTheLowestInkRow() {
            var had = 0
            XCTAssertTrue(eventually(within: 40) {
                              had = strokeCount ?? 0
                              return had == 2 || had == 3
                          },
                          "the block holds the two strokes that were in its file, or all three: \"\(areaSays)\"")
            if had == 2 {
                XCTAssertFalse(saidBroughtBack, "nothing had to be brought back in line when the last stroke never reached the file")
            }
            record("pad2-strokes-after-being-closed", "Closed a moment after the third stroke: the block came back with \(strokes(had)). The list \(saidBroughtBack ? "said" : "did not say") that handwriting was brought back in line with what was saved.")
            stroke(from: CGVector(dx: 0.40, dy: 0.30), to: CGVector(dx: 0.60, dy: 0.30), makes: had + 1,
                   "a stroke added after coming back")
            XCTAssertTrue(eventually(within: 40) { strokeCount == had + 1 && matchedCount == had + 1 },
                          "every stroke of the block, old and new, is in its file and in the session's list: \"\(areaSays)\"")
            press(button("ink-done"), "ink-done")
            XCTAssertTrue(eventually(within: 40) { areaSays == "0 strokes" && inkRows.count == 1 },
                          "after Done the block is on the page once and the writing area is empty: \"\(areaSays)\"")
        }
        XCTAssertTrue(button("close").waitForExistence(timeout: 60), "with the block closed the session is complete again, and shows Close")
        leaveForTheList()

        // Part two: closed while recording was paused, with a block open.
        //
        // What it shows: a session that was paused is left alone as the app opens (the list has
        // nothing to say, and the session is still not finished); opened, it shows Stop; the block
        // holds exactly the two strokes that were in its file; nothing had to be put right.
        // What it cannot show: that the strokes, made while nothing was recording, have no place
        // on the audio in the record.
        startSessionInTheMarginLayout()
        take("pen")
        press(button("pause-resume"), "pause-resume")
        XCTAssertTrue(eventually { recorderState == "paused" }, "recording did not pause")
        stroke(from: CGVector(dx: 0.05, dy: 0.25), to: CGVector(dx: 0.30, dy: 0.25), makes: 1, "the first stroke made while paused")
        stroke(from: CGVector(dx: 0.05, dy: 0.60), to: CGVector(dx: 0.30, dy: 0.60), makes: 2, "the second stroke made while paused")
        XCTAssertTrue(eventually(within: 40) { areaSays == "2 strokes, 2 matched" },
                      "both strokes are in the block's file: \"\(areaSays)\"")
        app.terminate()                                                          // swiped away while paused
        launch()

        XCTAssertFalse(element("launch-notice").exists, "a session that was paused is not touched as the app opens, so the list has nothing to say")
        XCTAssertTrue(anything(saying: "Not finished").waitForExistence(timeout: 60), "the list says the paused session is not finished")
        shot("pad2-list-with-a-paused-session")
        press(button("session-row"), "the newest session")
        XCTAssertTrue(button("stop").waitForExistence(timeout: 90),
                      "a session that was paused when the app was closed opens unfinished, with Stop and not Close")
        XCTAssertEqual(recorderState, "paused", "it is still paused")
        XCTAssertFalse(anything(saying: "brought back in line").exists, "nothing had to be brought back in line: both strokes were saved")
        XCTAssertTrue(anInkRowIsInView(), "the handwriting is on the page")
        XCTAssertEqual(inkRows.count, 1, "one block of handwriting, on the page once")
        if tapTheLowestInkRow() {
            XCTAssertTrue(eventually(within: 40) { strokeCount == 2 }, "the block holds exactly the two strokes that were made: \"\(areaSays)\"")
            shot("pad2-paused-session-reopened")
            press(button("ink-done"), "ink-done")
            XCTAssertTrue(eventually(within: 40) { areaSays == "0 strokes" && inkRows.count == 1 },
                          "after Done the block is on the page once and the writing area is empty: \"\(areaSays)\"")
        }
        // Stopped properly this time.
        leaveForTheList()

        // Part three: the app is left the instant a stroke is made, and is closed three seconds later.
        //
        // What it shows: a stroke made a moment before the app is left is in the block's file
        // afterwards. Exactly that one stroke is there, and nothing had to be put right.
        // What it cannot show: that it was leaving the front that wrote it. The app also writes
        // a new block by itself within a second or two of its first stroke, and on a slow Mac
        // the walk cannot leave sooner than that. Nor can it show that the stroke kept its place
        // on the audio in the record.
        startSessionInTheMarginLayout()
        take("pen")
        let only = draw(from: CGVector(dx: 0.05, dy: 0.30), to: CGVector(dx: 0.30, dy: 0.30))
        let onlyShowed = eventually(within: 40) { strokeCount == 1 }
        XCUIDevice.shared.press(.home)                                           // left at once
        Thread.sleep(forTimeInterval: 3)
        app.terminate()
        XCTAssertTrue(only != nil && onlyShowed, "the one stroke was drawn before the app was left")
        launch()

        XCTAssertTrue(notice.waitForExistence(timeout: 60), "the list says what was put right")
        XCTAssertTrue(words(notice).contains("was still recording when the app was last closed"),
                      "the list says the session was still recording when the app was closed: \"\(words(notice))\"")
        XCTAssertFalse(anything(saying: "brought back in line").exists, "nothing had to be brought back in line: the stroke was written as the app was left")
        shot("pad2-list-after-being-left")
        press(button("dismiss-launch-notice"), "dismiss-launch-notice")
        press(button("session-row"), "the newest session")
        XCTAssertTrue(button("close").waitForExistence(timeout: 90),
                      "a session that was recording when the app was closed opens complete, with Close and not Stop")
        XCTAssertTrue(anInkRowIsInView(), "the stroke made just before the app was left is on the page")
        XCTAssertEqual(inkRows.count, 1, "one block of handwriting, on the page once")
        if tapTheLowestInkRow() {
            XCTAssertTrue(eventually(within: 40) { strokeCount == 1 }, "the block holds exactly the one stroke that was made: \"\(areaSays)\"")
            shot("pad2-left-at-once-reopened")
            press(button("ink-done"), "ink-done")
            XCTAssertTrue(eventually(within: 40) { areaSays == "0 strokes" && inkRows.count == 1 },
                          "after Done the block is on the page once and the writing area is empty: \"\(areaSays)\"")
        }
        XCTAssertTrue(button("close").waitForExistence(timeout: 60), "with the block closed the session is complete again, and shows Close")
        leaveForTheList()
        XCTAssertFalse(anything(saying: "Not finished").exists, "no session in the list is left unfinished")
    }

    /// A page with a typed note, a block of handwriting and a photo, in the dark appearance with
    /// the text size at its very largest, in both layouts: every control can still be reached and
    /// the handwriting is still on the page. (Whether the block's picture is still dark ink on
    /// white is for a person to see: the script prints it.) Launched without a reset.
    func testPad3LargestTextInTheDark() {
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-uiTesting", "-uiTestingDark", "-uiTestingDraftBounds",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch()
        shot("pad3-largest-text-list")
        startSessionInTheMarginLayout()
        guard button("tool-keyboard").waitForExistence(timeout: 60) else {
            XCTFail("an iPad offers typing and writing, but the tools are not on the session's screen")
            describeScreen("pad3-no-tools")
            stopSession()
            return
        }

        // Check the words in the field before Return. Once the pen is in hand and the keyboard
        // has gone, check the same words on the page.
        take("keyboard")
        let field = element("note-field")
        let text = "Large text."
        if !noteFieldTakesKeyboard() {
            press(field, "note-field")
        }
        field.typeText(text)
        XCTAssertTrue(eventually { typedSoFar == text }, "the whole note is in the field before Return: \"\(typedSoFar)\"")
        XCTAssertTrue(eventually {
            let line = field.label.split(separator: "|")
            guard line.count == 3, let top = Double(line[1]), let bottom = Double(line[2]) else { return false }
            // Stop and the title fill the strip's height. The location label can be shorter.
            let header = max(frame("session-title").maxY, frame("stop").maxY)
            return header > 0 && top >= Double(header) - 1 && bottom <= Double(keyboardTop) + 1
        }, "the full draft line is visible below the header and above the keyboard: \(field.label)")
        shot("pad3-largest-text-typing")
        field.typeText("\n")
        take("pen")
        XCTAssertTrue(eventually { words(note(text)) == text }, "the whole typed note is on the page")

        // One block of two strokes, closed with Done; then a photo.
        stroke(from: CGVector(dx: 0.05, dy: 0.25), to: CGVector(dx: 0.30, dy: 0.25), makes: 1, "the first stroke")
        stroke(from: CGVector(dx: 0.05, dy: 0.60), to: CGVector(dx: 0.30, dy: 0.60), makes: 2, "the second stroke")
        press(button("ink-done"), "ink-done")
        XCTAssertTrue(eventually(within: 40) { areaSays == "0 strokes" }, "Done empties the writing area: \"\(areaSays)\"")
        XCTAssertTrue(anInkRowIsInView(), "Done puts the block on the page")
        XCTAssertEqual(inkRows.count, 1, "one block of handwriting, on the page once")
        press(button("photo"), "photo")
        XCTAssertTrue(element("photo-row").waitForExistence(timeout: 60), "the photo is on the page")

        // The margin layout.
        let controls = ["photo", "video", "hide", "stop", "pause-resume", "layout-switch",
                        "tool-pen", "tool-highlighter", "tool-eraser", "tool-keyboard"]
        XCTAssertTrue(anInkRowIsInView(within: 6), "the handwriting is on the page in the margin layout")
        canAllBeReached(controls, "in the margin layout, in the dark, with the largest text")
        shot("pad3-largest-text-margin")

        // The plain page.
        press(button("layout-switch"), "layout-switch")
        XCTAssertTrue(eventually { words(element("layout-switch")).hasPrefix("Layout: plain page") }, "the plain page did not appear")
        XCTAssertTrue(anInkRowIsInView(within: 6), "the handwriting is on the plain page")
        canAllBeReached(controls, "on the plain page, in the dark, with the largest text")
        shot("pad3-largest-text-plain")

        stopSession()
        XCTAssertFalse(anything(saying: "Not finished").exists, "no session in the list is left unfinished")
    }

    /// The first drawing reached disk after Stop, before its picture or page row was written.
    func testPad4RecoversTheFirstDrawing() {
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-uiTesting", "-uiTestingSeedOrphanInk"]
        launch()

        let notice = element("launch-notice")
        guard notice.waitForExistence(timeout: 60) else {
            XCTFail("the list did not report the recovered handwriting")
            return
        }
        XCTAssertTrue(words(notice).contains("was brought back in line with what was saved"))
        shot("pad4-first-drawing-recovered")
        press(button("dismiss-launch-notice"), "dismiss-launch-notice")

        let row = app.buttons.matching(identifier: "session-row")
            .matching(NSPredicate(format: "label CONTAINS %@", "Handwriting saved before its page")).firstMatch
        guard press(row, "the recovered session") else { return }
        XCTAssertTrue(button("close").waitForExistence(timeout: 90), "a recovered block leaves the stopped session complete")
        XCTAssertTrue(anInkRowIsInView(), "the first drawing is on the page")
        XCTAssertEqual(inkRows.count, 1, "the recovered block is on the page once")
        shot("pad4-first-drawing-page")
        if tapTheLowestInkRow() {
            XCTAssertTrue(eventually(within: 40) { strokeCount == 3 }, "the rebuilt block still has all three original strokes")
            press(button("ink-done"), "ink-done")
        }
        leaveForTheList()
    }
}
