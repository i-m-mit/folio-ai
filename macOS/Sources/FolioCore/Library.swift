import Foundation

struct Episode: Codable, Identifiable, Sendable {
    let id: UUID
    let title: String
    let script: String
    let created: Date
    let usedAI: Bool

    init(title: String, script: String, usedAI: Bool) {
        id = UUID()
        created = Date()
        self.title = title
        self.script = script
        self.usedAI = usedAI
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
        }.sorted { $0.created > $1.created }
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
