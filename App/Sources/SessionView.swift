import ScrivnerCore
import SwiftUI
import UIKit

/// What a layout can ask the session screen to do.
struct SessionActions {
    let stop: () -> Void
    let close: () -> Void
    let hide: () -> Void
    let switchLayout: () -> Void
    let toggleLocation: () -> Void
    let details: () -> Void
    let edit: (PageRow) -> Void
    /// The Video button: starts a clip, or ends the one that is recording.
    let video: () -> Void
    /// Plays a finished clip.
    let play: (PageRow) -> Void
    /// Takes up the keyboard or a tool that writes on the page.
    let choose: (WritingTool) -> Void
}

/// A note being changed.
struct NoteEdit: Identifiable {
    let id: String
    var text: String
}

/// One session on screen: the page in whichever of the two layouts is chosen, with the cover over
/// it when hidden.
struct SessionView: View {
    @ObservedObject var session: SessionModel
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Regular where the screen is wide: an iPad held either way, though not in a narrow window.
    @Environment(\.horizontalSizeClass) private var widthClass
    /// "margin" (layout A) or "plain" (layout B). Remembered between sessions.
    @AppStorage("layout") private var layout = "margin"
    @StateObject private var focus = WritingFocus()
    @State private var covered = false
    @State private var wasWritingWhenCovered = false
    @State private var confirmingStop = false
    @State private var confirmingLocation = false
    @State private var showingDetails = false
    @State private var editing: NoteEdit?
    @State private var playing: ClipToPlay?
    /// Where the page is written, as the layout in use reports it; the camera tile stays inside it.
    @State private var writingArea: CGRect = .zero
    /// Where the owner has put the camera tile, as a unit point inside the writing area.
    @State private var tileAnchor = UnitPoint(x: 1, y: 0)
    /// False until the owner drags the tile. Until then it is at the top right of the page, and
    /// the line being written stops short of it.
    @State private var tileWasMoved = false
    @State private var tileDragStart: CGPoint?

    private let cover = BlankCover()

