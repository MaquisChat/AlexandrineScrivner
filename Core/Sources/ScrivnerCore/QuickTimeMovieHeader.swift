import Foundation

/// The native movie header stores its creation time as whole seconds since 1904 in UTC. This
/// is separate from the Apple creation tag, which also says the local offset.
public enum QuickTimeMovieHeader {
    /// Sets just the creation time in the movie header. False means it cannot be written in
    /// this file's header. I/O errors are thrown. Use after the writer has stopped so a clip's
    /// checksum can be taken afterwards.
    public static func setCreationDate(in url: URL, to time: Instant) throws -> Bool {
        let ms = time.millisecondsSince1970
        let seconds = ms / 1_000 - (ms % 1_000 < 0 ? 1 : 0) + 2_082_844_800
        guard seconds >= 0, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { return false }

        let file = try FileHandle(forUpdating: url)
        defer { try? file.close() }
        let end = try file.seekToEnd()
        guard let movie = try contents(of: "moov", in: 0..<end, file: file),
              let header = try contents(of: "mvhd", in: movie, file: file),
              header.upperBound > header.lowerBound,
              let version = try read(file, at: header.lowerBound, count: 1)?.first else { return false }

        let payloadSize = header.upperBound - header.lowerBound
        let date: Data
        switch version {
        case 0:
            guard payloadSize >= 100, let value = UInt32(exactly: seconds) else { return false }
            date = withUnsafeBytes(of: value.bigEndian) { Data($0) }
        case 1:
            guard payloadSize >= 112 else { return false }
            date = withUnsafeBytes(of: UInt64(seconds).bigEndian) { Data($0) }
        default:
            return false
        }

        // The date follows the version and flags. Keep the file the same size and leave the
        // other header fields and all the fragments exactly as the writer left them.
        let offset = header.lowerBound + 4
        guard let old = try read(file, at: offset, count: date.count) else { return false }
        if old != date {
            try file.seek(toOffset: offset)
            try file.write(contentsOf: date)
        }
        return true
    }

    /// Finds a direct child by its atom type, skipping past atom contents. A fragment after
    /// the movie header may still be incomplete if the app was cut off during writing.
    private static func contents(of type: String, in parent: Range<UInt64>, file: FileHandle) throws -> Range<UInt64>? {
        var offset = parent.lowerBound
        while parent.upperBound - offset >= 8 {
            let remaining = parent.upperBound - offset
            guard let header = try read(file, at: offset, count: 8) else { return nil }
            var headerSize: UInt64 = 8
            var size = number(header.prefix(4))
            if size == 1 {
                headerSize = 16
                guard remaining >= headerSize, let extended = try read(file, at: offset + 8, count: 8) else { return nil }
                size = number(extended)
            } else if size == 0 {
                size = remaining
            }
            guard size >= headerSize, size <= remaining else { return nil }
            let end = offset + size
            if header.suffix(4).elementsEqual(type.utf8) {
                return (offset + headerSize)..<end
            }
            offset = end
        }
        return nil
    }

    private static func read(_ file: FileHandle, at offset: UInt64, count: Int) throws -> Data? {
        try file.seek(toOffset: offset)
        guard let data = try file.read(upToCount: count), data.count == count else { return nil }
        return data
    }

    private static func number(_ bytes: Data) -> UInt64 {
        bytes.reduce(0) { ($0 << 8) | UInt64($1) }
    }
}
