import SwiftUI

struct Review: View {
    @Bindable var studio: Studio
    @Binding var book: Book
    @State private var editing: Int?
    @State private var plan: Plan?
    @State private var confirmPaid = false
    private var selected: [Chapter] { book.chapters.filter(\.selected) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Review your book").font(.system(size: 29, weight: .medium, design: .serif))
            TextField("Podcast title", text: $book.title).font(.title3).textFieldStyle(.roundedBorder)
            HStack(alignment: .top, spacing: 20) {
                chapters
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("Lesson", systemImage: "sparkles").font(.headline)
                        Picker("Writer", selection: $studio.options.mode) {
                            Text("Apple Intelligence").tag("device").disabled(!studio.device)
                            Text("Local highlights").tag("local")
                            Text("OpenAI · Paid").tag("ai")
                        }
                        Picker("Length", selection: $studio.options.depth) {
                            Text("Quick summary").tag("brief")
                            Text("Deep dive").tag("deep")
                        }
                        if studio.options.mode == "ai" {
                            Label("Selected text goes to OpenAI. API charges apply. Set your key in Settings.", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        } else {
                            Text(studio.options.mode == "device" ? "Apple Intelligence explains key ideas and examples on your Mac." : "Listen to key passages and practice recall, entirely offline.")
                                .foregroundStyle(.secondary)
                        }
                        Divider()
                        Label("Cast", systemImage: "waveform").font(.headline)
                        Picker("Format", selection: $studio.options.duo) {
                            Text("Two hosts").tag(true).disabled(!studio.device)
                            Text("Solo lesson").tag(false)
                        }
                        CastControls(studio: studio, cast: $studio.options)
                        if !studio.device { Text(Lesson.availability).font(.caption).foregroundStyle(.secondary) }
                    }.padding(.trailing, 6).fixedSize(horizontal: false, vertical: true)
                }.frame(minWidth: 265, idealWidth: 320, maxWidth: 350)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(selected.count) of \(book.chapters.count) \(book.chapters.count == 1 ? "chapter" : "chapters") selected").font(.headline)
                    if let plan, !selected.isEmpty {
                        Text("About \(max(1, Int(plan.minutes.rounded()))) min · \(plan.sections) \(plan.sections == 1 ? "section" : "sections")" +
                             (studio.options.mode == "ai" ? " · ~\(plan.sections) paid requests" : ""))
                            .font(.callout).foregroundStyle(.secondary)
                    } else if !selected.isEmpty {
                        Text("Estimating listening time…").font(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Close book") { studio.book = nil }
                Button("Create podcast") {
                    if studio.options.mode == "ai" { confirmPaid = true } else { studio.create() }
                }.buttonStyle(.borderedProminent)
                    .disabled(selected.isEmpty || plan == nil || !selected.allSatisfy(\.valid) || book.title.isEmpty)
            }.controlSize(.large)
        }
        .padding(24)
        .task(id: PlanRequest(chapters: selected, depth: studio.options.depth, mode: studio.options.mode)) {
            plan = nil
            guard !selected.isEmpty else { return }
            do {
                try await Task.sleep(for: .milliseconds(200))
                let result: Plan = try await studio.engine.call("plan", PlanRequest(chapters: selected, depth: studio.options.depth, mode: studio.options.mode))
                try Task.checkCancellation()
                plan = result
            } catch { if !Task.isCancelled { studio.error = error.localizedDescription } }
        }
        .confirmationDialog("Send selected text to OpenAI for about \(plan?.sections ?? 0) paid requests?", isPresented: $confirmPaid, titleVisibility: .visible) {
            Button("Create with OpenAI") { studio.create() }
        }
        .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if let index = editing {
                ChapterEditor(book: $book, index: index, text: book.chapters[index].text)
            }
        }
    }

    private var chapters: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Chapters").font(.headline)
                Spacer()
                let all = selected.count == book.chapters.count
                Button(all ? "Deselect all" : "Select all") {
                    for index in book.chapters.indices { book.chapters[index].included = !all }
                }.buttonStyle(.link)
            }
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(book.chapters.indices, id: \.self) { index in
                        let chapter = book.chapters[index]
                        HStack(alignment: .top, spacing: 8) {
                            Toggle("Include chapter \(index + 1)", isOn: Binding(get: { chapter.selected }, set: { book.chapters[index].included = $0 })).labelsHidden()
                            VStack(alignment: .leading, spacing: 5) {
                                TextField("Chapter title", text: $book.chapters[index].title).textFieldStyle(.plain).fontWeight(.medium)
                                HStack {
                                    if let start = chapter.startPage { Text("PDF \(start)–\(chapter.endPage ?? start)") }
                                    Text("\(chapter.text.split(whereSeparator: \.isWhitespace).count) words")
                                    if chapter.optional == true { Text("Optional") }
                                }.font(.caption).foregroundStyle(.secondary)
                                if book.chapters.count <= 3 {
                                    Text(verbatim: String(chapter.text.prefix(650))).font(.system(size: 14, design: .serif))
                                        .lineSpacing(3).lineLimit(book.chapters.count == 1 ? 10 : 3).padding(.top, 5)
                                    Button("Edit source text…") { editing = index }.buttonStyle(.link).padding(.top, 4)
                                }
                            }
                            Button { editing = index } label: { Image(systemName: "pencil") }.help("Edit text, split or merge")
                        }.padding(12).background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }.frame(maxWidth: .infinity)
    }
}