    var body: some View {
        ZStack {
            page
                .environment(\.cameraTilePlace, tileOwnPlace)
                // Over the page, under the cover and the shade.
                .overlay { cameraTile }
            if covered {
                cover.body(dismiss: { uncover() })
            } else if scenePhase != .active {
                // What the app switcher shows: never the page.
                PrivacyShade()
            }
        }
        .coordinateSpace(name: "session")
        .onPreferenceChange(WritingAreaKey.self) { writingArea = $0 }
        .statusBarHidden(covered)
        .persistentSystemOverlays(covered ? .hidden : .automatic)
        .background(shortcuts)
        .onChange(of: session.notices) { old, new in
            // A clip that ended or broke without being asked is also said aloud, for an owner who
            // is not looking at the top of the screen.
            for notice in new.dropFirst(old.count) where notice.isAboutAClip {
                UIAccessibility.post(notification: .announcement, argument: notice.text)
            }
        }
        .onAppear {
            if session.isNew {
                session.isNew = false
                focus.ask()
            }
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active {
                session.saveNow()
            }
        }
        .confirmationDialog("Stop this session?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Stop session") {
                Task {
                    // The audio stops at once; a clip that is recording is then finished off.
                    await session.stop()
                    // If it could not be finished, stay here, where the reason is shown.
                    if session.isFinished {
                        model.closeSession()
                    } else {
                        Trace.note("stop: the session is not finished, so its screen stays open")
                    }
                }
            }
            .accessibilityIdentifier("confirm-stop")
            Button("Keep going", role: .cancel) {}
        } message: {
            Text("Recording ends and the session is finished. You can open it again later to read it, add to it or record more.")
        }
        .alert(session.isLocationOn ? "Turn location off?" : "Turn location on?", isPresented: $confirmingLocation) {
            Button(session.isLocationOn ? "Turn off" : "Turn on") { session.setLocation(on: !session.isLocationOn) }
                .accessibilityIdentifier("confirm-location")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(session.isLocationOn
                ? "Nothing new from now on will carry a place. Places already saved in this session stay where they are."
                    + (session.isClipRecording ? " The video clip being recorded now keeps the place it began with, if it had one." : "")
                : "From now on, each photo and video clip will carry the place it was taken. This cannot be taken out of a photo or clip afterwards.")
        }
        .sheet(isPresented: $showingDetails) {
            SessionDetails(session: session)
        }
        .sheet(item: $playing) { clip in
            ClipPlayer(clip: clip)
        }
        .sheet(item: $editing) { note in
            NoteEditor(note: note) { text in
                session.revise(noteId: note.id, text: text)
            }
        }
    }

    /// True where the screen is wide enough for the capture buttons to run down its left edge.
    private var wide: Bool { widthClass == .regular }

    @ViewBuilder
    private var page: some View {
        // The iPad arrangement, where the screen is wide: the trial line across the top, the
        // capture buttons down the left edge, and the page in whichever layout is chosen beside
        // them. The layout stands in the same place in both arrangements, so going from one to
        // the other (a window made narrow, or the sizes the system draws the app at while it is
        // behind) does not make the page afresh: it stays where it was read to, the note field
        // keeps the keyboard, and the writing area keeps what it has measured, so that it can
        // tell a real change of width and close the block being written.
        VStack(spacing: 0) {
            if wide {
                TrialBanner()
            }
            HStack(spacing: 0) {
                if wide {
                    PadRail(session: session, actions: actions)
                }
                chosenLayout
            }
        }
        .background(Theme.paper)
        // Sizes are worked out when a screen is drawn, so a new text size draws it afresh.
        .id(typeSize)
        // While covered the page takes no touches and is not read out.
        .allowsHitTesting(!covered)
        .accessibilityHidden(covered)
    }

    @ViewBuilder
    private var chosenLayout: some View {
        if layout == "plain" {
            PlainLayout(session: session, focus: focus, actions: actions, wide: wide)
        } else {
            MarginLayout(session: session, focus: focus, actions: actions, wide: wide)
        }
    }

    private var actions: SessionActions {
        SessionActions(
            stop: { confirmingStop = true },
            close: { model.closeSession() },
            hide: { hide() },
            switchLayout: {
                // A handwriting block is as wide as the page it was begun on, and the two layouts'
                // pages differ: what is being written is closed, and goes on the page, first.
                session.closeInk()
                // The other layout has its own field; carry the keyboard over to it.
                focus.handOver = focus.isWriting
                layout = (layout == "plain") ? "margin" : "plain"
            },
            toggleLocation: { confirmingLocation = true },
            details: { showingDetails = true },
            edit: { row in
                if case .text(let text, _) = row.content {
                    editing = NoteEdit(id: row.id, text: text)
                }
            },
            video: { session.toggleClip() },
            play: { row in
                if case .video(let file, _, _) = row.content, !row.isStillRecording {
                    playing = ClipToPlay(id: row.id, url: session.url(for: file))
                }
            },
            choose: { tool in
                guard tool != session.ink.tool else { return }
                // When the canvas replaces the note field, UIKit takes its keyboard down.
                Trace.note("tool: choosing \(tool.rawValue)")
                session.choose(tool)
                Trace.note("tool: chose \(tool.rawValue)")
                if !tool.draws {
                    focus.ask()
                }
            })
    }

    /// The camera tile, while a clip records. While the page is covered it is not drawn at all,
    /// so nothing of it can be seen, touched or read out; the clip carries on without it.
    @ViewBuilder
    private var cameraTile: some View {
        if let counter = session.clipCounter, writingArea != .zero, !covered {
            let anchor = tileWasMoved ? tileAnchor : CameraTile.ownPlace
            CameraTile(counter: counter, soundIsLive: session.clipSoundIsLive, size: CameraTile.size(in: writingArea),
                       isOnDisk: session.clipIsOnDisk)
                .gesture(DragGesture(coordinateSpace: .named("session"))
                    .onChanged { drag in
                        let start = tileDragStart ?? CameraTile.centre(for: anchor, in: writingArea)
                        tileDragStart = start
                        // From here on it stays where the owner puts it.
                        tileWasMoved = true
                        tileAnchor = CameraTile.anchor(
                            forCentre: CGPoint(x: start.x + drag.translation.width, y: start.y + drag.translation.height),
                            in: writingArea)
                    }
                    .onEnded { _ in tileDragStart = nil })
                .position(CameraTile.centre(for: anchor, in: writingArea))
        }
    }

    /// Where the tile is while a clip records and the tile is in its own place: what the line
    /// being written keeps clear of. Zero at other times, and once the owner has moved the tile.
    private var tileOwnPlace: CGRect {
        guard session.clipCounter != nil, !tileWasMoved, writingArea != .zero else { return .zero }
        return CameraTile.frame(at: CameraTile.ownPlace, in: writingArea)
    }

    private func hide() {
        // Handwriting that is waiting to be written is written before the page is covered.
        session.saveNow()
        wasWritingWhenCovered = focus.isWriting
        dismissKeyboard()
        covered = true
    }

    private func uncover() {
        covered = false
        if wasWritingWhenCovered {
            focus.ask()
        }
    }

    /// Command-Shift-B ("blank") on an attached keyboard hides the page, and brings it back.
    private var shortcuts: some View {
        Button("Hide or show the page") {
            if covered {
                uncover()
            } else {
                hide()
            }
        }
        .keyboardShortcut("b", modifiers: [.command, .shift])
        .opacity(0)
        .accessibilityHidden(true)
    }
}

