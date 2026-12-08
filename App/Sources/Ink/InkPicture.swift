import ImageIO
import PencilKit
import ScrivnerCore
import UIKit
import UniformTypeIdentifiers

/// What the app reads out of a drawing, and the picture it makes of one.
enum InkPicture {
    /// Each stroke as the session keeps it, in drawing order: when it began (the drawing's own
    /// time for it, to the millisecond), its box on the block's canvas to a tenth of a point,
    /// and when it ended.
    static func found(in drawing: PKDrawing) -> [InkFound] {
        drawing.strokes.map { stroke in
            let began = stroke.path.creationDate
            let lasted = max(0, stroke.path.last?.timeOffset ?? 0)
            let box = stroke.renderBounds
            return InkFound(at: Instant(date: began),
                            bounds: [tenth(box.minX), tenth(box.minY), tenth(box.width), tenth(box.height)],
                            ended: Instant(date: began.addingTimeInterval(lasted)))
        }
    }

    /// The drawing data at a path, as the same list. Nil if it cannot be read.
    static func found(at url: URL) -> [InkFound]? {
        guard let drawing = drawing(at: url) else { return nil }
        return found(in: drawing)
    }

    static func drawing(at url: URL) -> PKDrawing? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? PKDrawing(data: data)
    }

    /// The block as a picture: dark ink on an opaque white ground, two pixels to the point, with
    /// the block's top-left corner at the picture's. Drawn in light appearance whatever the
    /// screen shows, so that what is shared is always dark on white. It carries the block's time
    /// and the device, as a photo does, and never a place.
    static func png(of drawing: PKDrawing, at: Instant, offset: UTCOffset) -> Data? {
        let size = InkArea.pictureSize(strokes: found(in: drawing).map(\.bounds))
        let rect = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        var ink: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            ink = drawing.image(from: rect, scale: CGFloat(InkArea.pixelsPerPoint))
        }
        guard let ink else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = CGFloat(InkArea.pixelsPerPoint)
        format.opaque = true
        format.preferredRange = .standard
        let flat = UIGraphicsImageRenderer(size: rect.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(rect)
            ink.draw(in: rect)
        }
        guard let pixels = flat.cgImage else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, pixels, properties(at: at, offset: offset) as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// What is written inside the picture: when the block began and what made it. No place.
    private static func properties(at: Instant, offset: UTCOffset) -> [CFString: Any] {
        let local = LocalClock(at, offset: offset)
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        let stamp = "\(local.year):\(two(local.month)):\(two(local.day)) \(two(local.hour)):\(two(local.minute)):\(two(local.second))"
        let milliseconds = Int(((at.millisecondsSince1970 % 1000) + 1000) % 1000)
        let subSeconds = String(repeating: "0", count: 3 - String(milliseconds).count) + String(milliseconds)
        return [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: stamp,
                kCGImagePropertyExifSubsecTimeOriginal: subSeconds,
                kCGImagePropertyExifOffsetTimeOriginal: offset.string,
            ] as [CFString: Any],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Apple",
                kCGImagePropertyTIFFModel: ThisDevice.model,
            ] as [CFString: Any],
        ]
    }

    /// Puts each file in place in one step, so that there is never a moment when a file is half
    /// written or missing. Everything is written to the app's temporary folder first.
    static func replace(_ contents: [(Data, URL)]) throws {
        var staged: [(from: URL, to: URL)] = []
        defer {
            for pair in staged {
                try? FileManager.default.removeItem(at: pair.from)
            }
        }
        for (data, target) in contents {
            let staging = FileManager.default.temporaryDirectory.appendingPathComponent("ink-" + UUID().uuidString)
            // Listed before it is written: a write that fails part-way leaves a file, and it must go too.
            staged.append((staging, target))
            try data.write(to: staging)
        }
        for pair in staged {
            guard rename(pair.from.path, pair.to.path) == 0 else { throw InkModel.CouldNotWrite() }
        }
    }

    private static func tenth(_ value: CGFloat) -> Double {
        (Double(value) * 10).rounded() / 10
    }
}
