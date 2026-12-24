import AVFoundation
import AppKit
import SwiftUI

@MainActor @Observable
final class Studio {
    let library: Library
    let engine: Engine
    var episodes: [Episode] = []
    var pending: [Pending] = []
    var selected: UUID?
    var book: Book?
    var options = Options()
    var device = Lesson.supportsAI
    var installed: Bool
    var status: String?
    var error: String?
    var showImporter = false
    var active: UUID?
    var previewing: String?
    var importSummary: String?
    private var preview: AVAudioPlayer?
    private var job: Task<Void, Never>?

    init(library: Library = Library(), engine: Engine = Engine()) {
        self.library = library
        self.engine = engine
        installed = engine.ready
        defaults()
    }

    func defaults() {
        let prefs = UserDefaults.standard
        options.mode = device && !prefs.bool(forKey: "preferLocal") ? "device" : "local"
        options.duo = device && !prefs.bool(forKey: "preferSolo")
        options.depth = prefs.bool(forKey: "preferBrief") ? "brief" : "deep"
        options.setNatural(installed && !prefs.bool(forKey: "preferSystem"))
        options.model = prefs.string(forKey: "cloudModel") ?? "gpt-4.1-mini"
    }

    func refresh() {
        device = Lesson.supportsAI
        installed = engine.ready
        if !device {
            if options.mode == "device" { options.mode = "local" }
            options.duo = false
        }
        if !installed && options.natural { options.setNatural(false) }
    }

    var current: Episode? { episodes.first { $0.id == selected } }

    func load() {
        do {
            episodes = try library.load()
            pending = try library.pending()
        } catch { self.error = error.localizedDescription }
    }

    func open(_ url: URL) {
        guard job == nil else { return }
        status = "Finding chapters…"
        job = Task { [self] in
            defer { finish() }
            do {
                let parsed = try await Book.read(url, engine: engine)
                try Task.checkCancellation()
                review(parsed)
            } catch { report(error) }
        }
    }

    func sample() {
        review(Book(title: "How a sundial works", chapters: [Chapter(title: "How a sundial works", text: """
            The Earth turns on its axis once each day. As a result, the sun appears to travel across the sky. A sundial uses this apparent movement to tell the time.
            The raised part of the dial is called a gnomon. It casts a shadow across a surface marked with hour lines. On a traditional horizontal sundial, the sloping edge of the gnomon points toward the celestial pole.
            A sundial measures local solar time, which can differ from the time on your clock. For example, two towns in the same time zone may see the sun reach its highest point at different times.
            """)]))
    }

    private func review(_ book: Book) {
        refresh()
        defaults()
        selected = nil
        self.book = book
    }

    func create() {
        guard let book, job == nil else { return }
        let chapters = book.chapters.filter(\.selected)
        let title = book.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !chapters.isEmpty, !title.isEmpty, title.count <= 240, chapters.allSatisfy(\.valid),
              chapters.reduce(0, { $0 + $1.text.utf16.count }) <= 5_000_000 else {
            error = "Check the selected chapters. Titles must be 1–240 characters and text up to 5 million characters."
            return
        }
        let series = UUID(), date = Date()
        let jobs = chapters.enumerated().map { index, chapter in
            Pending(id: UUID(), created: date, title: title == chapter.title ? title : title + " · " + chapter.title,
                    chapter: chapter, options: options, series: series, number: index + 1)
        }
        enqueue(jobs)
    }

    func edition(_ episode: Episode, cast: Options, adapt: Bool) {
        let chapter = Chapter(title: episode.title, text: "", script: episode.script, notes: episode.notes,
                              dialogue: adapt ? nil : episode.dialogue)
        let label = adapt ? "Two hosts" : cast.cast
        enqueue([Pending(id: UUID(), created: Date(), title: episode.title + " · " + label,
                         chapter: chapter, options: cast)])
    }

    private func enqueue(_ jobs: [Pending]) {
        guard job == nil else { return }
        do {
            try library.enqueue(jobs)
            pending += jobs
            book = nil
            run(jobs)
        } catch { load(); report(error) }
    }