/// The switch between the two layouts, shown in both headers.
struct LayoutSwitch: View {
    let isMargin: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isMargin ? "sidebar.left" : "doc.plaintext")
                .font(Theme.ui(18))
                .frame(width: 44, height: 44)
                .foregroundStyle(isMargin ? Theme.accent : Theme.ink)
                .background(isMargin ? Theme.accentWash : Theme.paper)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(isMargin ? Theme.accent : Theme.rule))
        }
        .accessibilityIdentifier("layout-switch")
        .accessibilityLabel(isMargin ? "Layout: times in the margin. Switch to plain page" : "Layout: plain page. Switch to times in the margin")
    }
}

/// The session's title and its participant codes.
struct SessionDetails: View {
    @ObservedObject var session: SessionModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var participants = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title)
                        .accessibilityIdentifier("title-field")
                } footer: {
                    Text("Leave it empty and the session is known by its date and time.")
                }
                Section {
                    TextField("Participant codes", text: $participants)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("participants-field")
                } footer: {
                    Text("Codes, not names, separated by commas: for example P-014, P-015.")
                }
            }
            .navigationTitle("Session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        session.setTitle(title)
                        session.setParticipants(participants)
                        dismiss()
                    }
                    .accessibilityIdentifier("details-save")
                }
            }
            .onAppear {
                title = session.titleAsTyped
                participants = session.participants
            }
        }
    }
}

/// Changing a note that is already on the page. It keeps its time; the page marks it as edited.
struct NoteEditor: View {
    let note: NoteEdit
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var confirmingDelete = false

    init(note: NoteEdit, onSave: @escaping (String) -> Void) {
        self.note = note
        self.onSave = onSave
        _text = State(initialValue: note.text)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                EditorField(text: $text, font: Theme.noteUIFont(18), color: Theme.inkUI)
                    .padding(8)
                    .background(Theme.strip)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text("The note keeps the time it was first written. The page will show that it was edited.")
                    .font(Theme.ui(13))
                    .foregroundStyle(Theme.secondary)
                Button("Delete this note", role: .destructive) { confirmingDelete = true }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("delete-note")
            }
            .padding(16)
            .background(Theme.paper)
            .navigationTitle("Edit note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(text)
                        dismiss()
                    }
                    .accessibilityIdentifier("save-note")
                }
            }
            .confirmationDialog("Delete this note?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete note", role: .destructive) {
                    onSave("")
                    dismiss()
                }
                .accessibilityIdentifier("confirm-delete-note")
                Button("Keep it", role: .cancel) {}
            } message: {
                Text("It is removed from the page and from the session's record. This cannot be undone.")
            }
        }
    }
}

/// A line that stays for as long as something is wrong: recording interrupted, or changes not saved.
struct StateBanner: View {
    @ObservedObject var session: SessionModel

    var body: some View {
        VStack(spacing: 0) {
            if case .interrupted(let reason) = session.recorder {
                line("Not recording: \(reason). Recording will start again as soon as it can.", identifier: "interrupted")
            }
            if session.hasUnsavedChanges {
                line("The latest changes are not saved yet. Saving is being tried again.", identifier: "unsaved")
            }
        }
    }

    private func line(_ text: String, identifier: String) -> some View {
        Text(text)
            .font(Theme.ui(13, .semibold))
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Theme.alarm)
            .accessibilityIdentifier(identifier)
    }
}

/// Things the owner should know: a save that failed, a session that was repaired. Every one is
/// shown, oldest first, until the owner says OK.
struct NoticeBanner: View {
    let notices: [SessionNotice]
    let onDismiss: () -> Void

    var body: some View {
        if !notices.isEmpty {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(notices.enumerated()), id: \.offset) { _, notice in
                        Text(notice.text)
                            .font(Theme.ui(13))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("notice")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("OK", action: onDismiss)
                    .font(Theme.ui(13, .semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("dismiss-notice")
                    .accessibilityLabel("OK, dismiss")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Theme.accentWash)
        }
    }
}
