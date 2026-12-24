import Foundation
import PDFKit

enum FolioError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        switch self { case .invalid(let message): message }
    }
}

struct Chapter: Codable, Sendable, Equatable {
    var title: String
    var text: String
    var optional: Bool?
    var startPage: Int?
    var endPage: Int?
    var script: String?
    var notes: [String]?
    var dialogue: [Topic]?
    var included: Bool?

    var selected: Bool { included ?? (optional != true) }
    var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 240 &&
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct Book: Codable, Sendable {
    var title: String
    var chapters: [Chapter]

    static func read(_ url: URL, engine: Engine) async throws -> Book {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard url.isFileURL, info.isRegularFile == true, let size = info.fileSize, size <= 50_000_000,
              ["pdf", "epub", "txt"].contains(url.pathExtension.lowercased()) else {
            throw FolioError.invalid("Choose a PDF, DRM-free EPUB or UTF-8 TXT file up to 50 MB.")
        }
        if url.pathExtension.lowercased() == "txt" { _ = try String(contentsOf: url, encoding: .utf8) }
        if url.pathExtension.lowercased() == "pdf" {
            let pdf = try PDFSource(url)
            return try await engine.call("pdf", pdf)
        }
        return try await engine.call("import", ["path": url.path])
    }

    mutating func split(_ index: Int, at offset: Int) {
        let chapter = chapters[index]
        guard chapters.count < 500, offset > 0, offset < chapter.text.utf16.count,
              let range = Range(NSRange(location: offset, length: 0), in: chapter.text) else { return }
        let head = chapter.text[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = chapter.text[range.lowerBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !head.isEmpty, !tail.isEmpty else { return }
        chapters[index].text = head
        chapters[index].startPage = nil
        chapters[index].endPage = nil
        chapters.insert(Chapter(title: String(chapter.title.prefix(225)) + " · Part 2", text: tail,
                                included: chapter.selected), at: index + 1)
    }

    mutating func merge(_ index: Int) {
        guard index + 1 < chapters.count else { return }
        let next = chapters.remove(at: index + 1)
        chapters[index].text += "\n\n" + next.text
        chapters[index].endPage = next.endPage
    }
}

// PDFKit extracts native page text; the shared chapter planner handles nested
// bookmarks, optional front matter and heading-based fallback just like the web.
private struct PDFSource: Encodable, Sendable {
    struct Mark: Encodable, Sendable {
        let title: String
        let dest: [Int]?
        let items: [Mark]
    }
    let title: String
    let pages: [String]
    let outline: [Mark]

    init(_ url: URL) throws {
        guard let pdf = PDFDocument(url: url), !pdf.isLocked, pdf.allowsCopying else {
            throw FolioError.invalid("Choose a readable PDF that allows copying.")
        }
        guard pdf.pageCount <= 2000 else { throw FolioError.invalid("Choose a PDF with up to 2,000 pages.") }
        title = String(url.deletingPathExtension().lastPathComponent.prefix(180))
        var length = 0
        pages = try (0..<pdf.pageCount).map { index in
            try Task.checkCancellation()
            let text = pdf.page(at: index)?.string ?? ""
            length += text.utf16.count
            guard length <= 5_000_000 else { throw FolioError.invalid("Split this PDF into smaller files.") }
            return text.replacingOccurrences(of: #"- *\n+([a-z])"#, with: "$1", options: .regularExpression)
        }
        var remaining = 20_000
        func children(_ parent: PDFOutline?, depth: Int) -> [Mark] {
            guard let parent, depth < 32 else { return [] }
            var marks: [Mark] = []
            for index in 0..<parent.numberOfChildren {
                guard remaining > 0, let item = parent.child(at: index) else { break }
                remaining -= 1
                let page = (item.destination ?? (item.action as? PDFActionGoTo)?.destination)?.page
                marks.append(Mark(title: String((item.label ?? "").prefix(240)), dest: page.map { [pdf.index(for: $0)] },
                                  items: children(item, depth: depth + 1)))
            }
            return marks
        }
        outline = children(pdf.outlineRoot, depth: 0)
    }
}
