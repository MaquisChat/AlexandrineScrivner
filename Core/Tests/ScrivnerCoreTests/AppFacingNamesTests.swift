import XCTest
import ScrivnerCore

// This file imports the package the way the app does, without the test-only view of its insides,
// so it fails to compile if something the app calls stops being open to it.

/// What the app, and not only Core, has to be able to ask.
final class AppFacingNamesTests: XCTestCase {
    /// The app redraws a handwriting block's picture from its drawing when a session is opened.
    /// It must never read or write through a path that leads out of the session's folder, and it
    /// asks the same question Core asks before it opens a listed file.
    func testTheAppCanAskWhetherAListedPathStaysInsideTheFolder() {
        XCTAssertTrue(Manifest.isTidyRelativePath("ink/ink-0001.png"))
        XCTAssertTrue(Manifest.isTidyRelativePath("ink/ink-0001.drawing"))
        XCTAssertFalse(Manifest.isTidyRelativePath("../ink-0001.png"))
        XCTAssertFalse(Manifest.isTidyRelativePath("/ink/ink-0001.png"))
        XCTAssertFalse(Manifest.isTidyRelativePath("ink/.hidden.png"))
        XCTAssertFalse(Manifest.isTidyRelativePath("ink//ink-0001.png"))
        XCTAssertFalse(Manifest.isTidyRelativePath(""))
    }
}
