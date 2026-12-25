import SwiftUI
import UniformTypeIdentifiers

enum Appearance: String, CaseIterable {
    case light, dark, system

    var scheme: ColorScheme? {
        switch self {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }
}

@main
struct FolioApp: App {
    @State private var studio = Studio()
    @AppStorage("appearance") private var appearance = Appearance.light

    var body: some Scene {
        Window("Folio", id: "studio") {
            StudioView(studio: studio)
                .frame(minWidth: 900, minHeight: 640)
                .tint(.folio)
                .preferredColorScheme(appearance.scheme)
                .onAppear { studio.load() }
                .onDisappear { studio.playback.dismiss() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    studio.playback.dismiss()
                }
        }
        .defaultSize(width: 1100, height: 785)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Book…") { studio.showImporter = true }
                    .keyboardShortcut("o").disabled(studio.status != nil)
            }
        }
        Settings {
            PreferencesView(studio: studio, appearance: $appearance)
                .tint(.folio)
                .preferredColorScheme(appearance.scheme)
        }
    }
}

extension Color {
    static let folio = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.38, green: 0.82, blue: 0.65, alpha: 1)
            : NSColor(srgbRed: 0.10, green: 0.49, blue: 0.36, alpha: 1)
    })
}

struct StudioView: View {
    @Bindable var studio: Studio
    @Environment(\.colorScheme) private var scheme
    @State private var expandedBooks = Set<UUID>()
    @State private var targeted = false
    @State private var discard: Pending?
    @State private var retry: Pending?

    var body: some View {
        navigation.safeAreaInset(edge: .bottom, spacing: 0) {
            if let track = studio.playback.current, track.episode.id != studio.selected {
                MiniPlayer(studio: studio, track: track)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
        }
    }

    private var navigation: some View {
        NavigationSplitView {
            List(selection: $studio.selected) {
                Button { studio.selected = nil } label: {
                    Label {
                        Text(studio.book == nil ? "Create podcast" : "Review book")
                    } icon: {
                        Image(systemName: "plus.circle.fill").foregroundStyle(Color.folio)
                    }
                        .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(studio.selected == nil ? Color.folio : (scheme == .dark ? .white : .primary))
                .padding(.vertical, 8)
                if !studio.pending.isEmpty { queue }
                Section {
                    if studio.episodes.isEmpty {
                        Text("No episodes yet").foregroundStyle(scheme == .dark ? Color.white.opacity(0.68) : .secondary)
                    }
                    ForEach(studio.libraryBooks) { book in
                        if book.episodes.count == 1, let episode = book.episodes.first {
                            episodeRow(episode, title: episode.title)
                        } else {
                            bookHeader(book)
                            if expandedBooks.contains(book.id) {
                                ForEach(book.episodes) { episode in
                                    episodeRow(episode, title: book.chapterTitle(episode))
                                        .padding(.leading, 32)
                                }
                            }
                        }
                    }
                } header: {
                    Text("My library").foregroundStyle(scheme == .dark ? Color.white.opacity(0.8) : .primary)
                }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 260)
            .onChange(of: studio.selected, initial: true) { _, _ in
                if let episode = studio.current { expandedBooks.insert(episode.bookID) }
            }
            .safeAreaInset(edge: .bottom) {
                if let status = studio.status {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(status).font(.callout).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        Button(studio.active == nil ? "Cancel" : "Pause queue") { studio.cancel() }
                    }.padding()
                }
            }
        } detail: {
            Group {
                if let episode = studio.current {
                    EpisodeView(studio: studio, episode: episode).id(episode.id)
                } else if let book = studio.book {
                    // SwiftUI can still read the outgoing review while closing a book.
                    Review(studio: studio, book: Binding(
                        get: { studio.book ?? book },
                        set: { if studio.book != nil { studio.book = $0 } }
                    )).disabled(studio.status != nil)
                } else {
                    Welcome(studio: studio).disabled(studio.status != nil)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { if targeted { RoundedRectangle(cornerRadius: 14).stroke(Color.folio, lineWidth: 3) } }
            .dropDestination(for: URL.self) { urls, _ in
                guard urls.count == 1, let url = urls.first, url.isFileURL, studio.status == nil else { return false }
                studio.open(url)
                return true
            } isTargeted: { targeted = $0 }
            .toolbar {
                Button { studio.showImporter = true } label: { Label("Import book", systemImage: "square.and.arrow.down") }
                    .disabled(studio.status != nil)
                SettingsLink { Label("Settings", systemImage: "gearshape") }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in studio.refresh() }
        .fileImporter(isPresented: $studio.showImporter, allowedContentTypes: [.pdf, UTType(filenameExtension: "epub")!, .plainText]) { result in
            do { studio.open(try result.get()) }
            catch { studio.error = error.localizedDescription }
        }
        .alert("Folio", isPresented: Binding(get: { studio.error != nil }, set: { if !$0 { studio.error = nil } })) {
            Button("OK") { studio.error = nil }
        } message: { Text(studio.error ?? "") }
        .confirmationDialog("Discard unfinished episode and saved progress?", isPresented: present($discard), titleVisibility: .visible, presenting: discard) { item in
            Button("Discard", role: .destructive) { studio.discard(item) }
        }
        .confirmationDialog("Retry OpenAI lesson? Remaining passages may be sent to OpenAI and incur charges.", isPresented: present($retry), titleVisibility: .visible, presenting: retry) { item in
            Button("Retry paid episode") { studio.run([item]) }
        }
    }

    private func bookHeader(_ book: LibraryBook) -> some View {
        let expanded = expandedBooks.contains(book.id)
        let active = studio.playback.current?.episode.bookID == book.id
        return Button {
            if expanded { expandedBooks.remove(book.id) }
            else { expandedBooks.insert(book.id) }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.caption.bold()).frame(width: 10)
                    .foregroundStyle(scheme == .dark ? Color.white.opacity(0.75) : Color.black.opacity(0.55))
                if active && !expanded {
                    playbackIcon.frame(width: 18)
                } else {
                    Image(systemName: expanded ? "book.fill" : "book.closed.fill")
                        .foregroundStyle(Color.folio).frame(width: 18)
                }
                Text(book.title).fontWeight(.semibold).lineLimit(2)
                Spacer(minLength: 0)
                Text("\(book.episodes.count)").font(.caption.monospacedDigit().weight(.medium))
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Color.folio.opacity(0.12), in: Capsule())
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(scheme == .dark ? Color.white : .primary)
        .accessibilityLabel("\(book.title), \(book.episodes.count) episodes")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .help(book.title)
    }

    private var playbackIcon: some View {
        Image(systemName: studio.playback.playing ? "speaker.wave.2.fill" : "pause.fill")
            .foregroundStyle(Color.folio)
            .accessibilityLabel(studio.playback.playing ? "Now playing" : "Paused")
    }

    private func episodeRow(_ episode: Episode, title: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.medium).lineLimit(2)
                    .foregroundStyle(scheme == .dark ? Color.white : .primary)
                Text(episode.options?.cast ?? "Samantha").font(.caption)
                    .foregroundStyle(scheme == .dark ? Color.white.opacity(0.72) : .secondary)
            }
        } icon: {
            if studio.playback.current?.episode.id == episode.id {
                playbackIcon
            } else {
                Image(systemName: episode.dialogue == nil ? "waveform" : "person.2")
                    .foregroundStyle(scheme == .dark ? Color.white.opacity(0.65) : Color.black.opacity(0.5))
            }
        }
        .padding(.vertical, 5).help(episode.title).tag(episode.id)
    }

