import AVFoundation
import SwiftUI

struct EpisodeView: View {
    let studio: Studio
    let episode: Episode
    @State private var player: AVAudioPlayer?
    @State private var position: Double = 0
    @State private var playing = false
    @State private var confirming = false
    private var audio: URL { studio.library.audio(for: episode) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Label(episode.usedAI ? "Apple Intelligence" : "Local highlights", systemImage: "waveform")
                .foregroundStyle(Color.folio).font(.headline)
            Text(episode.title).font(.system(size: 30, weight: .medium, design: .serif)).lineLimit(3)
            if let player {
                HStack(spacing: 14) {
                    Button {
                        if player.isPlaying { player.pause() }
                        else if !player.play() { studio.error = "Could not play this episode." }
                        playing = player.isPlaying
                    } label: {
                        Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 40)).foregroundStyle(Color.folio)
                    }
                    .buttonStyle(.plain).accessibilityLabel(playing ? "Pause" : "Play")
                    Text(time(position))
                    Slider(value: Binding(get: { position }, set: { position = $0; player.currentTime = $0 }),
                           in: 0...max(player.duration, 0.01)).accessibilityLabel("Playback position")
                    Text(time(player.duration))
                }
                .monospacedDigit().padding().background(Color.folio.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
                .onReceive(Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()) { _ in
                    guard playing else { return }
                    playing = player.isPlaying
                    position = player.currentTime
                }
            }
            Text("Transcript").font(.headline)
            ScrollView {
                Text(verbatim: episode.script).font(.system(size: 17, design: .serif))
                    .lineSpacing(6).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([audio]) }
                Spacer()
                Button("Move to Trash", role: .destructive) { confirming = true }
            }
        }
        .padding(32)
        .onAppear {
            do { player = try AVAudioPlayer(contentsOf: audio) }
            catch { studio.error = error.localizedDescription }
        }
        .onDisappear { player?.stop() }
        .confirmationDialog("Move this episode and transcript to the Trash?", isPresented: $confirming) {
            Button("Move to Trash", role: .destructive) { studio.remove(episode) }
        }
    }

    private func time(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}
