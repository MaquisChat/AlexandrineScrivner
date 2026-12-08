import ScrivnerCore
import SwiftUI
import UIKit

/// Layout A, "Times in the margin": a full recorder bar at the top, the clock time of every row
/// down the left margin, and a bottom bar with labelled buttons.
struct MarginLayout: View {
    @ObservedObject var session: SessionModel
    @ObservedObject var focus: WritingFocus
    let actions: SessionActions
    /// The handwriting being written, and the tool in hand (always the keyboard on an iPhone).
    @ObservedObject private var ink: InkModel

    init(session: SessionModel, focus: WritingFocus, actions: SessionActions) {
        _session = ObservedObject(wrappedValue: session)
        _focus = ObservedObject(wrappedValue: focus)
        self.actions = actions
        _ink = ObservedObject(wrappedValue: session.ink)
    }

    var body: some View {
        VStack(spacing: 0) {
            TrialBanner()
            recorderBar
            strip
            NoticeBanner(notices: session.notices) { session.clearNotices() }
            StateBanner(session: session)
            page
            bottomBar
        }
    }

    // MARK: - The recorder bar

    private var recorderBar: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(session.isRecording ? Theme.recording : Theme.outline)
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                // While a clip records this also says whether the clip has sound.
                Text(session.stateLine)
                    .font(Theme.ui(12, .semibold))
                    .textCase(.uppercase)
                    .kerning(0.6)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(session.isRecording ? Theme.recording : Theme.secondary)
                    // Said as ordinary words, not spelled out in capitals.
                    .accessibilityLabel(session.stateLine)
                    .accessibilityIdentifier("recorder-state")
                Text(session.counter)
                    .font(Theme.ui(26, .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.ink)
                    .accessibilityIdentifier("counter")
                    .accessibilityLabel("Recorded \(session.counter)")
            }
            Spacer(minLength: 0)
            LayoutSwitch(isMargin: true, action: actions.switchLayout)
            Button {
                session.isRecording ? session.pause() : session.resume()
            } label: {
                Image(systemName: session.isRecording ? "pause.fill" : "record.circle")
                    .font(Theme.ui(20, .semibold))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(session.isRecording ? Theme.ink : Theme.recording)
                    .overlay(Circle().stroke(Theme.outline))
            }
            .accessibilityIdentifier("pause-resume")
            .accessibilityLabel(session.isRecording ? "Pause recording" : "Resume recording")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }

    // MARK: - The strip under it

    private var strip: some View {
        HStack(spacing: 8) {
            Button(action: actions.details) {
                Text(session.participants.isEmpty ? session.page.title : "\(session.page.title) · \(session.participants)")
                    .font(Theme.ui(13, .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("session-title")
            .accessibilityHint("Changes the title and participants")
            Spacer(minLength: 8)
            LocationButton(session: session, action: actions.toggleLocation)
            if session.isRecording || !session.isFinished {
                Button("Stop", action: actions.stop)
                    .font(Theme.ui(13, .semibold))
                    .foregroundStyle(Theme.recording)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("stop")
                    .accessibilityLabel("Stop session")
            } else {
                Button("Close", action: actions.close)
                    .font(Theme.ui(13, .semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("close")
            }
        }
        .padding(.horizontal, 16)
        .background(Theme.strip)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }

    // MARK: - The page

    private var page: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(session.rows) { row in
                            MarginRow(row: row, session: session, onEdit: actions.edit, onPlay: actions.play)
                        }
                    }
                    // Outside the part of the page that is built only as it comes into view: a
                    // box that was thrown away and made again would drop the keyboard. With a
                    // tool that writes in hand, the writing area stands in the note field's place.
                    if ink.tool.draws {
                        writingRow
                            .id("note-field")
                    } else {
                        noteField
                            .reportsNoteLine(session.isClipRecording)
                            .id("note-field")
                    }
                }
                .padding(.top, 18)
                .padding(.bottom, 24)
                .padding(.trailing, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .reportsWritingArea()
            .onChange(of: session.rows.count) {
                withAnimation { proxy.scrollTo("note-field", anchor: .bottom) }
            }
            .onChange(of: ink.tool.draws) {
                // The writing area is much taller than the note field: bring all of it into view,
                // now and again once the keyboard has gone.
                proxy.scrollTo("note-field", anchor: .bottom)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    proxy.scrollTo("note-field", anchor: .bottom)
                }
            }
            .onAppear {
                // A session opened to be read starts where it left off, not at its first line.
                proxy.scrollTo("note-field", anchor: .bottom)
            }
        }
    }

    /// The area handwriting is made in, with the time its block began in the margin.
    private var writingRow: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(session.inkTime)
                .font(Theme.ui(12))
                .monospacedDigit()
                .foregroundStyle(Theme.secondary)
                .frame(width: MarginRow.marginWidth(for: session.style), alignment: .trailing)
                .accessibilityHidden(true)
            WritingArea(ink: ink)
        }
    }

    private var noteField: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(session.draftTime)
                .font(Theme.ui(12))
                .monospacedDigit()
                .foregroundStyle(Theme.secondary)
                .frame(width: MarginRow.marginWidth(for: session.style), alignment: .trailing)
                .padding(.top, 5)
                .accessibilityHidden(true)
            NoteEntry(session: session, focus: focus, size: 18)
        }
    }

    // MARK: - The bottom bar

    private var bottomBar: some View {
        HStack(spacing: 10) {
            BarButton(title: "Photo", systemImage: "camera", identifier: "photo") { session.takePhoto() }
            VideoBarButton(session: session, action: actions.video)
            if UIDevice.current.userInterfaceIdiom == .pad {
                // Writing by hand is for the iPad: type, or write on the page.
                BarButton(title: "Type", systemImage: "keyboard", identifier: "tool-keyboard", isChosen: !ink.tool.draws) {
                    choose(.keyboard)
                }
                BarButton(title: "Write", systemImage: "pencil.tip", identifier: "tool-pen", isChosen: ink.tool.draws) {
                    choose(.pen)
                }
            }
            Spacer(minLength: 0)
            Button(action: actions.hide) {
                Label("Hide", systemImage: "eye.slash")
                    .font(Theme.ui(17, .semibold))
                    .frame(minWidth: 120, minHeight: 52)
                    .foregroundStyle(Theme.onInk)
                    .background(Theme.ink)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .accessibilityIdentifier("hide")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.paper)
        .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }

    /// Takes up the keyboard or the pen. The keyboard goes down for the pen and comes up for typing.
    private func choose(_ tool: WritingTool) {
        guard tool != ink.tool else { return }
        if tool.draws {
            dismissKeyboard()
        }
        session.choose(tool)
        if !tool.draws {
            focus.ask()
        }
    }
}