private struct ChapterEditor: View {
    @Binding var book: Book
    let index: Int
    @State var text: String
    @Environment(\.dismiss) private var dismiss
    @State private var showHint = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(book.chapters[index].title).font(.title2).lineLimit(2)
            TextEditor(text: $text).font(.body).lineSpacing(4)
            if showHint { Text("Place the cursor between two passages first.").foregroundStyle(.secondary) }
            HStack {
                Button("Split at cursor") {
                    guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { showHint = true; return }
                    var draft = book
                    draft.chapters[index].text = text
                    draft.split(index, at: editor.selectedRange().location)
                    guard draft.chapters.count > book.chapters.count else { showHint = true; return }
                    book = draft
                    dismiss()
                }.disabled(book.chapters.count >= 500)
                Button("Merge with next") {
                    book.chapters[index].text = text
                    book.merge(index)
                    dismiss()
                }.disabled(index + 1 >= book.chapters.count)
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") { book.chapters[index].text = text; dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 640, height: 470)
    }
}

struct CastControls: View {
    let studio: Studio
    @Binding var cast: Options

    var body: some View {
        Picker("Voices", selection: Binding(get: { cast.natural }, set: { cast.setNatural($0) })) {
            Text("Natural · Kokoro").tag(true).disabled(!studio.installed)
            Text("Mac system · Faster").tag(false)
        }
        if cast.duo { voice("Host", host: true) }
        voice(cast.duo ? "Expert" : "Narrator", host: false)
        if !studio.installed {
            SettingsLink { Label("Preview & install Kokoro", systemImage: "arrow.down.circle") }.buttonStyle(.link)
        }
    }

    private func voice(_ label: String, host: Bool) -> some View {
        let name = host ? cast.host : cast.voice
        return HStack {
            Picker(label, selection: Binding(get: { name }, set: { new in
                if host {
                    if cast.voice == new { cast.voice = cast.host }
                    cast.host = new
                } else {
                    if cast.host == new { cast.host = cast.voice }
                    cast.voice = new
                }
            })) {
                ForEach(cast.names, id: \.self) { name in
                    let accent = ["George": "UK", "Daniel": "UK", "Rishi": "India", "Karen": "Australia"][name] ?? "US"
                    Text(name + " · " + accent).tag(name)
                }
            }
            if cast.natural {
                Button { studio.playPreview(name) } label: {
                    Image(systemName: studio.playback.previewing == name ? "stop.fill" : "play.fill")
                }.help("Preview \(name)")
            }
        }.onDisappear { studio.playback.stopPreview() }
    }
}