    func run(_ jobs: [Pending]) {
        guard job == nil, !jobs.isEmpty else { return }
        stopPreview()
        status = "Preparing episodes…"
        job = Task { [self] in
            defer { finish() }
            let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                                reason: "Creating podcast episodes")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            for (index, item) in jobs.enumerated() {
                if Task.isCancelled { return }
                active = item.id
                let prefix = jobs.count > 1 ? "\(index+1)/\(jobs.count) · " : ""
                status = prefix + "Preparing…"
                let recording = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
                defer { try? FileManager.default.removeItem(at: recording) }
                do {
                    let key = item.paid && !library.hasScript(item) ? try APIKey.read() : ""
                    let output: Output = try await engine.call("generate", item, job: library.directory(item),
                                                              key: key, recording: recording) { [weak self] label in
                        if self?.active == item.id { self?.status = prefix + label }
                    }
                    try Task.checkCancellation()
                    guard try AVAudioPlayer(contentsOf: recording).duration > 0 else {
                        throw FolioError.invalid("Empty recording. Check your voices and retry.")
                    }
                    let episode = Episode(job: item, output: output)
                    try library.save(episode, recording: recording)
                    let insert = episodes.firstIndex { $0.created < episode.created ||
                        ($0.created == episode.created && ($0.number ?? 0) > (episode.number ?? 0)) }
                    episodes.insert(episode, at: insert ?? episodes.count)
                    pending.removeAll { $0.id == item.id }
                    try? FileManager.default.removeItem(at: library.directory(item))
                    if index == 0 { selected = episode.id }
                } catch {
                    report(error)
                    return
                }
            }
        }
    }

    func discard(_ item: Pending) {
        guard job == nil else { return }
        do {
            try FileManager.default.removeItem(at: library.directory(item))
            pending.removeAll { $0.id == item.id }
        } catch { report(error) }
    }

    func install(folder: URL? = nil) {
        guard job == nil, !installed else { return }
        status = "Preparing voices…"
        job = Task { [self] in
            let scoped = folder?.startAccessingSecurityScopedResource() ?? false
            defer {
                if scoped { folder?.stopAccessingSecurityScopedResource() }
                try? FileManager.default.removeItem(at: engine.models.appending(path: "kokoro.installing"))
                finish()
            }
            do {
                let _: Bool = try await engine.call("install", ["folder": folder?.path]) { [weak self] value in
                    if self?.job != nil { self?.status = value }
                }
                refresh()
                options.setNatural(installed && !UserDefaults.standard.bool(forKey: "preferSystem"))
            } catch { report(error) }
        }
    }

    func removeVoices() {
        guard job == nil else { return }
        do {
            try FileManager.default.trashItem(at: engine.models.appending(path: "kokoro"), resultingItemURL: nil)
            refresh()
        } catch { report(error) }
    }

    func importLibrary(_ folder: URL) {
        guard job == nil else { return }
        status = "Copying finished episodes…"
        importSummary = nil
        job = Task {
            defer { load(); finish() }
            do {
                let count = try await library.importWebLibrary(folder)
                importSummary = count == 0 ? "No new finished episodes found." : "Imported \(count) episodes."
            } catch { report(error) }
        }
    }

    func playPreview(_ voice: String) {
        let wasPlaying = previewing == voice && preview?.isPlaying == true
        stopPreview()
        guard !wasPlaying, Options.naturalNames.contains(voice) else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: engine.contents.appending(path: "Resources/voices/\(voice).wav"))
            preview = player
            previewing = voice
            player.play()
            Task { [weak self, weak player] in
                while player?.isPlaying == true { try? await Task.sleep(for: .milliseconds(200)) }
                if self?.preview === player { self?.stopPreview() }
            }
        } catch { report(error) }
    }

    func stopPreview() { preview?.stop(); preview = nil; previewing = nil }
    func cancel() { job?.cancel() }

    private func finish() {
        job = nil
        active = nil
        status = nil
    }

    private func report(_ error: Error) {
        if !Task.isCancelled { self.error = error.localizedDescription }
    }

    func remove(_ episode: Episode) {
        do {
            try FileManager.default.trashItem(at: library.audio(for: episode).deletingLastPathComponent(), resultingItemURL: nil)
            selected = nil
            episodes.removeAll { $0.id == episode.id }
            for prefix in ["score.", "position."] { UserDefaults.standard.removeObject(forKey: prefix + episode.id.uuidString) }
        } catch { report(error) }
    }
}
