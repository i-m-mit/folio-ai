import Foundation

// Use the same system speech and AAC tools as the original studio. Pass text
// through a private file rather than command-line arguments or a shell.
actor Narrator {
    private var running: Process?

    func record(_ script: String, to url: URL) async throws {
        let files = FileManager.default
        let scratch = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: scratch, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: scratch) }
        let input = scratch.appending(path: "lesson.txt")
        let raw = scratch.appending(path: "speech.aiff")
        let plain = script.replacingOccurrences(of: "[[", with: "")
            .replacingOccurrences(of: "]]", with: "").replacingOccurrences(of: "\0", with: "")
        try plain.write(to: input, atomically: true, encoding: .utf8)
        try await run("/usr/bin/say", ["-v", "Samantha", "-r", "158", "-o", raw.path, "-f", input.path],
                      failure: "Could not record. Check that the Samantha voice is installed in System Settings.")
        try await run("/usr/bin/afconvert", ["-f", "m4af", "-d", "aac", "-b", "64000", raw.path, url.path],
                      failure: "Could not encode the episode as M4A.")
    }

    private func run(_ tool: String, _ arguments: [String], failure: String) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        running = process
        defer { running = nil }
        let status: Int32 = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
                do { try process.run() }
                catch { continuation.resume(throwing: error) }
            }
        } onCancel: {
            Task { await self.stop() }
        }
        try Task.checkCancellation()
        guard status == 0 else { throw FolioError.invalid(failure) }
    }

    private func stop() {
        if let running, running.isRunning { running.terminate() }
    }
}
