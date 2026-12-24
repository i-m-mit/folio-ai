import AppKit
import AVFoundation

@main
struct Checks {
    @MainActor static func main() async throws {
        let files = FileManager.default
        let temp = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: temp) }
        let engine = Engine(contents: URL(fileURLWithPath: ProcessInfo.processInfo.environment["FOLIO_TEST_ENGINE"]!),
                            models: temp.appending(path: "Models"))
        let library = Library(root: temp.appending(path: "Episodes"))
        let studio = Studio(library: library, engine: engine)
        try checkBookGroups()
        let source = temp.appending(path: "Sample.txt")
        let passage = "Liquid water absorbs heat from sunlight and evaporates. Water vapor rises and cools, forming droplets in clouds. When droplets join together and become heavy enough, they fall as rain. The rainfall replenishes lakes and rivers."
        try "Chapter I\r\nThe first idea.\r\nChapter 2: Practice\n\(passage)".write(to: source, atomically: true, encoding: .utf8)
        studio.open(source)
        try await wait(studio)
        guard var book = studio.book else { fatalError("Missing import") }
        precondition(book.title == "Sample" && book.chapters.map(\.text) == ["The first idea.", passage])
        book.split(1, at: 12)
        precondition(book.chapters.count == 3 && book.chapters[1].text == "Liquid water")
        book.merge(1)
        precondition(book.chapters.count == 2 && book.chapters[1].text.hasSuffix("rivers."))
        let long = Chapter(title: "Long", text: String(repeating: passage + " ", count: 65))
        let plan: Plan = try await engine.call("plan", PlanRequest(chapters: [long], depth: "deep", mode: "device"))
        precondition(plan.sections >= 3 && plan.minutes > 1)

        let pdf = temp.appending(path: "Test.pdf")
        var box = CGRect(x: 0, y: 0, width: 400, height: 200)
        let context = CGContext(pdf as CFURL, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        let line = NSAttributedString(string: "The solar dial casts a shadow.", attributes: [.font: NSFont.systemFont(ofSize: 14)])
        context.textPosition = CGPoint(x: 10, y: 80)
        CTLineDraw(CTLineCreateWithAttributedString(line), context)
        context.endPDFPage()
        context.closePDF()
        let parsed = try await Book.read(pdf, engine: engine)
        precondition(parsed.chapters.first?.text.contains("solar dial") == true)

        let epub = temp.appending(path: "Test.epub")
        let folder = temp.appending(path: "src")
        try files.createDirectory(at: folder.appending(path: "META-INF"), withIntermediateDirectories: true)
        for (name, contents) in [
            "META-INF/container.xml": "<container><rootfile full-path='book.opf'/></container>",
            "book.opf": "<package><manifest><item id='b' href='b.xhtml' media-type='application/xhtml+xml'/></manifest><spine><itemref idref='b'/></spine></package>",
            "b.xhtml": "<html><body><h1>Water cycle</h1><p>\(passage)</p></body></html>"
        ] {
            try contents.write(to: folder.appending(path: name), atomically: true, encoding: .utf8)
        }
        let zip = Process()
        zip.currentDirectoryURL = folder
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-qr", epub.path, "."]
        try zip.run()
        zip.waitUntilExit()
        let epubBook = try await Book.read(epub, engine: engine)
        precondition(epubBook.chapters.first?.title == "Water cycle")
        let questions: [Question] = try await engine.call("quiz", QuizRequest(script: passage, device: false, previous: [], single: false))
        precondition(!questions.isEmpty && questions.allSatisfy { $0.options.contains($0.answer) && passage.contains($0.quote) })
        let paid = Pending(id: UUID(), created: Date(), title: "Test", chapter: long, options: Options(mode: "ai"))
        try library.enqueue([paid])
        studio.load()
        precondition(studio.pending.first?.paid == true && studio.status == nil)
        studio.discard(paid)
        let empty = try library.pending()
        precondition(empty.isEmpty)
        print("Passed: bundled engine, PDF/TXT/EPUB, split and merge, planning, quiz, manual paid recovery")

        if CommandLine.arguments.contains("--voice") {
            studio.options = Options()
            studio.create()
            try await wait(studio)
            let saved = try library.load()
            precondition(saved.count == 2 && saved[1].script.contains("droplets") && studio.pending.isEmpty)
            precondition(studio.libraryBooks.count == 1 && saved.allSatisfy { $0.bookTitle == "Sample" })
            let player = try AVAudioPlayer(contentsOf: library.audio(for: saved[1]))
            precondition(player.duration > 1)
            try await checkPlayback(library: library, engine: engine, episodes: saved)
            let web = temp.appending(path: "Web")
            let id = UUID()
            let original = web.appending(path: id.uuidString)
            try files.createDirectory(at: original, withIntermediateDirectories: true)
            let metadata = """
                {"id":"\(id)","title":"Sample","created":1234000,"mode":"local","depth":"brief","voice":"Samantha","chapters":[
                  {"title":"Test","status":"ready","script":"Saved script."},{"title":"Later","status":"queued"}]}
                """
            try metadata.write(to: original.appending(path: "book.json"), atomically: true, encoding: .utf8)
            try files.copyItem(at: library.audio(for: saved[1]), to: original.appending(path: "0.m4a"))
            let copied = try await library.importWebLibrary(web)
            let duplicate = try await library.importWebLibrary(web)
            precondition(copied == 1 && duplicate == 0 && files.fileExists(atPath: original.appending(path: "0.m4a").path))
            studio.load()
            precondition(studio.libraryBooks.count == 2 && studio.libraryBooks.last?.id == id)
            precondition(studio.libraryBooks.last?.episodes.first?.bookTitle == "Sample")
            studio.edition(saved[0], cast: Options(), adapt: false)
            try await wait(studio)
            studio.load()
            let group = studio.libraryBooks[0]
            precondition(group.episodes.map(\.number) == [1, 1, 2] && group.episodes[0].id == saved[0].id)
            precondition(group.episodes[1].id == studio.selected && group.nextChapter(after: group.episodes[1])?.id == saved[1].id)
            print("Verified local batch → M4A → reload (\(Int(player.duration)) seconds)")
            // A paid lesson with its script already checkpointed must not need a
            // credential or send any text to the cloud when retrying narration.
            try library.enqueue([paid])
            let final = Chapter(title: "Saved", text: "", script: "A completed lesson stays on this Mac.")
            try JSONEncoder().encode(final).write(to: library.directory(paid).appending(path: "state.json"))
            precondition(library.hasScript(paid))
            studio.load()
            studio.run([paid])
            try await wait(studio)
            precondition(studio.current?.script == final.script && studio.pending.isEmpty)
        }

        if CommandLine.arguments.contains("--studio") {
            let models = URL(fileURLWithPath: "../podcast-studio/models/kokoro").standardizedFileURL
            studio.install(folder: models)
            try await wait(studio)
            precondition(studio.installed && studio.device)
            studio.sample()
            studio.options = Options(mode: "device", depth: "brief", duo: true)
            studio.options.setNatural(true)
            studio.create()
            try await wait(studio)
            guard let episode = studio.current, let topic = episode.dialogue?.first else { fatalError("Missing dialogue") }
            precondition(topic.start == 0 && topic.lines.count == 6)
            let questions: [Question] = try await engine.call("quiz", QuizRequest(script: episode.script, device: true, previous: [], single: false))
            precondition(!questions.isEmpty)
            let player = try AVAudioPlayer(contentsOf: library.audio(for: episode))
            print("Verified Apple Intelligence + Kokoro, \(topic.lines.count) turns, \(Int(player.duration))s, \(questions.filter { $0.generated == true }.count) AI questions")
            var cast = studio.options
            cast.setNatural(false)
            studio.edition(episode, cast: cast, adapt: false)
            try await wait(studio)
            precondition(studio.current?.dialogue?.first?.lines == topic.lines && studio.current?.id != episode.id)
            print("Verified independent system voice edition")
        }
    }

    static func checkBookGroups() throws {
        let series = UUID()
        func recording(_ title: String, _ id: UUID?, _ number: Int?, bookTitle: String? = nil) -> Episode {
            let job = Pending(id: UUID(), created: Date(), title: title, chapter: Chapter(title: title, text: "Sample"),
                              options: Options(), series: id, number: number, bookTitle: bookTitle)
            return Episode(job: job, output: Output(script: "Sample", dialogue: nil, notes: nil, fallbacks: nil))
        }
        let first = recording("Clouds · Water", series, 1)
        let third = recording("Clouds · Rain", series, 3)
        let other = recording("Clouds · Water", UUID(), 1)
        let standalone = recording("Clouds · Water", nil, nil)
        let legacy = try JSONDecoder().decode(Episode.self, from: JSONEncoder().encode(first))
        let groups = LibraryBook.group([third, other, standalone, legacy])
        precondition(groups.map(\.id) == [series, other.bookID, standalone.id])
        precondition(groups[0].title == "Clouds" && groups[0].episodes.map(\.id) == [first.id, third.id])
        precondition(groups[0].chapterTitle(first) == "Water" && groups[0].nextChapter(after: first)?.id == third.id)
        precondition(groups[0].nextChapter(after: third) == nil)
        let named = recording("Earth · Vol. 1 · Rain · Part I", UUID(), 1, bookTitle: "Earth · Vol. 1")
        precondition(LibraryBook.group([named])[0].chapterTitle(named) == "Rain · Part I")
        print("Verified book identity, legacy titles, chapter order and skipped chapters")
    }

    @MainActor
    static func checkPlayback(library: Library, engine: Engine, episodes: [Episode]) async throws {
        let suite = "FolioTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let playback = Playback(defaults: defaults, volume: 0, systemControls: false)
        let studio = Studio(library: library, engine: engine, playback: playback)
        studio.load()
        studio.selected = episodes[1].id
        let first = try playback.track(for: episodes[1], in: library)
        playback.play(first)
        studio.selected = nil
        try await Task.sleep(for: .milliseconds(750))
        precondition(playback.playing && first.position > 0 && playback.current === first)
        studio.selected = episodes[0].id
        let other = try playback.track(for: episodes[0], in: library)
        playback.seek(other, to: 0.25)
        let before = first.position
        try await Task.sleep(for: .milliseconds(500))
        precondition(first.position > before && other.position == 0.25 && playback.current === first)
        studio.selected = episodes[1].id
        let reopened = try playback.track(for: episodes[1], in: library)
        precondition(reopened === first && playback.playing)
        studio.playPreview("Heart")
        precondition(!playback.playing && playback.previewing == "Heart")
        playback.toggle(first)
        precondition(playback.playing && playback.previewing == nil)
        playback.speed = 1.25
        playback.play(other)
        let saved = first.position
        precondition(saved > 0 && playback.current === other)
        playback.dismiss()
        precondition(!playback.playing && playback.current == nil)
        let restored = try playback.track(for: episodes[1], in: library)
        precondition(restored.position == saved && defaults.double(forKey: "playbackRate") == 1.25)
        playback.seek(restored, to: restored.duration - 0.2)
        playback.play(restored)
        try await Task.sleep(for: .seconds(1))
        precondition(!playback.playing && playback.current == nil && restored.position == 0)
        playback.play(other)
        playback.forget(episodes[0])
        precondition(playback.current == nil && defaults.object(forKey: other.positionKey) == nil)
        precondition(studio.error == nil)
        print("Verified muted playback across navigation, voice preview, switching, resume, completion and removal")
    }

    @MainActor
    static func wait(_ studio: Studio) async throws {
        let deadline = ContinuousClock.now + .seconds(300)
        while studio.status != nil {
            if ContinuousClock.now >= deadline {
                studio.cancel()
                throw FolioError.invalid("Timed out: \(studio.status ?? "")")
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        if let error = studio.error { throw FolioError.invalid(error) }
    }
}
