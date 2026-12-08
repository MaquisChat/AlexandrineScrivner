import SwiftUI

/// The tools at the foot of the page on an iPad: three that write on the page, and the keyboard.
/// The one in hand is filled.
struct ToolPill: View {
    @ObservedObject var ink: InkModel
    let choose: (WritingTool) -> Void

    var body: some View {
        HStack(spacing: 4) {
            tool(.pen, systemImage: "pencil.tip", label: "Pen")
            tool(.highlighter, systemImage: "highlighter", label: "Highlighter")
            tool(.eraser, systemImage: "eraser", label: "Eraser")
            Rectangle()
                .fill(Theme.rule)
                .frame(width: 1, height: 28)
                .padding(.horizontal, 4)
                .accessibilityHidden(true)
            tool(.keyboard, systemImage: "keyboard", label: "Type with keyboard")
        }
        .padding(6)
        .background(Theme.paper)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Theme.rule))
        .shadow(color: Color.black.opacity(0.14), radius: 10, y: 6)
        .frame(maxWidth: .infinity)
    }

    private func tool(_ tool: WritingTool, systemImage: String, label: String) -> some View {
        let chosen = ink.tool == tool
        return Button {
            choose(tool)
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 20))
                .frame(width: 48, height: 48)
                .foregroundStyle(chosen ? Theme.onInk : Theme.ink)
                .background(chosen ? Theme.accent : Color.clear)
                .clipShape(Circle())
        }
        .accessibilityIdentifier("tool-" + tool.rawValue)
        .accessibilityLabel(label)
        .accessibilityValue(chosen ? "selected" : "")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

extension View {
    /// Stands the tools at the foot of this page, above the keyboard when it is up, where
    /// handwriting is offered. Elsewhere the page is left exactly as it was.
    @ViewBuilder
    func toolsAtTheFoot(_ ink: InkModel, choose: @escaping (WritingTool) -> Void) -> some View {
        if ink.offersHandwriting {
            safeAreaInset(edge: .bottom, spacing: 0) {
                ToolPill(ink: ink, choose: choose)
                    .padding(.top, 6)
                    .padding(.bottom, 10)
            }
        } else {
            self
        }
    }
}
