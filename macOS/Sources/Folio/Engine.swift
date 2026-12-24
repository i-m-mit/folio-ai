import Foundation

// Each task has a private working directory. The bundled engine never listens
// on a port; only the final M4A and explicitly persisted checkpoints survive.
struct Engine: Sendable {
    let contents: URL
    let models: URL

    init(contents: URL = Bundle.main.bundleURL.appending(path: "Contents"),
         models: URL = URL.applicationSupportDirectory.appending(path: "Folio/Models")) {
        self.contents = contents
        self.models = models
    }

    var ready: Bool {
        ["onnx/model.onnx", "tokenizer.json", "voices/af_heart.bin", "voices/am_michael.bin",
         "voices/af_bella.bin", "voices/bm_george.bin"].allSatisfy {
            FileManager.default.fileExists(atPath: models.appending(path: "kokoro/" + $0).path)
        }
    }

    func call<Input: Encodable & Sendable, Output: Decodable & Sendable>(
        _ action: String, _ input: Input, job: URL? = nil, key: String = "",
        recording: URL? = nil, progress: (@MainActor @Sendable (String) -> Void)? = nil
    ) async throws -> Output {
        let files = FileManager.default
        let scratch = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: scratch, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: scratch) }
        for name in ["teacher", "dialogue"] {
            try files.createSymbolicLink(at: scratch.appending(path: name),
                                         withDestinationURL: contents.appending(path: "Helpers/" + name))
        }
        try files.createSymbolicLink(at: scratch.appending(path: "models"), withDestinationURL: models)
        try JSONEncoder().encode(input).write(to: scratch.appending(path: "input.json"))
        let process = Process()
        process.executableURL = contents.appending(path: "Helpers/node")
        process.arguments = [contents.appending(path: "Resources/Engine/engine.mjs").path, action, models.path, job?.path ?? ""]
        process.currentDirectoryURL = scratch
        // Never inherit developer keys, Node preload hooks or shell configuration.
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": files.homeDirectoryForCurrentUser.path,
                               "TMPDIR": scratch.path, "LANG": "en_US.UTF-8"]
        let pipe = Pipe()
        process.standardInput = pipe
        let monitor = Task {
            guard let progress else { return }
            var last = ""
            while !Task.isCancelled {
                if let label = try? String(contentsOf: scratch.appending(path: "progress"), encoding: .utf8),
                   !label.isEmpty, last != label {
                    last = label
                    await progress(label)
                }
                try? await Task.sleep(for: .milliseconds(350))
            }
        }
        defer { monitor.cancel() }
        let status: Int32 = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
                do {
                    try process.run()
                    if Task.isCancelled { process.terminate() }
                    if !key.isEmpty { try? pipe.fileHandleForWriting.write(contentsOf: Data(key.utf8)) }
                    try? pipe.fileHandleForWriting.close()
                } catch { continuation.resume(throwing: error) }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
        try Task.checkCancellation()
        guard status == 0 else {
            let message = try? String(contentsOf: scratch.appending(path: "error"), encoding: .utf8)
            throw FolioError.invalid(message ?? "The studio task stopped. Try again.")
        }
        let result = try JSONDecoder().decode(Output.self, from: Data(contentsOf: scratch.appending(path: "result.json")))
        if let recording { try files.moveItem(at: scratch.appending(path: "episode.m4a"), to: recording) }
        return result
    }
}
