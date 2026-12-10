import SwiftUI
import UIKit

/// The field notes are typed into: a plain text view. Return is taken directly as "this note is
/// finished", so the keyboard stays up between notes and a note is handed over exactly once.
struct NoteField: UIViewRepresentable {
    @ObservedObject var session: SessionModel
    let font: UIFont
    let color: UIColor
    /// Says when the keyboard is wanted, and is told whether the owner is writing.
    let focus: WritingFocus
    /// Changes whenever the keyboard is asked for, so that the field is looked at again.
    let focusRequest: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = NoteTextView()
        view.delegate = context.coordinator
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.font = font
        view.textColor = color
        view.text = session.draft
        view.accessibilityIdentifier = "note-field"
        view.accessibilityLabel = "Note"
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if focus.handOver {
            focus.handOver = false
            Self.giveKeyboard(to: view)
        }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.syncDraft(in: view)
        if view.font != font {
            view.font = font
        }
        view.textColor = color
        if focus.wantsKeyboard {
            focus.wantsKeyboard = false
            Self.giveKeyboard(to: view)
        }
    }

    /// A field that has only just been made is not on screen yet; wait, briefly, until it is.
    static func giveKeyboard(to view: UITextView) {
        Task { @MainActor in
            for _ in 0..<30 {
                // Asked again until it is taken: a box that is on screen can still say no for a
                // moment, while another is giving the keyboard up.
                if view.window != nil, view.becomeFirstResponder() {
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        // Never shorter than a comfortable thing to tap.
        return CGSize(width: width, height: max(fitted.height, 44))
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: NoteField
        private var publishingEdit = false

        #if targetEnvironment(simulator)
        // The dark-mode walk can trace counts and timings without writing to disk between keys.
        private var typingTrace: [String]? = ProcessInfo.processInfo.arguments.contains("-uiTestingPad3Typing") ? [] : nil

        func traceTyping(_ event: @autoclosure () -> String) {
            guard let count = typingTrace?.count, count < 80 else { return }
            let ms = Int(ProcessInfo.processInfo.systemUptime * 1_000)
            typingTrace?.append("\(ms) ms: \(event())")
        }

        private func flushTypingTrace() {
            guard let events = typingTrace, !events.isEmpty else { return }
            Trace.note("note typing: begin (\(events.count) events)")
            for (index, event) in events.enumerated() {
                Trace.note("note typing: \(index + 1) \(event)")
            }
            Trace.note("note typing: end")
            typingTrace?.removeAll(keepingCapacity: true)
        }
        #endif

        init(_ parent: NoteField) {
            self.parent = parent
        }

        func syncDraft(in view: UITextView) {
            // SwiftUI can redraw while the delegate is still handing over an edit. Leave UIKit's
            // new text alone until the model has it, and read the current draft after a redraw.
            guard !publishingEdit, view.markedTextRange == nil else { return }
            let draft = parent.session.draft
            guard view.text != draft else { return }
            #if targetEnvironment(simulator)
            traceTyping("view updated from \((view.text ?? "").utf16.count) to \(draft.utf16.count) units")
            #endif
            view.text = draft
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            #if targetEnvironment(simulator)
            traceTyping("edit: \((textView.text ?? "").utf16.count) units, replace \(range.length) at \(range.location) with \(text.utf16.count), Return: \(text == "\n")")
            #endif
            if text == "\n" {
                // Emptied here and now, so a key pressed straight after Return starts the next
                // note on a clean line rather than on top of the one just finished.
                publishingEdit = true
                textView.text = ""
                parent.session.noteFinished()
                publishingEdit = false
                #if targetEnvironment(simulator)
                flushTypingTrace()
                #endif
                return false
            }
            return true
        }

        func textViewDidChange(_ textView: UITextView) {
            #if targetEnvironment(simulator)
            traceTyping("edit applied: \((textView.text ?? "").utf16.count) units")
            #endif
            publishingEdit = true
            parent.session.noteChanged(textView.text ?? "")
            publishingEdit = false
            #if targetEnvironment(simulator)
            traceTyping("model update returned")
            #endif
            // Pasting several paragraphs leaves only the last one in the draft.
            syncDraft(in: textView)
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.focus.isWriting = true
            Trace.note("note field: has the keyboard")
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            parent.focus.isWriting = false
            Trace.note("note field: gave the keyboard up\(textView.window == nil ? " (it is off the screen)" : "")")
            #if targetEnvironment(simulator)
            flushTypingTrace()
            #endif
        }
    }
}

/// The text view notes are typed into. It differs from a plain one only in the simulator, where
/// it says when it is put on the screen and taken off it, and what asked it to give the keyboard
/// up: a walkthrough that finds the keyboard gone can then say why it went.
final class NoteTextView: UITextView {
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        Trace.note("note field: \(newWindow == nil ? "taken off the screen" : "put on the screen")")
    }

    #if targetEnvironment(simulator)
    override func resignFirstResponder() -> Bool {
        let had = isFirstResponder
        let gave = super.resignFirstResponder()
        if had, gave {
            // The names of what called this, nearest first: nothing of the owner's is in them.
            for frame in Thread.callStackSymbols.dropFirst().prefix(16) {
                Trace.note("note field: asked to give the keyboard up by \(frame)")
            }
        }
        return gave
    }
    #endif
}

/// The box an older note is changed in: the whole note, with the cursor at its end and the
/// keyboard already up. Return makes a new line here, as in any text box.
struct EditorField: UIViewRepresentable {
    @Binding var text: String
    let font: UIFont
    let color: UIColor

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = font
        view.textColor = color
        view.text = text
        view.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        view.accessibilityIdentifier = "note-editor"
        view.accessibilityLabel = "Note"
        NoteField.giveKeyboard(to: view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text, view.markedTextRange == nil {
            view.text = text
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: EditorField

        init(_ parent: EditorField) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text ?? ""
        }
    }
}

/// Whether the owner is writing, and a way to bring the keyboard back. Shared by the two layouts,
/// so that switching layout or coming back from the cover carries on where the owner was.
final class WritingFocus: ObservableObject {
    /// Counts the times the keyboard has been asked for; a change redraws the field.
    @Published private(set) var request = 0
    /// True from the moment the keyboard is asked for until a field takes it.
    var wantsKeyboard = false
    /// Set when the layout is about to change while the owner is writing: the next note field
    /// to be made takes the keyboard, so the writing carries on in the other layout.
    var handOver = false
    /// Whether the note field has the keyboard. Read when hiding or switching layout; nothing is
    /// drawn from it, so it is not published.
    var isWriting = false

    func ask() {
        wantsKeyboard = true
        request += 1
    }
}

/// The note field with its "Write a note" prompt.
struct NoteEntry: View {
    @ObservedObject var session: SessionModel
    @ObservedObject var focus: WritingFocus
    let size: CGFloat
    /// Where the camera tile is while it is in its own place; zero when there is none to mind.
    @Environment(\.cameraTilePlace) private var tile
    /// How much of the right end of the line is left empty, so that no word goes under the tile.
    @State private var roomForTheTile: CGFloat = 0

    var body: some View {
        entry
            .padding(.trailing, roomForTheTile)
            // Measured outside the room it leaves, so leaving it changes nothing that is measured.
            .background(GeometryReader { proxy in
                Color.clear.preference(key: RoomForTheTileKey.self,
                                       value: CameraTile.room(besideLine: proxy.frame(in: .named("session")), tile: tile))
            })
            .onPreferenceChange(RoomForTheTileKey.self) { roomForTheTile = $0 }
    }

    private var entry: some View {
        ZStack(alignment: .topLeading) {
            if session.draft.isEmpty {
                Text("Write a note")
                    .font(Theme.note(size))
                    .foregroundStyle(Theme.secondary.opacity(0.6))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            NoteField(session: session, font: Theme.noteUIFont(size), color: Theme.inkUI,
                      focus: focus, focusRequest: focus.request)
        }
    }
}
