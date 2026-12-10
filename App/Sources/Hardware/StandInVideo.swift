import AVFoundation
import CoreMedia
import CoreVideo
import ScrivnerCore
import UIKit

/// A video camera for where there is none to use yet: the simulator, the UI walkthrough, and this
/// stage of the app. It writes a real, small `.mov` as the clip goes on: four drawn frames a
/// second that say what it is and the time, a silent sound track when the clip may have sound
/// and none when it may not, and the same time, device and place inside the file that a real
/// clip will carry. The file is written in pieces of a second, each frame leaving the encoder as
/// soon as it is given, so that what is on disk can still be read if the app is closed in the
/// middle of a clip. Stage 1c replaces it with the camera.
@MainActor
final class StandInVideo {
    struct CouldNotWrite: Error {}

    /// Called when the camera stops taking pictures by itself, before its file is finished.
    /// This one does it two seconds in when the walkthrough asks it to.
    var onStopping: (() -> Void)?

    private static let width = 320
    private static let height = 240
    private static let soundRate = 8_000.0
    private static let framesASecond = 4
    /// The picture's clock: 600 steps to the second.
    private static let frameSteps: Int64 = 600
    /// Frames are never closer together than this many steps (a tenth of a second).
    private static let leastStepsBetweenFrames: Int64 = 60

    private let breaksItself: Bool
    private var writer: AVAssetWriter?
    private var picture: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var sound: AVAssetWriterInput?
    private var soundFormat: CMAudioFormatDescription?
    private var request: ClipRequest?
    private var style: ClockStyle = .twentyFourHour
    private var timer: Timer?
    /// On the device's own running clock, which is what the clip's length is measured by.
    private var startedAt: TimeInterval = 0
    private var lastFrameAt: Double = -1
    /// The last frame's time and how much sound has been written, counted in whole steps of the
    /// file's own clocks: every time given to the file is then later than the one before it.
    private var lastFrameStep: Int64 = -600
    private var soundFramesWritten: Int64 = 0
    private var ticks = 0
    private var saidOnDisk = false
    private var isFinishing = false
    /// How far into the clip the camera stopped taking pictures, if it was told to before the
    /// file was finished.
    private var stoppedAt: Double?

    init(breaksItself: Bool = false) {
        self.breaksItself = breaksItself
    }

