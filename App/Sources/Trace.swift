import Foundation

/// A line-by-line record of what the app did, kept only in the simulator, for working out a
/// failed walkthrough on a Mac that nobody can look at. `tools/mac-walkthrough.sh` prints it.
/// It never holds anything the owner wrote, only what happened and when. On a real phone or
/// iPad every call here does nothing, and no file is made.
enum Trace {
    /// Adds a line, with the time to the millisecond.
    static func note(_ line: @autoclosure () -> String) {
        #if targetEnvironment(simulator)
        Recorder.shared.write(line())
        #endif
    }

    /// Begins watching whether the main thread still answers. Called once, as the app starts.
    static func begin() {
        #if targetEnvironment(simulator)
        Recorder.shared.write("launched: \(ProcessInfo.processInfo.arguments.dropFirst().joined(separator: " "))")
        Recorder.shared.watchTheMainThread()
        Recorder.shared.watchTheKeyboard()
        #endif
    }

    /// A time, written the way each line's own time is: hours, minutes, seconds, milliseconds (UTC).
    static func clock(ms: Int64) -> String {
        let whole = Int(ms / 1000)
        return String(format: "%02d:%02d:%02d.%03d", (whole / 3600) % 24, (whole / 60) % 60, whole % 60, Int(ms % 1000))
    }
}

#if targetEnvironment(simulator)
private final class Recorder: @unchecked Sendable {
    static let shared = Recorder()

    private let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("walk-trace.txt")
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "scrivner.trace")
    private var watchdog: DispatchSourceTimer?
    // Used on `queue` only.
    private var lastAnswer = ProcessInfo.processInfo.systemUptime
    private var lastCheck = ProcessInfo.processInfo.systemUptime
    private var waiting = false
    private var saidSo = false
    private var observers: [NSObjectProtocol] = []

    /// A line each time the keyboard comes or goes, and each time the app stops or starts being
    /// the one in front, so that a walk which finds the keyboard gone can say when it went. The
    /// notices are asked for by the names the system gives them, which is all this file needs
    /// of the screen's side of the app.
    func watchTheKeyboard() {
        let watched = [
            ("UIKeyboardDidShowNotification", "keyboard: up"),
            ("UIKeyboardWillHideNotification", "keyboard: going down"),
            ("UIKeyboardDidHideNotification", "keyboard: down"),
            ("UIApplicationWillResignActiveNotification", "app: no longer in front"),
            ("UIApplicationDidBecomeActiveNotification", "app: in front"),
        ]
        for (name, words) in watched {
            observers.append(NotificationCenter.default.addObserver(
                forName: Notification.Name(name), object: nil, queue: nil) { [weak self] _ in
                    self?.write(words)
                })
        }
    }

    func write(_ line: String) {
        let now = Date()
        let seconds = now.timeIntervalSince1970
        let whole = Int(seconds)
        let stamp = String(format: "%02d:%02d:%02d.%03d", (whole / 3600) % 24, (whole / 60) % 60, whole % 60,
                           Int((seconds - Double(whole)) * 1000))
        guard let data = "\(stamp) \(line)\n".data(using: .utf8) else { return }
        lock.lock()
        defer { lock.unlock() }
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }

    /// Once a second, from another thread: has the main thread answered the last question? If it
    /// has not for four seconds, a line says so (the walkthrough script then takes a sample of the
    /// app, which shows where it is stuck), and another line says when it answers again.
    func watchTheMainThread() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            // The whole app was asleep (in the background): that is not the main thread being stuck.
            if now - self.lastCheck > 2.5 {
                self.lastAnswer = now
            }
            self.lastCheck = now
            if !self.waiting {
                self.waiting = true
                DispatchQueue.main.async {
                    self.queue.async {
                        let answered = ProcessInfo.processInfo.systemUptime
                        if self.saidSo {
                            self.write("the main thread answered again")
                            self.saidSo = false
                        }
                        self.lastAnswer = answered
                        self.waiting = false
                    }
                }
            }
            let silent = now - self.lastAnswer
            if silent > 4, !self.saidSo {
                self.saidSo = true
                self.write("the main thread has not answered for \(Int(silent)) s")
            }
        }
        timer.resume()
        watchdog = timer
    }
}
#endif
