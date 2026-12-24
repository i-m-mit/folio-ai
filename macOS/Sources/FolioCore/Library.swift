import Foundation

struct Episode: Codable, Identifiable, Sendable {
    let id: UUID
    let title: String
    let script: String
    let created: Date
    let usedAI: Bool

    // Optional fields keep recordings from the first native preview readable.
    var options: Options?
    var dialogue: [Topic]?
    var notes: [String]?
    var fallbacks: [Int]?
    var importedFrom: String?
    var series: UUID?
    var number: Int?

    init(job: Pending, output: Output) {
        id = job.id
        created = job.created
        title = job.title
        script = output.script
        usedAI = job.options.mode == "device"
        options = job.options
        dialogue = output.dialogue
        notes = output.notes
        fallbacks = output.fallbacks
        series = job.series
        number = job.number
    }
}

struct Library: Sendable {
    let root: URL

    init(root: URL = URL.applicationSupportDirectory.appending(path: "Folio/Episodes")) {
        self.root = root
    }

    func audio(for episode: Episode) -> URL {
        root.appending(path: episode.id.uuidString).appending(path: "episode.m4a")
    }

    func directory(_ job: Pending) -> URL {
        root.appending(path: ".queue/\(job.id)")
    }

    func hasScript(_ job: Pending) -> Bool {
        struct Checkpoint: Decodable { let script: String }
        guard let data = try? Data(contentsOf: directory(job).appending(path: "state.json")),
              let state = try? JSONDecoder().decode(Checkpoint.self, from: data) else { return false }
        return !state.script.isEmpty
    }

    func enqueue(_ jobs: [Pending]) throws {
        for job in jobs {
            let folder = directory(job)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(job).write(to: folder.appending(path: "request.json"), options: .atomic)
        }
    }

    func pending() throws -> [Pending] {
        let queue = root.appending(path: ".queue")
        let files = FileManager.default
        guard files.fileExists(atPath: queue.path) else { return [] }
        let folders = try files.contentsOfDirectory(at: queue, includingPropertiesForKeys: nil)
        return folders.compactMap { folder -> Pending? in
            guard let data = try? Data(contentsOf: folder.appending(path: "request.json")),
                  let job = try? JSONDecoder().decode(Pending.self, from: data),
                  job.id.uuidString == folder.lastPathComponent else { return nil }
            if files.fileExists(atPath: root.appending(path: job.id.uuidString + "/episode.json").path) {
                try? files.removeItem(at: folder)
                return nil
            }
            return job
        }.sorted { ($0.created, $0.number ?? 0) < ($1.created, $1.number ?? 0) }
    }

    func load() throws -> [Episode] {
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let folders = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        return folders.compactMap { folder -> Episode? in
            guard let id = UUID(uuidString: folder.lastPathComponent),
                  let data = try? Data(contentsOf: folder.appending(path: "episode.json")),
                  let episode = try? JSONDecoder().decode(Episode.self, from: data),
                  episode.id == id, files.fileExists(atPath: audio(for: episode).path) else { return nil }
            return episode
        }.sorted { $0.created == $1.created ? ($0.number ?? 0) < ($1.number ?? 0) : $0.created > $1.created }
    }

    // Publish audio and transcript together, never a partially recorded episode.
    func save(_ episode: Episode, recording: URL) throws {
        let files = FileManager.default
        let staging = root.appending(path: ".recording-\(episode.id)")
        try files.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: staging) }
        try JSONEncoder().encode(episode).write(to: staging.appending(path: "episode.json"))
        try files.moveItem(at: recording, to: staging.appending(path: "episode.m4a"))
        try files.moveItem(at: staging, to: audio(for: episode).deletingLastPathComponent())
    }
}
