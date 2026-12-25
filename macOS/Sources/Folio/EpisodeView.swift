import SwiftUI
import UniformTypeIdentifiers

struct EpisodeView: View {
    let studio: Studio
    let episode: Episode
    @State private var track: Track?
    @State private var confirming = false
    @State private var quiz = false
    @State private var casting = false
    @State private var source = false
    @AppStorage private var score: String
    private var audio: URL { studio.library.audio(for: episode) }
    private var next: Episode? {
        studio.libraryBooks.first { $0.id == episode.bookID }?.nextChapter(after: episode)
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
            if let track {
                PlaybackControls(playback: studio.playback, track: track)
                    .padding().background(Color.folio.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
            }
            HStack {
                Button { studio.playback.pause(); quiz = true } label: { Label("Take quiz", systemImage: "checklist") }
                    .buttonStyle(.borderedProminent)
                if !score.isEmpty { Text("Last score: " + score).foregroundStyle(.secondary) }
                Spacer()
                Button("New edition…") { casting = true }.disabled(studio.status != nil)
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
            do { track = try studio.playback.track(for: episode, in: studio.library) }
            catch { studio.error = error.localizedDescription }
        }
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
                        guard let track else { return }
                        studio.playback.seek(track, to: topic.start ?? 0)
                        if studio.playback.current !== track || !studio.playback.playing { studio.playback.play(track) }
                    } label: {
                        Label(playbackTime(topic.start ?? 0) + "   " + topic.topic, systemImage: "play.circle.fill")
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

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Audio]
        panel.nameFieldStringValue = String(episode.title.replacingOccurrences(of: "/", with: "-").prefix(100)) + ".m4a"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(contentsOf: audio, options: .mappedIfSafe).write(to: url, options: .atomic)
        } catch { studio.error = error.localizedDescription }
    }
}

private func playbackTime(_ seconds: Double) -> String {
    String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
}

struct MiniPlayer: View {
    let studio: Studio
    let track: Track

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        if #available(macOS 26.0, *) {
            controls.glassEffect(.regular, in: shape)
        } else {
            controls.background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.separator, lineWidth: 0.5))
        }
    }

    private var controls: some View {
        HStack(spacing: 18) {
            Button { studio.selected = track.episode.id } label: {
                HStack(spacing: 10) {
                    Image(systemName: "waveform").font(.title2).foregroundStyle(Color.folio)
                        .frame(width: 38, height: 38)
                        .background(Color.folio.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.episode.title).font(.headline)
                        Text(track.episode.options?.cast ?? "Samantha").font(.callout).foregroundStyle(.secondary)
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up").font(.caption.bold()).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).frame(minWidth: 175, idealWidth: 255, maxWidth: 300)
            .help("Open episode: " + track.episode.title)
            .accessibilityLabel("Open episode: " + track.episode.title)
            Divider().frame(height: 32)
            PlaybackControls(playback: studio.playback, track: track, compact: true)
            Button { studio.playback.dismiss() } label: {
                Image(systemName: "xmark").frame(width: 22, height: 22)
            }.buttonStyle(.plain).foregroundStyle(.secondary)
                .help("Stop and close mini-player").accessibilityLabel("Stop and close mini-player")
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }
}

private struct PlaybackControls: View {
    @Bindable var playback: Playback
    let track: Track
    var compact = false
    private var playing: Bool { playback.current === track && playback.playing }

    var body: some View {
        HStack(spacing: 10) {
            Button { playback.seek(track, to: track.position - 15) } label: { Image(systemName: "gobackward.15") }
                .accessibilityLabel("Back 15 seconds")
            Button { playback.toggle(track) } label: {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: compact ? 34 : 40)).foregroundStyle(Color.folio)
            }.accessibilityLabel(playing ? "Pause" : "Play")
            Button { playback.seek(track, to: track.position + 15) } label: { Image(systemName: "goforward.15") }
                .accessibilityLabel("Forward 15 seconds")
            Text(playbackTime(track.position))
            Slider(value: Binding(get: { track.position }, set: { playback.seek(track, to: $0) }),
                   in: 0...max(track.duration, 0.01))
                .accessibilityLabel("Playback position")
            Text(playbackTime(track.duration)).foregroundStyle(.secondary)
            Picker("Speed", selection: $playback.speed) {
                ForEach([0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { Text("\($0, specifier: "%g")×").tag($0) }
            }.labelsHidden().frame(width: 75).help("Playback speed for all episodes")
        }.buttonStyle(.plain).monospacedDigit()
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
