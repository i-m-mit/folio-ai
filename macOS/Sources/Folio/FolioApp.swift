import SwiftUI
import UniformTypeIdentifiers

@main
struct FolioApp: App {
    @State private var studio = Studio()

    var body: some Scene {
        Window("Folio", id: "studio") {
            StudioView(studio: studio)
                .frame(minWidth: 830, minHeight: 600)
                .tint(.folio)
                .onAppear { studio.load() }
        }
        .defaultSize(width: 1040, height: 730)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Book…") { studio.showImporter = true }
                    .keyboardShortcut("o")
                    .disabled(studio.status != nil)
            }
        }
    }
}

extension Color {
    static let folio = Color(red: 0.10, green: 0.44, blue: 0.33)
}

struct StudioView: View {
    @Bindable var studio: Studio
    @State private var targeted = false

    var body: some View {
        NavigationSplitView {
            List(selection: $studio.selected) {
                Button { studio.selected = nil } label: {
                    Label("Create episode", systemImage: "plus.circle.fill")
                        .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(studio.selected == nil ? Color.folio : .primary)
                .padding(.vertical, 8)
                Section("My library") {
                    if studio.episodes.isEmpty {
                        Text("No episodes yet").foregroundStyle(.secondary)
                    }
                    ForEach(studio.episodes) { episode in
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(episode.title).fontWeight(.medium).lineLimit(2)
                                Text(episode.created, style: .date).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "waveform") }
                        .padding(.vertical, 5)
                        .tag(episode.id)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 195, ideal: 235)
            .safeAreaInset(edge: .bottom) {
                if let status = studio.status {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(status).font(.callout)
                        Button("Cancel") { studio.cancel() }
                    }.padding()
                }
            }
        } detail: {
            Group {
                if let episode = studio.current {
                    EpisodeView(studio: studio, episode: episode).id(episode.id)
                } else if let book = studio.book {
                    Review(studio: studio, book: book).disabled(studio.status != nil)
                } else {
                    welcome.disabled(studio.status != nil)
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
            }
        }
        .fileImporter(isPresented: $studio.showImporter, allowedContentTypes: [.pdf, .plainText]) { result in
            do { studio.open(try result.get()) }
            catch { studio.error = error.localizedDescription }
        }
        .alert("Folio", isPresented: Binding(get: { studio.error != nil }, set: { if !$0 { studio.error = nil } })) {
            Button("OK") { studio.error = nil }
        } message: { Text(studio.error ?? "") }
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            if let image = NSImage(named: "hero") {
                Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 370, maxHeight: 192)
                    .padding(22).background(.white, in: RoundedRectangle(cornerRadius: 26))
            }
            Text("Turn a book into a podcast").font(.system(size: 33, weight: .medium, design: .serif))
            Text("Drop a PDF or TXT file here, then choose a chapter.").foregroundStyle(.secondary)
            Button("Import book…") { studio.showImporter = true }
                .buttonStyle(.borderedProminent).controlSize(.large)
            Button("Try a sample lesson") { studio.sample() }.buttonStyle(.link)
            Label("Your books stay on this Mac", systemImage: "lock").font(.caption).foregroundStyle(.secondary)
        }.padding(30)
    }
}

struct Review: View {
    @Bindable var studio: Studio
    let book: Book
    @State private var aiAvailable = Lesson.supportsAI

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Text("Create an episode").font(.system(size: 30, weight: .medium, design: .serif))
            if book.chapters.count > 1 {
                Picker("Chapter", selection: Binding(get: { studio.chapterIndex }, set: { studio.choose($0) })) {
                    ForEach(book.chapters.indices, id: \.self) { index in
                        Text(book.chapters[index].title).tag(index)
                    }
                }
            }
            TextField("Episode title", text: $studio.title).font(.title3).textFieldStyle(.roundedBorder)
            Text("Source text").font(.headline)
            TextEditor(text: $studio.text)
                .font(.system(size: 15, design: .serif))
                .lineSpacing(4).padding(12).background(.background, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
            Picker("Lesson style", selection: $studio.useAI) {
                Text("Local highlights").tag(false)
                Text("Apple Intelligence").tag(true).disabled(!aiAvailable)
            }.pickerStyle(.segmented)
            Text(studio.useAI ? "Write a short lesson on this Mac using selected passages." :
                    "Narrate key passages and a recall prompt." + (aiAvailable ? "" : " Apple Intelligence is unavailable on this Mac."))
                .foregroundStyle(.secondary)
            HStack {
                Button("Close book") { studio.book = nil; studio.text = ""; studio.title = "" }
                Spacer()
                Button("Create podcast") { studio.create() }
                    .buttonStyle(.borderedProminent)
                    .disabled(studio.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || studio.text.isEmpty)
            }.controlSize(.large)
        }
        .padding(32)
        .onAppear { if !aiAvailable { studio.useAI = false } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            aiAvailable = Lesson.supportsAI
            if !aiAvailable { studio.useAI = false }
        }
    }
}
