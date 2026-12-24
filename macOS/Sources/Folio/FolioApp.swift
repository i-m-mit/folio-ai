import SwiftUI
import UniformTypeIdentifiers

@main
struct FolioApp: App {
    @State private var studio = Studio()

    var body: some Scene {
        Window("Folio", id: "studio") {
            StudioView(studio: studio)
                .frame(minWidth: 900, minHeight: 640)
                .tint(.folio)
                .onAppear { studio.load() }
        }
        .defaultSize(width: 1100, height: 785)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Book…") { studio.showImporter = true }
                    .keyboardShortcut("o").disabled(studio.status != nil)
            }
        }
        Settings { PreferencesView(studio: studio).tint(.folio) }
    }
}

extension Color {
    static let folio = Color(red: 0.10, green: 0.49, blue: 0.36)
}

struct StudioView: View {
    @Bindable var studio: Studio
    @State private var targeted = false
    @State private var discard: Pending?
    @State private var retry: Pending?

    var body: some View {
        NavigationSplitView {
            List(selection: $studio.selected) {
                Button { studio.selected = nil } label: {
                    Label(studio.book == nil ? "Create podcast" : "Review book", systemImage: "plus.circle.fill")
                        .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(studio.selected == nil ? Color.folio : .primary)
                .padding(.vertical, 8)
                if !studio.pending.isEmpty { queue }
                Section("My library") {
                    if studio.episodes.isEmpty { Text("No episodes yet").foregroundStyle(.secondary) }
                    ForEach(studio.episodes) { episode in
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(episode.title).fontWeight(.medium).lineLimit(2)
                                Text(episode.options?.cast ?? "Samantha").font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: episode.dialogue == nil ? "waveform" : "person.2") }
                        .padding(.vertical, 5).tag(episode.id)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 195, ideal: 235)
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
                } else if let book = Binding($studio.book) {
                    Review(studio: studio, book: book).disabled(studio.status != nil)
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
    var body: some View {
        VStack(spacing: 18) {
            if let image = NSImage(named: "hero") {
                Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 330, maxHeight: 166)
                    .padding(18).background(.white, in: RoundedRectangle(cornerRadius: 26))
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
        }.padding(28)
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
                        Label(voice, systemImage: studio.previewing == voice ? "stop.fill" : "play.fill")
                    }
                }
            }
            if showSetup && !studio.installed { SettingsLink { Text("Set up natural voices…") }.buttonStyle(.link) }
        }.onDisappear { studio.stopPreview() }
    }
}
