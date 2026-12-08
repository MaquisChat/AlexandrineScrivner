import Foundation

// The few things the session controller needs from the device. In the app each is a thin adapter
// around one of Apple's frameworks; in tests each is a fake. Nothing here imports those frameworks.

/// The device's clocks: the monotonic one that audio is stamped on, the wall clock and the time zone.
public protocol SessionClock: AnyObject {
    func now() -> Moment
}

/// The microphone, writing one audio file at a time.
public protocol AudioRecording: AnyObject {
    /// Starts writing a new audio file. Throws if the microphone cannot be had.
    ///
    /// Returns the moment the first sound in the file was captured, on the same clocks as
    /// `SessionClock`, so that positions on the audio are counted from where the audio really
    /// begins and not from when it was asked for. Nil if the recorder cannot say; the moment the
    /// call returned is then used.
    func start(writingTo url: URL) throws -> Moment?
    /// Stops and returns the finished file's own length in milliseconds, or nil if it cannot be read.
    func stop() -> Int?
}

/// One reading from the location chip.
public struct LocationFix: Equatable, Sendable {
    public var lat: Double
    public var lon: Double
    public var alt: Double?
    /// In metres. Negative means the reading is not valid.
    public var horizontalAccuracyM: Double
    /// In metres. Negative or nil means the altitude is not valid.
    public var verticalAccuracyM: Double?
    public var at: Instant

    public init(lat: Double, lon: Double, alt: Double?, horizontalAccuracyM: Double, verticalAccuracyM: Double?, at: Instant) {
        self.lat = lat
        self.lon = lon
        self.alt = alt
        self.horizontalAccuracyM = horizontalAccuracyM
        self.verticalAccuracyM = verticalAccuracyM
        self.at = at
    }
}

public protocol LocationProviding: AnyObject {
    /// The most recent reading, if there has been one.
    var latest: LocationFix? { get }
}

/// Decides what place, if any, is stamped on something.
public enum Place {
    /// A reading older than this is not where the device is now.
    public static let freshForMs: Int64 = 60_000

    /// The place to stamp, or nil: location is off, there is no reading, the reading is not valid,
    /// or it is older than a minute. An altitude that is not valid is left out.
    public static func stamp(from fix: LocationFix?, enabled: Bool, now: Instant) -> GeoPoint? {
        guard enabled, let fix else { return nil }
        guard fix.horizontalAccuracyM >= 0, fix.horizontalAccuracyM.isFinite,
              fix.lat.isFinite, fix.lon.isFinite,
              (-90.0...90.0).contains(fix.lat), (-180.0...180.0).contains(fix.lon) else { return nil }
        guard abs(now.millisecondsSince1970 - fix.at.millisecondsSince1970) <= freshForMs else { return nil }
        var altitude: Double?
        if let alt = fix.alt, alt.isFinite, let vertical = fix.verticalAccuracyM, vertical >= 0 {
            altitude = alt
        }
        return GeoPoint(lat: fix.lat, lon: fix.lon, alt: altitude, accuracyM: fix.horizontalAccuracyM)
    }
}

/// Everything the camera needs to shoot one video clip for a session: where to write it, the
/// moment and place to write inside it, and whether it may have sound. Made by
/// `SessionController.prepareClip()`, and answered exactly once with `clipEnded` or `clipFailed`.
public struct ClipRequest: Equatable, Sendable {
    /// The clip's path as `session.json` will list it.
    public let file: String
    /// Where to write the file.
    public let url: URL
    /// When the owner asked for the clip.
    public let moment: Moment
    /// The place to write inside the file, or nil for none.
    public let place: GeoPoint?
    /// Whether the clip may have sound: true only if audio was being recorded when it was asked for.
    public let sound: Bool
}

/// Everything the camera needs to take one photo for a session: where to write it, and the
/// moment and place to write inside it. Made by `SessionController.preparePhoto()`.
public struct PhotoRequest: Equatable, Sendable {
    /// The photo's path as `session.json` will list it.
    public let file: String
    /// Where to write the file.
    public let url: URL
    /// When the shutter was pressed.
    public let moment: Moment
    /// The place to write inside the file, or nil for none.
    public let place: GeoPoint?
}

// MARK: - Handwriting

/// The two files of one handwriting block, as paths inside the session folder. They are resolved
/// against the session's folder at every write, because the folder can be renamed under an open block.
public struct InkFiles: Equatable, Sendable {
    /// The block as a picture, for example `ink/ink-0001.png`.
    public let picture: String
    /// The same strokes as drawing data, for example `ink/ink-0001.drawing`.
    public let data: String

    public init(picture: String, data: String) {
        self.picture = picture
        self.data = data
    }
}

/// One stroke of a block, as the app reports it after writing the block's files.
public enum InkMark: Equatable, Sendable {
    /// A stroke the session already lists, by its place in the block's list of strokes.
    case kept(Int)
    /// A stroke made since. `began` is when it began: its `wall` is the stroke's own start time as
    /// the drawing data keeps it, its `host` the steady clock when drawing began. `bounds` is its
    /// box on the block's canvas.
    case new(began: Moment, bounds: [Double])
    /// A stroke that is in the drawing data but not in the session's list (the app was closed
    /// between writing the two). It keeps its time and has no place on the audio.
    case found(at: Instant, bounds: [Double])
}

/// A stroke as the drawing data describes it: when it began, its box on the block's canvas, and
/// when it ended if the data can say.
public struct InkFound: Equatable, Sendable {
    public let at: Instant
    public let bounds: [Double]
    public let ended: Instant?

    public init(at: Instant, bounds: [Double], ended: Instant? = nil) {
        self.at = at
        self.bounds = bounds
        self.ended = ended
    }
}

/// Pairs the strokes in a block's drawing data with the strokes the session lists for it.
///
/// A stroke's time is kept in both places, so they are paired by time. This needs no table of its
/// own that could be lost, and it still works after the app was closed between writing the two.
public enum InkMatch {
    /// Two times this close are the same stroke: the drawing data keeps a fraction of a
    /// millisecond that the session does not.
    public static let toleranceMs: Int64 = 2

    /// One mark for each stroke of the drawing, in drawing order. `new` gives, for a stroke made in
    /// this run, the moment it began; its time is replaced by the stroke's own. It is asked by the
    /// stroke itself and never by the stroke's place in the drawing, which changes whenever an
    /// earlier stroke is erased.
    public static func marks(drawing: [InkFound], listed: [InkStroke], new: (InkFound) -> Moment? = { _ in nil }) -> [InkMark] {
        var used = Set<Int>()
        return drawing.map { stroke in
            let match = listed.indices.first { candidate in
                !used.contains(candidate)
                    && abs(listed[candidate].at.millisecondsSince1970 - stroke.at.millisecondsSince1970) <= toleranceMs
            }
            if let match {
                used.insert(match)
                return .kept(match)
            }
            if let began = new(stroke) {
                return .new(began: Moment(host: began.host, wall: stroke.at, utcOffset: began.utcOffset, timeZone: began.timeZone),
                            bounds: stroke.bounds)
            }
            return .found(at: stroke.at, bounds: stroke.bounds)
        }
    }
}