    private func present(_ item: Binding<Pending?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }

    private var queue: some View {
        Section("Queue · \(studio.pending.count)") {
            ForEach(studio.pending) { item in
                HStack {
                    Text(item.title).lineLimit(2)
                    Spacer()
                    if studio.active == item.id { Image(systemName: "waveform") }
                    else if studio.status == nil {
                        Menu {
                            Button(item.paid ? "Retry paid episode…" : "Resume episode") {
                                if item.paid { retry = item } else { studio.run([item]) }
                            }
                            Button("Discard…", role: .destructive) { discard = item }
                        } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
                    }
                }
            }
            let local = studio.pending.filter { !$0.paid }
            if studio.status == nil && !local.isEmpty {
                Button("Resume local episodes") { studio.run(local) }.buttonStyle(.link)
            }
        }
    }
}

struct Welcome: View {
    let studio: Studio
    @Environment(\.colorScheme) private var scheme

    // Key out only the neutral white paper, retaining the warm pages and
    // original green ink. Cache the display mask across appearance changes.
    private static let artwork: NSImage? = {
        guard let source = NSImage(named: "hero"),
              let rgb = source.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let cutout = rgb.copy(maskingColorComponents: [244, 255, 244, 255, 244, 255])
        else { return nil }
        return NSImage(cgImage: cutout, size: source.size)
    }()

    var body: some View {
        VStack(spacing: 18) {
            if let image = Self.artwork {
                Image(nsImage: image).resizable().scaledToFit()
                    .frame(maxWidth: 330, maxHeight: 166).padding(18)
                    .accessibilityHidden(true)
            }
            Label(studio.device ? "Apple Intelligence · On this Mac" : "On this Mac · Local highlights",
                  systemImage: studio.device ? "sparkles" : "lock").foregroundStyle(Color.folio).font(.headline)
            Text(studio.device ? "Hear your books in conversation" : "Turn a book into a podcast").font(.system(size: 33, weight: .medium, design: .serif))
                .multilineTextAlignment(.center)
            Text(studio.device ? "Drop a PDF, EPUB or TXT. Apple Intelligence turns each chapter into a lesson for one or two voices." :
                    "Drop a PDF, EPUB or TXT to hear key passages. " + Lesson.availability)
                .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 465)
            HStack(spacing: 16) {
                Button("Import book…") { studio.showImporter = true }.buttonStyle(.borderedProminent)
                Button("Try a sample") { studio.sample() }
            }.controlSize(.large)
            Divider().frame(maxWidth: 465).padding(.vertical, 4)
            VoiceSamples(studio: studio)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(scheme == .light ? Color.white : Color(nsColor: .windowBackgroundColor))
    }
}

struct VoiceSamples: View {
    var showSetup = true
    let studio: Studio
    var body: some View {
        VStack(spacing: 10) {
            Text("Listen to Kokoro’s natural voices").font(.headline)
            HStack {
                ForEach(Options.naturalNames, id: \.self) { voice in
                    Button { studio.playPreview(voice) } label: {
                        Label(voice, systemImage: studio.playback.previewing == voice ? "stop.fill" : "play.fill")
                    }
                }
            }
            if showSetup && !studio.installed { SettingsLink { Text("Set up natural voices…") }.buttonStyle(.link) }
        }.onDisappear { studio.playback.stopPreview() }
    }
}