    /// Creates the file and begins writing at once, so the file's own times are the clip's.
    func start(_ request: ClipRequest, style: ClockStyle) throws {
        try? FileManager.default.removeItem(at: request.url)
        let writer = try AVAssetWriter(outputURL: request.url, fileType: .mov)
        writer.movieFragmentInterval = CMTime(value: 1, timescale: 1)
        writer.metadata = Self.metadata(for: request)

        // No frame is held back to be put in a different order, and one frame a second stands on
        // its own: otherwise the encoder keeps the first seconds to itself, and a clip cut off
        // early has nothing on disk.
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Self.width,
            AVVideoHeightKey: Self.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAllowFrameReorderingKey: false,
                AVVideoMaxKeyFrameIntervalKey: Self.framesASecond,
                AVVideoAverageBitRateKey: 160_000,
            ] as [String: Any],
        ] as [String: Any])
        picture.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: picture, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Self.width,
            kCVPixelBufferHeightKey as String: Self.height,
        ])
        guard writer.canAdd(picture) else { throw CouldNotWrite() }
        writer.add(picture)

        // Sound only for a clip that may have it. A clip made while recording is paused gets no
        // sound track at all: the checker treats one as a fault.
        if request.sound, let format = Self.silenceFormat() {
            let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: format)
            sound.expectsMediaDataInRealTime = true
            if writer.canAdd(sound) {
                writer.add(sound)
                self.sound = sound
                soundFormat = format
            }
        }

        guard writer.startWriting() else { throw writer.error ?? CouldNotWrite() }
        writer.startSession(atSourceTime: .zero)

        self.writer = writer
        self.picture = picture
        self.adaptor = adaptor
        self.style = style
        self.request = request
        startedAt = ProcessInfo.processInfo.systemUptime
        lastFrameAt = -1
        lastFrameStep = -Self.frameSteps
        soundFramesWritten = 0
        writeUpTo(0)

        let timer = Timer(timeInterval: 1 / Double(Self.framesASecond), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Stops taking pictures now, without finishing the file. A real camera stops by itself the
    /// moment the app leaves the screen; this one is told, so that the clip is as long as the
    /// time the app was in front and no longer, however late the file is finished.
    func stopTakingPictures() {
        guard timer != nil, stoppedAt == nil else { return }
        timer?.invalidate()
        timer = nil
        let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
        writeUpTo(elapsed)
        stoppedAt = elapsed
        Trace.note("camera: stopped taking pictures \(Int(elapsed * 1000)) ms in")
    }

    /// Completes the file. Returns its length in milliseconds. Throws if it could not be completed.
    func finish() async throws -> Int? {
        timer?.invalidate()
        timer = nil
        // Once only: a file cannot be finished twice.
        guard !isFinishing, let writer, let picture, let request else { throw CouldNotWrite() }
        isFinishing = true
        let url = request.url
        // Core can keep and hash a cut-short clip as well as a completed one. Set the time on
        // either result before handing its file back, after the writer has stopped.
        defer {
            if writer.status != .writing {
                Self.alignMovieHeader(in: url, to: request.moment.wall)
            }
        }
        guard writer.status == .writing else {
            // The writer gave up by itself. What it had written is left where it is.
            Trace.note("camera: nothing to finish, the writer had stopped (status \(writer.status.rawValue), \(Self.bytes(url)) bytes on disk)")
            self.writer = nil
            self.picture = nil
            adaptor = nil
            sound = nil
            throw writer.error ?? CouldNotWrite()
        }
        let until = stoppedAt ?? (ProcessInfo.processInfo.systemUptime - startedAt)
        let elapsed = max(0.5, max(lastFrameAt + 0.1, until))
        if stoppedAt == nil {
            writeUpTo(elapsed)
        }
        picture.markAsFinished()
        sound?.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: elapsed, preferredTimescale: 600))
        await writer.finishWriting()
        self.writer = nil
        self.picture = nil
        adaptor = nil
        sound = nil
        guard writer.status == .completed else {
            Trace.note("camera: the file could not be finished (status \(writer.status.rawValue))")
            throw writer.error ?? CouldNotWrite()
        }
        let length = Self.length(of: url)
        Trace.note("camera: finished after \(Int(elapsed * 1000)) ms, \(Self.bytes(url)) bytes on disk, the file's own length \(length ?? -1) ms")
        return length ?? Int((elapsed * 1000).rounded())
    }

    /// True when the file is there and has something in it.
    nonisolated static func holdsSomething(_ url: URL) -> Bool {
        bytes(url) > 0
    }

    /// The writer supplies its own header time. Match it to the tap used by both the page and
    /// the Apple creation tag. If the header cannot be updated, keep the media the writer saved.
    nonisolated static func alignMovieHeader(in url: URL, to time: Instant) {
        guard holdsSomething(url) else { return }
        if (try? QuickTimeMovieHeader.setCreationDate(in: url, to: time)) != true {
            Trace.note("camera: the movie header's creation time could not be set")
        }
    }

    private nonisolated static func bytes(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
    }

    /// A video file's own length in milliseconds, or nil if it cannot be read or has none.
    nonisolated static func length(of url: URL) -> Int? {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let seconds = CMTimeGetSeconds(asset.duration)
        guard seconds.isFinite, seconds > 0 else { return nil }
        return Int((seconds * 1000).rounded())
    }

    #if targetEnvironment(simulator)
    /// A video sample can already be read from the growing clip. A movie header alone is not enough.
    nonisolated static func hasSavedVideo(at url: URL) async -> Bool {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let tracks = try? await asset.loadTracks(withMediaType: .video), let track = tracks.first,
              let duration = try? await asset.load(.duration), CMTimeGetSeconds(duration) >= 1,
              let reader = try? AVAssetReader(asset: asset) else { return false }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        guard reader.canAdd(output) else { return false }
        reader.add(output)
        guard reader.startReading() else { return false }
        defer { reader.cancelReading() }
        return output.copyNextSampleBuffer() != nil
    }
    #endif

    // MARK: - Inside

    private func tick() {
        guard let writer, writer.status == .writing else {
            // The writer has failed under us: say so once.
            Trace.note("camera: the writer is no longer writing (status \(self.writer?.status.rawValue ?? -1), \(String(describing: self.writer?.error)))")
            stopByItself()
            return
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
        if breaksItself && elapsed >= 2 {
            Trace.note("camera: stopping by itself, as the walkthrough asked")
            stopByItself()
            return
        }
        writeUpTo(elapsed)
        #if targetEnvironment(simulator)
        // For the walkthrough's record: when the file first holds something, and now and then how much.
        ticks += 1
        if let url = request?.url, ticks % (Self.framesASecond * 2) == 0 || (!saidOnDisk && Self.holdsSomething(url)) {
            saidOnDisk = saidOnDisk || Self.holdsSomething(url)
            Trace.note("camera: \(Int(elapsed * 1000)) ms in, \(Self.bytes(url)) bytes on disk")
        }
        #endif
    }

    /// Stop taking pictures and let the session finish what the camera wrote.
    private func stopByItself() {
        guard timer != nil else { return }
        if writer?.status == .writing {
            stopTakingPictures()
        } else {
            timer?.invalidate()
            timer = nil
        }
        onStopping?()
    }

    /// One more frame, and silence up to the same moment. On a machine that is being held up,
    /// two ticks can come a fraction of a millisecond apart; a second frame on the same step of
    /// the file's clock, or sound that overlapped the sound before it, would end the writing.
    private func writeUpTo(_ seconds: Double) {
        guard let picture, let adaptor else { return }
        let step = Int64((seconds * Double(Self.frameSteps)).rounded())
        if step >= lastFrameStep + Self.leastStepsBetweenFrames, picture.isReadyForMoreMediaData, let frame = frame(at: seconds) {
            if adaptor.append(frame, withPresentationTime: CMTime(value: step, timescale: CMTimeScale(Self.frameSteps))) {
                lastFrameStep = step
                lastFrameAt = seconds
            } else {
                Trace.note("camera: a frame \(Int(seconds * 1000)) ms in was refused (the one before was \(Int(lastFrameAt * 1000)) ms in)")
            }
        }
        let soundUntil = Int64((seconds * Self.soundRate).rounded())
        if let sound, let soundFormat, sound.isReadyForMoreMediaData, soundUntil > soundFramesWritten,
           let silence = Self.silence(from: soundFramesWritten, frames: Int(soundUntil - soundFramesWritten), format: soundFormat) {
            if sound.append(silence) {
                soundFramesWritten = soundUntil
            } else {
                Trace.note("camera: silence up to \(Int(seconds * 1000)) ms in was refused")
            }
        }
    }

    /// A drawn picture that says what it is, the clock time, and how far into the clip it is.
    private func frame(at seconds: Double) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        let attributes: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ]
        guard CVPixelBufferCreate(kCFAllocatorDefault, Self.width, Self.height, kCVPixelFormatType_32BGRA,
                                  attributes as CFDictionary, &made) == kCVReturnSuccess, let buffer = made else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Self.width, height: Self.height,
                                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            return nil
        }
        // UIKit draws from the top left; a bitmap's own origin is at the bottom left.
        context.translateBy(x: 0, y: CGFloat(Self.height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        UIColor(red: 0.29, green: 0.42, blue: 0.54, alpha: 1).setFill()
        context.fill(CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
        let now = Date()
        let zone = TimeZone.current
        let clock = Wording.clock(Instant(date: now), offset: UTCOffset(seconds: zone.secondsFromGMT(for: now)), style: style)
        ("Stand-in video" as NSString).draw(at: CGPoint(x: 24, y: 84), withAttributes: [
            .font: UIFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: UIColor.white,
        ])
        ("\(clock) · \(Wording.length(milliseconds: Int(seconds * 1000)))" as NSString).draw(at: CGPoint(x: 24, y: 126), withAttributes: [
            .font: UIFont.systemFont(ofSize: 22, weight: .regular), .foregroundColor: UIColor.white,
        ])
        return buffer
    }

    /// Plain 16-bit sound, one channel: silence costs nothing to write this way.
    private static func silenceFormat() -> CMAudioFormatDescription? {
        var description = AudioStreamBasicDescription(
            mSampleRate: soundRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &description, layoutSize: 0, layout: nil,
                                                    magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        return status == noErr ? format : nil
    }

    /// Silence that begins exactly where the silence before it ended: `start` is a count of
    /// sound frames from the beginning of the clip.
    private static func silence(from start: Int64, frames: Int, format: CMAudioFormatDescription) -> CMSampleBuffer? {
        guard frames > 0 else { return nil }
        let bytes = frames * 2
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                                 dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag,
                                                 blockBufferOut: &block) == kCMBlockBufferNoErr, let block else { return nil }
        guard CMBlockBufferFillDataBytes(with: 0, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) == kCMBlockBufferNoErr else {
            return nil
        }
        var sample: CMSampleBuffer?
        let status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: frames,
            presentationTimeStamp: CMTime(value: start, timescale: CMTimeScale(soundRate)),
            packetDescriptions: nil, sampleBufferOut: &sample)
        return status == noErr ? sample : nil
    }

    /// What is written inside the file: the tags an iPhone's own camera writes (design spec 6.3).
    /// The file's own header time is set by the system when writing begins and aligned at finish.
    private static func metadata(for request: ClipRequest) -> [AVMetadataItem] {
        func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
            item.value = value as NSString
            return item
        }
        var items = [
            item(.quickTimeMetadataCreationDate, creationDate(request.moment)),
            item(.quickTimeMetadataMake, "Apple"),
            item(.quickTimeMetadataModel, ThisDevice.model),
        ]
        if let place = request.place {
            items.append(item(.quickTimeMetadataLocationISO6709, iso6709(place)))
        }
        return items
    }

    /// Local time with its offset, the way Apple writes it: `2026-11-23T10:49:20+0545`.
    static func creationDate(_ moment: Moment) -> String {
        let local = LocalClock(moment.wall, offset: moment.utcOffset)
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        let magnitude = abs(moment.utcOffset.seconds)
        let offset = (moment.utcOffset.seconds < 0 ? "-" : "+") + two(magnitude / 3600) + two((magnitude % 3600) / 60)
        return "\(local.year)-\(two(local.month))-\(two(local.day))T\(two(local.hour)):\(two(local.minute)):\(two(local.second))\(offset)"
    }

    /// A place the way Apple writes it: `+27.7046+085.3076+1300.000/`.
    static func iso6709(_ place: GeoPoint) -> String {
        func signed(_ value: Double, whole: Int, decimals: Int) -> String {
            let text = String(format: "%0\(whole + decimals + 1).\(decimals)f", abs(value))
            return (value < 0 ? "-" : "+") + text
        }
        var text = signed(place.lat, whole: 2, decimals: 4) + signed(place.lon, whole: 3, decimals: 4)
        if let altitude = place.alt {
            text += signed(altitude, whole: 1, decimals: 3)
        }
        return text + "/"
    }
}
