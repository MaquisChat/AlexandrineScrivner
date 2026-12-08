import Foundation

/// The rules for the area handwriting is written in, and for the picture a block is stored as.
///
/// All sizes are in points on the block's own canvas: origin at its top-left corner, x to the
/// right, y down. These are plain sums so that the screen, the page model and the stored picture
/// cannot disagree about them.
public enum InkArea {
    /// How tall an empty writing area is.
    public static let firstHeight: Double = 240
    /// How much taller it gets each time ink comes near its bottom edge.
    public static let step: Double = 160
    /// How near the bottom edge ink must end for the area to grow.
    public static let nearBottom: Double = 80
    /// The tallest an area gets. A block that reaches it is closed and a fresh one begins beneath.
    public static let ceiling: Double = 1200
    /// Clear room kept to the right of and below the ink in a block's picture.
    public static let padding: Double = 12
    /// The smallest a block's picture is, each way: one comfortable touch.
    public static let smallest: Double = 44
    /// The stored picture has this many pixels to a point.
    public static let pixelsPerPoint: Double = 2

    /// How tall the area should be once the ink in it reaches down to `inkBottom`. It grows by
    /// whole steps until the ink is clear of the bottom edge, never past the ceiling, and never shrinks.
    public static func height(now: Double, inkBottom: Double) -> Double {
        var height = now
        while height < ceiling, inkBottom > height - nearBottom {
            height = min(ceiling, height + step)
        }
        return height
    }

    /// True when the area cannot grow any more and the ink has come near its bottom edge.
    public static func isFull(height: Double, inkBottom: Double) -> Bool {
        height >= ceiling && inkBottom > ceiling - nearBottom
    }

    /// The size of a block's picture: from the canvas's top-left corner to a little past the ink's
    /// right and bottom edges, in whole points. `strokes` are the strokes' boxes (x, y, width,
    /// height); a box that is not four finite numbers is ignored.
    public static func pictureSize(strokes: [[Double]]) -> (width: Double, height: Double) {
        var right: Double = 0
        var bottom: Double = 0
        for box in strokes where box.count == 4 && box.allSatisfy(\.isFinite) {
            right = max(right, box[0] + box[2])
            bottom = max(bottom, box[1] + box[3])
        }
        return (max(smallest, (right + padding).rounded(.up)), max(smallest, (bottom + padding).rounded(.up)))
    }

    /// How far down the ink reaches: the lowest bottom edge among the strokes' boxes, or 0 with none.
    public static func inkBottom(strokes: [[Double]]) -> Double {
        var bottom: Double = 0
        for box in strokes where box.count == 4 && box.allSatisfy(\.isFinite) {
            bottom = max(bottom, box[1] + box[3])
        }
        return bottom
    }
}
