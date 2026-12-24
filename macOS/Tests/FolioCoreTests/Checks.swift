import AppKit
import AVFoundation
import Foundation

@main
struct Checks {
    static func main() async throws {
        let files = FileManager.default
        let temporary = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: temporary) }

        let source = temporary.appending(path: "Sample.txt")
        let contents = "Chapter I\r\nThe first idea.\r\nChapter 2: Practice\nA second idea."
        try contents.write(to: source, atomically: true, encoding: .utf8)
        let book = try Book.read(source)
        precondition(book.title == "Sample")
        precondition(book.chapters.map(\.text) == ["The first idea.", "A second idea."])
        precondition(book.chapters[1].title == "Chapter 2: Practice")
        do {
            _ = try Book(title: "Empty", text: " \n ")
            fatalError("Empty text accepted")
        } catch is FolioError {}
        do {
            _ = try Book(title: "Large", text: String(repeating: "a", count: 5_000_001))
            fatalError("Oversized text accepted")
        } catch is FolioError {}

        let pdf = temporary.appending(path: "Test.pdf")
        var box = CGRect(x: 0, y: 0, width: 400, height: 200)
        let context = CGContext(pdf as CFURL, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        let line = NSAttributedString(string: "The solar dial casts a shadow.", attributes: [.font: NSFont.systemFont(ofSize: 14)])
        context.textPosition = CGPoint(x: 10, y: 80)
        CTLineDraw(CTLineCreateWithAttributedString(line), context)
        context.endPDFPage()
        context.closePDF()
        let parsed = try Book.read(pdf)
        precondition(parsed.chapters.first?.text.contains("solar dial") == true)

        let sentences = (1...12).map { "This is a complete sentence about topic \($0)." }
        let passage = sentences.joined(separator: " ")
        let highlights = Lesson.excerpts(passage, limit: 6)
        precondition(highlights.count == 6)
        for (index, value) in highlights.enumerated() {
            precondition(sentences[(2*index)...(2*index+1)].contains(value))
        }
        let script = try await Lesson.write(title: "Time", text: passage, useAI: false)
        precondition(script.contains(highlights.last!) && script.contains("recall"))

        let library = Library(root: temporary.appending(path: "Library"))
        let episode = Episode(title: "Time", script: script, usedAI: false)
        let recording = temporary.appending(path: "fixture.m4a")
        do {
            try library.save(episode, recording: recording)
            fatalError("Published missing recording")
        } catch {}
        let empty = try library.load()
        precondition(empty.isEmpty)
        try Data("stub".utf8).write(to: recording)
        try library.save(episode, recording: recording)
        let loaded = try library.load()
        precondition(loaded.count == 1 && loaded[0].id == episode.id && loaded[0].script == script)
        try files.removeItem(at: library.audio(for: episode))
        let incomplete = try library.load()
        precondition(incomplete.isEmpty)
        print("Passed: TXT and PDF import, limits, highlights, local lesson, library save and recovery")

        if CommandLine.arguments.contains("--voice") {
            let studio = Studio(library: library)
            studio.open(source)
            try await waitForStudio(studio)
            studio.choose(1)
            precondition(studio.text == "A second idea.")
            studio.create()
            try await waitForStudio(studio)
            let saved = try library.load()
            precondition(saved.count == 1 && saved[0].id == studio.current?.id)
            precondition(saved[0].script.contains("A second idea.") && !saved[0].usedAI)
            let player = try AVAudioPlayer(contentsOf: library.audio(for: saved[0]))
            precondition(player.duration > 1)
            print("Verified import → chapter selection → recording → reload (\(Int(player.duration)) seconds)")
        }
    }

    @MainActor
    private static func waitForStudio(_ studio: Studio) async throws {
        let deadline = ContinuousClock.now + .seconds(45)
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
