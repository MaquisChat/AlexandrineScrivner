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
        view.watchKeyboard()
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

        init(_ parent: NoteField) {
            self.parent = parent
        }

        func syncDraft(in view: UITextView) {
            // SwiftUI can redraw while the delegate is still handing over an edit. Leave UIKit's
            // new text alone until the model has it, and read the current draft after a redraw.
            guard !publishingEdit, view.markedTextRange == nil else { return }
            let draft = parent.session.draft
            guard view.text != draft else { return }
            view.text = draft
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "\n" {
                // Emptied here and now, so a key pressed straight after Return starts the next
                // note on a clean line rather than on top of the one just finished.
                publishingEdit = true
                textView.text = ""
                parent.session.noteFinished()
                publishingEdit = false
                return false
            }
            return true
        }

        func textViewDidChange(_ textView: UITextView) {
            publishingEdit = true
            parent.session.noteChanged(textView.text ?? "")
            publishingEdit = false
            // Pasting several paragraphs leaves only the last one in the draft.
            syncDraft(in: textView)
            (textView as? NoteTextView)?.revealDraftSoon()
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.focus.isWriting = true
            Trace.note("note field: has the keyboard")
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            parent.focus.isWriting = false
            Trace.note("note field: gave the keyboard up\(textView.window == nil ? " (it is off the screen)" : "")")
        }
    }
}

/// The text view notes are typed into. On an iPad it keeps a clipped draft in view while typing.
/// The simulator also records when it appears, disappears or gives the keyboard up.
final class NoteTextView: UITextView {
    private var revealTask: Task<Void, Never>?

    func watchKeyboard() {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved(_:)),
                                               name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
    }

    @objc private func keyboardMoved(_ notification: Notification) {
        revealDraftSoon()
    }

    /// Give the keyboard and the field's new height a moment to lay out. Several quick edits
    /// share one check so the page is moved only if the draft actually falls out of view.
    func revealDraftSoon() {
        guard UIDevice.current.userInterfaceIdiom == .pad, isFirstResponder,
              revealTask == nil, hasText else { return }
        revealTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self else { return }
            self.revealTask = nil
            self.revealDraft()
        }
    }

    private func revealDraft() {
        guard isFirstResponder, hasText, window?.windowScene?.activationState == .foregroundActive else { return }
        // The field itself is a scroll view. The first one outside it is the notebook page.
        var ancestor = superview
        while let view = ancestor, !(view is UIScrollView) {
            ancestor = view.superview
        }
        guard let page = ancestor as? UIScrollView,
              !page.isTracking, !page.isDragging, !page.isDecelerating else { return }
        page.layoutIfNeeded()
        let insets = page.adjustedContentInset
        let visible = page.bounds.inset(by: insets)
        guard !visible.isEmpty else { return }

        var target = convert(bounds, to: page)
        if target.height > visible.height {
            // A long draft can be taller than the page when the keyboard is up. Keep the line
            // being typed in view, without moving the cursor or replacing UIKit's text.
            guard let selection = selectedTextRange else { return }
            target = convert(caretRect(for: selection.end), to: page)
        }
        guard !target.isEmpty else { return }
        let move: CGFloat
        if target.minY < visible.minY || target.height > visible.height {
            move = target.minY - visible.minY
        } else if target.maxY > visible.maxY {
            move = target.maxY - visible.maxY
        } else {
            return
        }
        let offset = page.contentOffset
        let firstY = -insets.top
        let lastY = max(firstY, page.contentSize.height - page.bounds.height + insets.bottom)
        let y = min(lastY, max(firstY, offset.y + move))
        if abs(y - offset.y) > 0.5 {
            page.setContentOffset(CGPoint(x: offset.x, y: y), animated: false)
        }
    }

    #if targetEnvironment(simulator)
    /// The accessibility frame of the field can already be clipped. In a walkthrough, report
    /// the uncut line bounds so the test can check where the text is drawn on the screen.
    override var accessibilityLabel: String? {
        get {
            guard ProcessInfo.processInfo.arguments.contains("-uiTestingDraftBounds"),
                  isFirstResponder, hasText, window != nil else { return super.accessibilityLabel }
            let line = caretRect(for: beginningOfDocument).union(caretRect(for: endOfDocument))
            let screenLine = UIAccessibility.convertToScreenCoordinates(line, in: self)
            return "Note|\(screenLine.minY)|\(screenLine.maxY)"
        }
        set { super.accessibilityLabel = newValue }
    }
    #endif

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
