import PencilKit
import SwiftUI
import UIKit

/// What may draw. Any touch does: a finger, or a stylus the iPad takes for a finger. This is the
/// one place that says so, to be changed once the owner's stylus has been tried on a real iPad.
enum InkPolicy {
    static let drawing: PKCanvasViewDrawingPolicy = .anyInput
}

/// The canvas handwriting is made on.
final class InkCanvasView: PKCanvasView {
    /// There is no undo. A shake or a three-finger swipe would otherwise bring erased strokes back.
    override var undoManager: UndoManager? { nil }

    /// How much smaller than life the drawing is shown: 1, or less while a block that was written
    /// on a wider page is being changed on a narrower one. Strokes keep their own measure.
    var fit: CGFloat = 1 {
        didSet {
            if fit != oldValue {
                setNeedsLayout()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard abs(zoomScale - fit) > 0.0005 else { return }
        // The canvas is its own scroll view: showing it smaller is its zoom, held at one value.
        if fit < minimumZoomScale {
            minimumZoomScale = fit
            maximumZoomScale = fit
        } else {
            maximumZoomScale = fit
            minimumZoomScale = fit
        }
        zoomScale = fit
        contentSize = bounds.size
        contentOffset = .zero
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        // The page this canvas sits in scrolls with one finger, and one finger also draws. The
        // page's own scrolling waits until the canvas has said that a touch is not a stroke.
        var above = superview
        while let view = above {
            if let scroll = view as? UIScrollView {
                scroll.panGestureRecognizer.require(toFail: drawingGestureRecognizer)
                break
            }
            above = view.superview
        }
    }
}

/// The canvas in the page.
struct InkCanvas: UIViewRepresentable {
    @ObservedObject var ink: InkModel
    /// How much smaller than life the canvas is shown (see `InkCanvasView.fit`).
    var fit: CGFloat = 1

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: { [ink] drawing in ink.changed(drawing) })
    }

    func makeUIView(context: Context) -> InkCanvasView {
        let canvas = InkCanvasView()
        canvas.drawingPolicy = InkPolicy.drawing
        canvas.isScrollEnabled = false
        canvas.contentInsetAdjustmentBehavior = .never
        // Always dark ink on white, whatever the screen's appearance: what is written looks like
        // the picture that is kept.
        canvas.overrideUserInterfaceStyle = .light
        canvas.backgroundColor = .white
        canvas.isOpaque = true
        // Only what the first version of the drawing format can hold, so any later system reads it.
        canvas.maximumSupportedContentVersion = .version1
        canvas.drawing = ink.drawing
        canvas.tool = Self.tool(for: ink.tool)
        canvas.fit = fit
        context.coordinator.loaded = ink.loaded
        context.coordinator.tool = ink.tool
        canvas.delegate = context.coordinator
        canvas.isAccessibilityElement = true
        canvas.accessibilityIdentifier = "writing-area"
        canvas.accessibilityLabel = "Writing area"
        canvas.accessibilityValue = ink.says
        return canvas
    }

    func updateUIView(_ canvas: InkCanvasView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.loaded != ink.loaded {
            coordinator.loaded = ink.loaded
            canvas.drawing = ink.drawing
        }
        if coordinator.tool != ink.tool {
            coordinator.tool = ink.tool
            canvas.tool = Self.tool(for: ink.tool)
        }
        canvas.fit = fit
        canvas.accessibilityValue = ink.says
    }

    /// One ink colour and fixed widths; the eraser takes whole strokes.
    static func tool(for tool: WritingTool) -> PKTool {
        switch tool {
        case .highlighter:
            return PKInkingTool(.marker, color: UIColor(red: 0.96, green: 0.80, blue: 0.20, alpha: 1), width: 20)
        case .eraser:
            return PKEraserTool(.vector)
        case .pen, .keyboard:
            return PKInkingTool(.pen, color: UIColor(red: 0.11, green: 0.106, blue: 0.098, alpha: 1), width: 3)
        }
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let onChange: (PKDrawing) -> Void
        var loaded = 0
        var tool = WritingTool.keyboard

        init(onChange: @escaping (PKDrawing) -> Void) {
            self.onChange = onChange
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            onChange(canvasView.drawing)
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            Trace.note("ink: the canvas says a tool began")
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            Trace.note("ink: the canvas says a tool ended")
        }
    }
}

/// The area handwriting is made in, at the foot of the page: a white card in both appearances,
/// with a line above it that says what it is for and a Done button once there is something to
/// be done with.
struct WritingArea: View {
    @ObservedObject var ink: InkModel
    /// How wide the area is on the page, as last measured.
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(ink.changingId == nil ? "Write here by hand" : "Changing this handwriting")
                    .font(Theme.ui(12, .semibold))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if ink.hasBlock {
                    Button("Done") { ink.close() }
                        .font(Theme.ui(13, .semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("ink-done")
                        .accessibilityLabel("Done with this handwriting")
                }
            }
            .frame(minHeight: 44)
            InkCanvas(ink: ink, fit: fit)
                .frame(maxWidth: .infinity)
                .frame(height: CGFloat(ink.height) * fit)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.rule))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GeometryReader { proxy in
            Color.clear.preference(key: WritingWidthKey.self, value: proxy.size.width)
        })
        .onPreferenceChange(WritingWidthKey.self) { width = $0 }
        .onChange(of: width) { old, new in
            // The page became wider or narrower (the iPad was turned): a block is as wide as the
            // page it was begun on, so what was being written is closed and a fresh area stands here.
            if old > 0, abs(new - old) > 1 {
                ink.close()
            }
        }
    }

    /// Less than 1 while the block being changed is wider than this page: it is shown smaller,
    /// never cut off.
    private var fit: CGFloat {
        guard width > 0, ink.ownWidth > Double(width) else { return 1 }
        return width / CGFloat(ink.ownWidth)
    }
}

/// How wide the writing area is.
private struct WritingWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
