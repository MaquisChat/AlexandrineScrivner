import AVKit
import SwiftUI

/// A clip the owner has asked to see.
struct ClipToPlay: Identifiable {
    let id: String
    let url: URL
}

/// Plays one finished clip in the system's own player. It does not start by itself, and does not
/// offer to send the picture to another screen.
struct ClipPlayer: View {
    let clip: ClipToPlay
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVPlayer?
    @State private var cannotPlay = false

    var body: some View {
        NavigationStack {
            VStack {
                if let player {
                    VideoPlayer(player: player)
                } else if cannotPlay {
                    Text("This clip cannot be played.")
                        .font(Theme.ui(15))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("clip-player")
            .navigationTitle("Video clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("clip-player-done")
                }
            }
        }
        .accessibilityHidden(scenePhase != .active)
        .overlay {
            // The session's shade is underneath this sheet.
            if scenePhase != .active {
                PrivacyShade()
            }
        }
        .onAppear {
            // A clip that was cut short may hold nothing a player can read.
            if StandInVideo.length(of: clip.url) != nil {
                let player = AVPlayer(url: clip.url)
                player.allowsExternalPlayback = false
                self.player = player
            } else {
                cannotPlay = true
            }
        }
        .onDisappear {
            player?.pause()
        }
    }
}
