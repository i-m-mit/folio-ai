import AVFoundation
import Foundation

private struct WebBook: Decodable {
    let id: UUID
    let title: String
    let created: Double
    let mode: String
    let format: String?
    let engine: String?
    let voice: String
    let host: String?
    let depth: String
    let chapters: [WebChapter]
}

private struct WebChapter: Decodable {
    let title: String
    let status: String
    let script: String?
    let notes: [String]?
    let dialogue: [Topic]?
    let fallbacks: [Int]?
}

extension Library {
    // Copy only finished episodes from a user-selected studio library. Do not
    // read source text into the queue, resume work, or modify the selected folder.
    func importWebLibrary(_ source: URL) async throws -> Int {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let files = FileManager.default
        var known = Set(try load().compactMap(\.importedFrom))
        let folders = try files.contentsOfDirectory(at: source, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        var count = 0
        for folder in folders {
            try Task.checkCancellation()
            let metadata = folder.appending(path: "book.json")
            guard let id = UUID(uuidString: folder.lastPathComponent),
                  try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
                  (try? metadata.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  let data = try? Data(contentsOf: metadata),
                  let book = try? JSONDecoder().decode(WebBook.self, from: data), book.id == id else { continue }
            var options = Options(mode: book.mode, depth: book.depth, duo: book.format == "duo")
            options.setNatural(book.engine == "natural")
            if options.names.contains(book.voice) { options.voice = book.voice }
            if let host = book.host, options.names.contains(host) { options.host = host }
            if options.voice == options.host { options.host = options.names.first { $0 != options.voice }! }
            for (index, chapter) in book.chapters.enumerated() where chapter.status == "ready" {
                try Task.checkCancellation()
                let key = "\(id)/\(index)"
                let url = folder.appending(path: "\(index).m4a")
                guard !known.contains(key), let script = chapter.script, !script.isEmpty,
                      (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                      let audio = try? AVAudioPlayer(contentsOf: url), audio.duration > 0 else { continue }
                let job = Pending(id: UUID(), created: Date(timeIntervalSince1970: book.created / 1000),
                                  title: book.title + " · " + chapter.title, chapter: Chapter(title: chapter.title, text: ""),
                                  options: options, series: book.id, number: index + 1, bookTitle: book.title)
                var episode = Episode(job: job, output: Output(script: script, dialogue: chapter.dialogue,
                                                               notes: chapter.notes, fallbacks: chapter.fallbacks))
                episode.importedFrom = key
                let copy = files.temporaryDirectory.appending(path: "\(UUID()).m4a")
                defer { try? files.removeItem(at: copy) }
                try files.copyItem(at: url, to: copy)
                try save(episode, recording: copy)
                known.insert(key)
                count += 1
            }
        }
        return count
    }
}
