import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct EpisodeView: View {
    let studio: Studio
    let episode: Episode
    @State private var player: AVAudioPlayer?
    @State private var position: Double = 0
    @State private var playing = false
    @State private var confirming = false
    @State private var quiz = false
    @State private var casting = false
    @State private var source = false
    @AppStorage("playbackRate") private var speed = 1.0
    @AppStorage private var score: String
    private var audio: URL { studio.library.audio(for: episode) }
    private var positionKey: String { "position." + episode.id.uuidString }
    private var next: Episode? {
        guard let series = episode.series, let number = episode.number else { return nil }
        return studio.episodes.first { $0.series == series && $0.number == number + 1 }
    }

    init(studio: Studio, episode: Episode) {
        self.studio = studio
        self.episode = episode
        _score = AppStorage(wrappedValue: "", "score." + episode.id.uuidString)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            let options = episode.options ?? Options(mode: episode.usedAI ? "device" : "local")
            Label(options.style + " · " + options.cast + (options.natural ? " · Kokoro" : ""), systemImage: "waveform")
                .foregroundStyle(Color.folio).font(.headline)
            Text(episode.title).font(.system(size: 28, weight: .medium, design: .serif)).lineLimit(3)
            if let player { playback(player) }
            HStack {
                Button { pause(); quiz = true } label: { Label("Take quiz", systemImage: "checklist") }
                    .buttonStyle(.borderedProminent)
                if !score.isEmpty { Text("Last score: " + score).foregroundStyle(.secondary) }
                Spacer()
                Button("New edition…") { pause(); casting = true }.disabled(studio.status != nil)
                Button("Export M4A…") { export() }
            }
            if let fallback = episode.fallbacks, !fallback.isEmpty {
                Text("Local highlights used for sections: " + fallback.map(String.init).joined(separator: ", ")).font(.callout)
            }
            Divider()
            if let topics = episode.dialogue {
                Picker("Transcript", selection: $source) {
                    Text("Conversation").tag(false)
                    Text("Source lesson").tag(true)
                }.pickerStyle(.segmented).frame(maxWidth: 340)
                if source { transcript } else { conversation(topics, options) }
            } else {
                Text("Transcript").font(.headline)
                transcript
            }
            HStack {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([audio]) }
                if let next {
                    Button("Next chapter →") { studio.selected = next.id }.help(next.title)
                }
                Spacer()
                Button("Move to Trash", role: .destructive) { confirming = true }
            }
        }
        .padding(28)
        .onAppear {
            do {
                let value = try AVAudioPlayer(contentsOf: audio)
                value.enableRate = true
                value.rate = Float(speed)
                position = min(value.duration, UserDefaults.standard.double(forKey: positionKey))
                value.currentTime = position
                player = value
            } catch { studio.error = error.localizedDescription }
        }
        .onDisappear { if studio.episodes.contains(where: { $0.id == episode.id }) { pause() }; player?.stop() }
        .onChange(of: studio.previewing) { _, name in if name != nil { pause() } }
        .confirmationDialog("Move this episode and transcript to the Trash?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) { studio.remove(episode) }
        }
        .sheet(isPresented: $quiz) { QuizView(studio: studio, episode: episode, lastScore: $score) }
        .sheet(isPresented: $casting) { EditionView(studio: studio, episode: episode) }
    }

    private var transcript: some View {
        ScrollView {
            Text(verbatim: episode.script).font(.system(size: 17, design: .serif))
                .lineSpacing(6).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func conversation(_ topics: [Topic], _ options: Options) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(topics.indices, id: \.self) { i in
                    let topic = topics[i]
                    Button {
                        seek(topic.start ?? 0)
                        if !playing { play() }
                    } label: {
                        Label(time(topic.start ?? 0) + "   " + topic.topic, systemImage: "play.circle.fill")
                            .font(.headline).multilineTextAlignment(.leading)
                    }.buttonStyle(.link)
                    ForEach(topic.lines.indices, id: \.self) { turn in
                        HStack(alignment: .firstTextBaseline) {
                            Text(turn.isMultiple(of: 2) ? options.host : options.voice).font(.headline)
                                .frame(width: 82, alignment: .leading).foregroundStyle(.secondary)
                            Text(topic.lines[turn]).font(.system(size: 16, design: .serif)).lineSpacing(4).textSelection(.enabled)
                        }
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func playback(_ player: AVAudioPlayer) -> some View {
        HStack(spacing: 10) {
            Button { seek(position-15) } label: { Image(systemName: "gobackward.15") }
            Button { if playing { pause() } else { play() } } label: {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 40)).foregroundStyle(Color.folio)
            }.accessibilityLabel(playing ? "Pause" : "Play")
            Button { seek(position+15) } label: { Image(systemName: "goforward.15") }
            Text(time(position))
            Slider(value: Binding(get: { position }, set: seek), in: 0...max(player.duration, 0.01))
                .accessibilityLabel("Playback position")
            Text(time(player.duration))
            Picker("Speed", selection: $speed) {
                ForEach([0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { Text("\($0, specifier: "%g")×").tag($0) }
            }.labelsHidden().frame(width: 75).onChange(of: speed) { _, value in player.rate = Float(value) }
        }
        .buttonStyle(.plain).monospacedDigit().padding().background(Color.folio.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
        .onReceive(Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()) { _ in
            guard playing else { return }
            let previous = Int(position / 5)
            playing = player.isPlaying
            position = playing ? player.currentTime : 0
            if !playing { player.currentTime = 0 }
            if !playing || previous != Int(position / 5) { UserDefaults.standard.set(position, forKey: positionKey) }
        }
    }

    private func play() {
        studio.stopPreview()
        playing = player?.play() == true
        if !playing { studio.error = "Could not play this episode." }
    }

    private func pause() {
        player?.pause()
        playing = false
        UserDefaults.standard.set(position, forKey: positionKey)
    }

    private func seek(_ seconds: Double) {
        position = min(max(0, seconds), player?.duration ?? 0)
        player?.currentTime = position
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Audio]
        panel.nameFieldStringValue = String(episode.title.replacingOccurrences(of: "/", with: "-").prefix(100)) + ".m4a"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(contentsOf: audio, options: .mappedIfSafe).write(to: url, options: .atomic)
        } catch { studio.error = error.localizedDescription }
    }

    private func time(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

private struct EditionView: View {
    let studio: Studio
    let episode: Episode
    @Environment(\.dismiss) private var dismiss
    @State private var cast: Options

    init(studio: Studio, episode: Episode) {
        self.studio = studio
        self.episode = episode
        var options = episode.options ?? Options(mode: episode.usedAI ? "device" : "local")
        if studio.installed != options.natural { options.setNatural(studio.installed) }
        _cast = State(initialValue: options)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Create another edition").font(.title2.bold())
            Text("Keep the original and reuse its lesson. No new OpenAI request.").foregroundStyle(.secondary)
            if episode.dialogue == nil {
                Toggle("Adapt to two hosts with Apple Intelligence", isOn: $cast.duo).disabled(!studio.device)
            }
            CastControls(studio: studio, cast: $cast)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Record edition") {
                    studio.edition(episode, cast: cast, adapt: cast.duo && episode.dialogue == nil)
                    dismiss()
                }.buttonStyle(.borderedProminent).disabled(studio.status != nil)
            }
        }.padding(26).frame(width: 440)
    }
}
