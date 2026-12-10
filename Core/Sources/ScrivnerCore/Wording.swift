import Foundation

/// How clock times are shown, following the device's own setting.
public enum ClockStyle: Sendable {
    case twentyFourHour, twelveHour
}

/// The words and number forms the app shows, in one place so the page, `notes.md` and the
/// screens all say the same thing.
public enum Wording {
    private static func two(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }

    /// The clock time at that offset: `10:43` or `10:43 am`. Seconds are not shown.
    public static func clock(_ instant: Instant, offset: UTCOffset, style: ClockStyle) -> String {
        let local = LocalClock(instant, offset: offset)
        switch style {
        case .twentyFourHour:
            return "\(two(local.hour)):\(two(local.minute))"
        case .twelveHour:
            let hour = local.hour % 12 == 0 ? 12 : local.hour % 12
            return "\(hour):\(two(local.minute)) \(local.hour < 12 ? "am" : "pm")"
        }
    }

    /// `UTC+5:45`, `UTC-9:30`, `UTC+0`, `UTC+1`.
    public static func zone(_ offset: UTCOffset) -> String {
        let magnitude = abs(offset.seconds)
        let hours = magnitude / 3600
        let minutes = (magnitude % 3600) / 60
        return "UTC\(offset.seconds < 0 ? "-" : "+")\(hours)" + (minutes == 0 ? "" : ":\(two(minutes))")
    }

    /// What a marker says on the page.
    public static func marker(_ type: MarkerType, detail: String?) -> String {
        switch type {
        case .recordingStarted: return "Recording started"
        case .paused: return "Paused"
        case .resumed: return "Resumed"
        case .stopped: return "Stopped"
        case .interrupted:
            guard let detail else { return "Interrupted" }
            return detail == "crash-recovered" ? "Interrupted (the app was closed unexpectedly)" : "Interrupted (\(detail))"
        case .locationOff: return "Location off"
        case .locationOn: return "Location on"
        case .clipEnded:
            switch detail {
            case "background": return "Video clip ended: the app left the screen"
            case "lock": return "Video clip ended: the screen locked"
            case "interruption": return "Video clip ended: an interruption"
            case "crash-recovered": return "Video clip ended when the app was closed unexpectedly"
            case "not-saved": return "Video clip not saved"
            default: return "Video clip ended"
            }
        }
    }

    /// A length to the nearest second: `0:48`, `12:07`, `1:02:03`.
    public static func length(milliseconds: Int) -> String {
        let seconds = max(0, Int((Double(milliseconds) / 1000).rounded()))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours > 0 {
            return "\(hours):\(two(minutes)):\(two(seconds % 60))"
        }
        return "\(minutes):\(two(seconds % 60))"
    }
}

public extension SessionNotice {
    /// The sentence shown to the owner.
    var text: String {
        switch self {
        case .couldNotSave(let reason): return "The session could not be saved just now: \(reason). It will be tried again."
        case .couldNotRecord(let reason): return "Recording could not start: \(reason). It will start as soon as it can."
        case .couldNotTakePhoto(let reason): return reason
        case .filesMissing(let files):
            return "\(files.count == 1 ? "One file" : "\(files.count) files") this session listed \(files.count == 1 ? "is" : "are") no longer in its folder and \(files.count == 1 ? "has" : "have") been taken off the page: \(files.joined(separator: ", "))."
        case .filesNotListed(let files):
            return "\(files.count == 1 ? "One file" : "\(files.count) files") in this session's folder \(files.count == 1 ? "is" : "are") not on its page (saved just before the app was closed): \(files.joined(separator: ", ")). You can find \(files.count == 1 ? "it" : "them") in the Files app."
        case .clipEnded(let reason):
            switch reason {
            case .background: return "The video clip ended when the app left the screen. It was not started again."
            case .lock: return "The video clip ended when the screen locked. It was not started again."
            case .interruption: return "The video clip ended because of an interruption. It was not started again."
            case .user, .stop: return "The video clip ended."
            }
        case .inkRepaired:
            return "Some handwriting was brought back in line with what was saved."
        case .inkNotSaved:
            return "The latest handwriting could not be saved. It will be tried again."
        case .clipNotSaved: return "The video clip could not be saved and is not on the page."
        case .clipCutShort: return "The video clip stopped because of a problem. What was recorded before that has been kept, but it may not play."
        case .recovered(let dropped), .clipRecovered(let dropped):
            let opening: String
            if case .clipRecovered = self {
                opening = "The app was closed while this session was making a video clip."
            } else {
                opening = "The app was closed while this session was recording."
            }
            if dropped.isEmpty {
                return "\(opening) Everything saved up to then has been kept."
            }
            return "\(opening) \(dropped.count == 1 ? "One file" : "\(dropped.count) files") had not been saved and could not be kept: \(dropped.joined(separator: ", "))."
        }
    }
}
