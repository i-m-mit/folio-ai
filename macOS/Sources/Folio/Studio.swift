import AVFoundation
import AppKit
import SwiftUI

@MainActor @Observable
final class Studio {
    let library: Library
    var episodes: [Episode] = []
    var selected: UUID?
    var book: Book?
    var chapterIndex = 0
    var title = ""
    var text = ""
    var useAI = false
    var status: String?
    var error: String?
    var showImporter = false
    private var job: Task<Void, Never>?

    init(library: Library = Library()) { self.library = library }

    var current: Episode? { episodes.first { $0.id == selected } }

    func load() {
        do { episodes = try library.load() }
        catch { self.error = error.localizedDescription }
    }

    func open(_ url: URL) {
        guard job == nil else { return }
        status = "Reading book…"
        job = Task {
            defer { finish() }
            do {
                let reader = Task.detached(priority: .userInitiated) { try Book.read(url) }
                let book = try await withTaskCancellationHandler { try await reader.value } onCancel: { reader.cancel() }
                try Task.checkCancellation()
                review(book)
            } catch { report(error) }
        }
    }

    func sample() {
        do {
            try review(Book(title: "How a sundial works", text: """
                The Earth turns on its axis once each day. As a result, the sun appears to travel across the sky. A sundial uses this apparent movement to tell the time.
                The raised part of the dial is called a gnomon. It casts a shadow across a surface marked with hour lines. On a traditional horizontal sundial, the sloping edge of the gnomon points toward the celestial pole.
                A sundial measures local solar time, which can differ from the time on your clock. For example, two towns in the same time zone may see the sun reach its highest point at different times.
                """))
        } catch { report(error) }
    }

    private func review(_ book: Book) {
        selected = nil
        self.book = book
        choose(0)
    }

    func choose(_ index: Int) {
        guard let book, book.chapters.indices.contains(index) else { return }
        chapterIndex = index
        let chapter = book.chapters[index]
        title = chapter.title == book.title ? book.title : "\(book.title) · \(chapter.title)"
        text = chapter.text
    }

    func create() {
        guard job == nil else { return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = text
        let ai = useAI
        status = ai ? "Writing on this Mac…" : "Selecting highlights…"
        job = Task {
            let recording = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
            defer {
                try? FileManager.default.removeItem(at: recording)
                finish()
            }
            do {
                let script = try await Lesson.write(title: name, text: source, useAI: ai)
                try Task.checkCancellation()
                status = "Recording narration…"
                try await Narrator().record(script, to: recording)
                try Task.checkCancellation()
                guard try AVAudioPlayer(contentsOf: recording).duration > 0 else {
                    throw FolioError.invalid("Unable to play this recording. Try another voice in System Settings.")
                }
                let episode = Episode(title: name, script: script, usedAI: ai)
                try library.save(episode, recording: recording)
                episodes.insert(episode, at: 0)
                selected = episode.id
            } catch { report(error) }
        }
    }

    func cancel() { job?.cancel() }

    private func finish() {
        job = nil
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
        } catch { report(error) }
    }
}
