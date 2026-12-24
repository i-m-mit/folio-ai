import Foundation
import PDFKit

enum FolioError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        switch self { case .invalid(let message): message }
    }
}

struct Chapter: Sendable {
    let title: String
    let text: String
}

struct Book: Sendable {
    let title: String
    let chapters: [Chapter]

    static func read(_ url: URL) throws -> Book {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let properties = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard properties.isRegularFile == true, let size = properties.fileSize, size <= 50_000_000 else {
            throw FolioError.invalid("Choose a PDF or text file up to 50 MB.")
        }
        let title = url.deletingPathExtension().lastPathComponent
        let text: String
        switch url.pathExtension.lowercased() {
        case "txt":
            text = try String(contentsOf: url, encoding: .utf8)
        case "pdf":
            guard let pdf = PDFDocument(url: url), !pdf.isLocked, pdf.allowsCopying else {
                throw FolioError.invalid("Choose a readable PDF that allows copying.")
            }
            guard pdf.pageCount <= 2_000 else { throw FolioError.invalid("Choose a PDF with up to 2,000 pages.") }
            var pages = ""
            for index in 0..<pdf.pageCount {
                try Task.checkCancellation()
                if let page = pdf.page(at: index)?.string {
                    pages += page + "\n\n"
                    guard pages.utf8.count <= 20_000_000 else { throw tooLong }
                }
            }
            text = pages
        default:
            throw FolioError.invalid("Choose a PDF or UTF-8 TXT file.")
        }
        return try Book(title: title, text: text)
    }

    private static let tooLong = FolioError.invalid("Choose a book with up to 5 million characters.")

    init(title: String, text: String) throws {
        guard text.utf16.count <= 5_000_000 else { throw Self.tooLong }
        self.title = title
        let heading = try NSRegularExpression(pattern: #"^(chapter|part|book)\s+([0-9]+|[ivxlcdm]+|one|two|three|four|five|six|seven|eight|nine|ten)\b"#, options: .caseInsensitive)
        var result: [Chapter] = []
        var name = title
        var body = ""
        func flush() throws {
            let content = body.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { return }
            guard result.count < 500 else { throw FolioError.invalid("Choose a book with up to 500 chapters.") }
            result.append(Chapter(title: name, text: content))
            body = ""
        }
        for line in text.split(whereSeparator: \.isNewline) {
            let value = line.trimmingCharacters(in: .whitespaces)
            if value.isEmpty { continue }
            if value.utf8.count <= 160, heading.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil {
                try flush()
                name = value
            } else {
                body += value + "\n"
            }
        }
        try flush()
        guard !result.isEmpty else {
            throw FolioError.invalid("No readable text found. Scanned PDFs need OCR first.")
        }
        chapters = result
    }
}
