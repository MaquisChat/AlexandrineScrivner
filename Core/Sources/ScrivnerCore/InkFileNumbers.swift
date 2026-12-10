import Synchronization

/// The ink file numbers handed out during one run of the app. Reopening a session keeps its
/// count even if its highest numbered block was erased, leaving no file to count on disk.
public final class InkFileNumbers: Sendable {
    private let highest = Mutex<[String: Int]>([:])

    public init() {}

    func takeNext(for sessionId: String, firstFree: Int) -> Int {
        highest.withLock { numbers in
            let next = max(firstFree, numbers[sessionId, default: 0] + 1)
            numbers[sessionId] = next
            return next
        }
    }
}
