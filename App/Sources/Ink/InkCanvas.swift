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

/// The area handwriting is made in, at the foot of the page: a white card in both appearances.
struct WritingArea: View {
    @ObservedObject var ink: InkModel

    var body: some View {
        InkCanvas(ink: ink)
            .frame(maxWidth: .infinity)
            .frame(height: ink.height)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.rule))
    }
}
