import XCTest
@testable import ScrivnerCore

final class InkAreaTests: XCTestCase {
    func testTheAreaGrowsByAStepWhenInkComesNearItsBottom() {
        XCTAssertEqual(InkArea.height(now: 240, inkBottom: 150), 240)
        XCTAssertEqual(InkArea.height(now: 240, inkBottom: 160), 240)
        XCTAssertEqual(InkArea.height(now: 240, inkBottom: 161), 400)
        XCTAssertEqual(InkArea.height(now: 240, inkBottom: 500), 720)
    }

    func testTheAreaNeverShrinks() {
        XCTAssertEqual(InkArea.height(now: 560, inkBottom: 10), 560)
    }

    func testTheAreaNeverGrowsPastItsCeiling() {
        XCTAssertEqual(InkArea.height(now: 1200, inkBottom: 1190), 1200)
        XCTAssertEqual(InkArea.height(now: 240, inkBottom: 5000), 1200)
        XCTAssertEqual(InkArea.height(now: 1040, inkBottom: 1000), 1200)
    }

    func testTheAreaIsFullOnlyAtTheCeilingWithInkNearTheBottom() {
        XCTAssertTrue(InkArea.isFull(height: 1200, inkBottom: 1121))
        XCTAssertFalse(InkArea.isFull(height: 1200, inkBottom: 1120))
        XCTAssertFalse(InkArea.isFull(height: 1040, inkBottom: 1039))
    }

    func testAPictureRunsFromTheCornerToJustPastTheInk() {
        let size = InkArea.pictureSize(strokes: [[12, 40.5, 180, 22], [12, 70, 96, 20]])
        XCTAssertEqual(size.width, 204)
        XCTAssertEqual(size.height, 102)
    }

    func testAPictureIsAWholeNumberOfPoints() {
        let size = InkArea.pictureSize(strokes: [[10.2, 10.2, 100.3, 50.1]])
        XCTAssertEqual(size.width, 123)      // 110.5 + 12, rounded up
        XCTAssertEqual(size.height, 73)      // 60.3 + 12, rounded up
    }

    func testAPictureIsNeverSmallerThanATouchTarget() {
        let dot = InkArea.pictureSize(strokes: [[2, 2, 3, 3]])
        XCTAssertEqual(dot.width, 44)
        XCTAssertEqual(dot.height, 44)
        let none = InkArea.pictureSize(strokes: [])
        XCTAssertEqual(none.width, 44)
        XCTAssertEqual(none.height, 44)
    }

    func testBrokenBoundsAreIgnored() {
        let size = InkArea.pictureSize(strokes: [[12, 40, 180], [.nan, 0, 10, 10], [0, 0, .infinity, 10], [12, 40, 100, 20]])
        XCTAssertEqual(size.width, 124)
        XCTAssertEqual(size.height, 72)
    }

    func testInkThatStartsLeftOfOrAboveTheCanvasStillCountsFromTheCorner() {
        // A stroke's box can start a little outside the canvas, since the box includes the ink's width.
        let size = InkArea.pictureSize(strokes: [[-3, -2, 60, 60]])
        XCTAssertEqual(size.width, 69)
        XCTAssertEqual(size.height, 70)
    }
}
