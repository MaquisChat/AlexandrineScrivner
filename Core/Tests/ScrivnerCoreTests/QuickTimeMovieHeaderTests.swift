import Foundation
import XCTest
@testable import ScrivnerCore

final class QuickTimeMovieHeaderTests: XCTestCase {
    private func bigEndian<T: FixedWidthInteger>(_ value: T) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private func atom(_ type: String, _ contents: Data, extended: Bool = false) -> Data {
        let name = Data(type.utf8)
        if extended {
            return bigEndian(UInt32(1)) + name + bigEndian(UInt64(contents.count + 16)) + contents
        }
        return bigEndian(UInt32(contents.count + 8)) + name + contents
    }

    private func movieHeader<T: FixedWidthInteger>(version: UInt8, creationDate: T) -> Data {
        // Give the rest of the header a distinct pattern so moving or rewriting it is visible.
        let length = version == 0 ? 100 : 112
        return Data([version, 0, 0, 0]) + bigEndian(creationDate)
            + Data(repeating: 0x42, count: length - 4 - MemoryLayout<T>.size)
    }

    private func withMovie(_ bytes: Data, _ check: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("movie-header-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        try bytes.write(to: url)
        try check(url)
    }

    func testUpdatesOnlyVersionZeroCreationDateEvenWhenLastFragmentWasCutOff() throws {
        let time = Instant(millisecondsSince1970: 946_684_800_999)
        // The app was cut off while writing an atom after the complete movie header.
        let tail = atom("moof", Data([1, 2, 3])) + bigEndian(UInt32(99)) + Data("mdat".utf8) + Data([4, 5])
        func movie(creationDate: UInt32) -> Data {
            atom("ftyp", Data("qt  ".utf8)) + atom("moov", atom("free", Data())
                + atom("mvhd", movieHeader(version: 0, creationDate: creationDate))) + tail
        }

        try withMovie(movie(creationDate: 1)) { url in
            XCTAssertTrue(try QuickTimeMovieHeader.setCreationDate(in: url, to: time))
            XCTAssertEqual(try Data(contentsOf: url), movie(creationDate: 3_029_529_600))
            XCTAssertTrue(try QuickTimeMovieHeader.setCreationDate(in: url, to: time))
            XCTAssertEqual(try Data(contentsOf: url), movie(creationDate: 3_029_529_600))
        }
    }

    func testUpdatesVersionOneWithExtendedAtomSizes() throws {
        let time = Instant(millisecondsSince1970: 4_500_000_123_999)
        func movie(creationDate: UInt64) -> Data {
            atom("moov", atom("mvhd", movieHeader(version: 1, creationDate: creationDate), extended: true), extended: true)
        }

        try withMovie(movie(creationDate: 1)) { url in
            XCTAssertTrue(try QuickTimeMovieHeader.setCreationDate(in: url, to: time))
            XCTAssertEqual(try Data(contentsOf: url), movie(creationDate: 6_582_844_923))
        }
    }

    func testFloorsSecondsBeforeUnixEpochInAnAtomExtendingToEndOfFile() throws {
        let movie = bigEndian(UInt32(0)) + Data("moov".utf8)
        func header(creationDate: UInt32) -> Data {
            atom("mvhd", movieHeader(version: 0, creationDate: creationDate))
        }

        try withMovie(movie + header(creationDate: 1)) { url in
            XCTAssertTrue(try QuickTimeMovieHeader.setCreationDate(in: url, to: Instant(millisecondsSince1970: -1)))
            XCTAssertEqual(try Data(contentsOf: url), movie + header(creationDate: 2_082_844_799))
        }
    }

    func testRejectsBadBoundsAndUnsupportedHeadersWithoutWriting() throws {
        let header = atom("mvhd", movieHeader(version: 0, creationDate: UInt32(1)))
        let movies = [
            atom("mdat", header),
            atom("moov", Data(header.prefix(12))) + header.dropFirst(12),
            atom("moov", bigEndian(UInt32(1)) + Data("mvhd".utf8) + bigEndian(UInt64.max)),
            atom("moov", bigEndian(UInt32(4)) + Data("mvhd".utf8)),
            atom("moov", atom("mvhd", movieHeader(version: 2, creationDate: UInt64(1)))),
            atom("moov", atom("mvhd", Data(repeating: 0, count: 12))),
        ]
        for (index, movie) in movies.enumerated() {
            try withMovie(movie) { url in
                XCTAssertFalse(try QuickTimeMovieHeader.setCreationDate(in: url, to: Instant(millisecondsSince1970: 0)),
                               "malformed movie \(index)")
                XCTAssertEqual(try Data(contentsOf: url), movie)
            }
        }
    }

    func testRejectsDatesOutsideVersionZeroRangeWithoutWriting() throws {
        let movie = atom("moov", atom("mvhd", movieHeader(version: 0, creationDate: UInt32(1))))
        try withMovie(movie) { url in
            for milliseconds: Int64 in [-2_082_844_800_001, 4_500_000_123_999] {
                XCTAssertFalse(try QuickTimeMovieHeader.setCreationDate(in: url, to: Instant(millisecondsSince1970: milliseconds)))
                XCTAssertEqual(try Data(contentsOf: url), movie)
            }
        }
    }
}