/// Whether location is on, in the header of both layouts. Tapping it asks before changing anything.
struct LocationButton: View {
    @ObservedObject var session: SessionModel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(session.isLocationOn ? "Location on" : "Location off",
                  systemImage: session.isLocationOn ? "location.fill" : "location.slash")
                .font(Theme.ui(13))
                .foregroundStyle(Theme.secondary)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("location-state")
        .accessibilityLabel(session.isLocationOn ? "Location on" : "Location off")
        .accessibilityHint(session.isLocationOn ? "Turns location off" : "Turns location on")
    }
}

/// The Video button in the bottom bar: "Video" at rest, a filled red "Stop clip" while a clip records.
private struct VideoBarButton: View {
    @ObservedObject var session: SessionModel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: session.isClipRecording ? "stop.fill" : "video")
                    .font(Theme.ui(20))
                Text(session.isClipRecording ? "Stop clip" : "Video")
                    .font(Theme.ui(12, .medium))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 6)
            .frame(minWidth: 64, minHeight: 52)
            .foregroundStyle(session.isClipRecording ? Color.white : Theme.ink)
            .background(session.isClipRecording ? Theme.alarm : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(session.isClipRecording ? Theme.alarm : Theme.outline))
        }
        .accessibilityIdentifier("video")
        .accessibilityLabel(session.isClipRecording ? "Stop clip" : "Record video")
        .accessibilityValue(session.screenIsKeptAwake ? "screen kept awake" : "")
    }
}

/// A labelled button in the bottom bar.
private struct BarButton: View {
    let title: String
    let systemImage: String
    let identifier: String
    /// True for the one of a pair that is in use: it is drawn filled.
    var isChosen = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(Theme.ui(20))
                Text(title)
                    .font(Theme.ui(12, .medium))
            }
            .frame(minWidth: 64, minHeight: 52)
            .foregroundStyle(isChosen ? Theme.onInk : Theme.ink)
            .background(isChosen ? Theme.ink : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(isChosen ? Theme.ink : Theme.outline))
        }
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(title == "Photo" ? "Take photo" : title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
