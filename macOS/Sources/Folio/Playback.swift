import AVFoundation
import MediaPlayer
import Observation

/// Browsing an episode prepares its controls without replacing the one being heard.
@MainActor @Observable
final class Track {
    let episode: Episode
    fileprivate let player: AVAudioPlayer
    fileprivate(set) var position: Double
    var duration: Double { player.duration }
    var positionKey: String { "position." + episode.id.uuidString }

    fileprivate init(_ episode: Episode, url: URL, defaults: UserDefaults, volume: Float) throws {
        self.episode = episode
        player = try AVAudioPlayer(contentsOf: url)
        position = 0
        player.enableRate = true
        player.volume = volume
        let saved = defaults.double(forKey: positionKey)
        position = saved < duration ? max(0, saved) : 0
        player.currentTime = position
    }
}

@MainActor @Observable
final class Playback {
    private(set) var current: Track?
    private(set) var playing = false
    private(set) var previewing: String?
    var speed: Double {
        didSet {
            defaults.set(speed, forKey: "playbackRate")
            current?.player.rate = Float(speed)
            publish()
        }
    }
    var onError: ((String) -> Void)?
    private let defaults: UserDefaults
    private let volume: Float
    private let systemControls: Bool
    private var preview: AVAudioPlayer?
    private var ticker: Task<Void, Never>?
    private var commands: [(MPRemoteCommand, Any)] = []

    init(defaults: UserDefaults = .standard, volume: Float = 1, systemControls: Bool = true) {
        self.defaults = defaults
        self.volume = volume
        self.systemControls = systemControls
        speed = defaults.object(forKey: "playbackRate") as? Double ?? 1
    }

    func track(for episode: Episode, in library: Library) throws -> Track {
        if let current, current.episode.id == episode.id { return current }
        return try Track(episode, url: library.audio(for: episode), defaults: defaults, volume: volume)
    }

    func toggle(_ track: Track) {
        if current === track && playing { pause() } else { play(track) }
    }

    func play(_ track: Track) {
        stopPreview()
        if current !== track { pause() }
        let player = track.player
        if track.position >= track.duration { seek(track, to: 0) }
        player.rate = Float(speed)
        guard player.play() else {
            onError?("Could not play this episode.")
            return
        }
        current = track
        playing = true
        publish()
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard let self, let track = self.current, self.playing else { return }
                guard track.player.isPlaying else {
                    self.seek(track, to: 0)
                    self.dismiss()
                    return
                }
                let previous = Int(track.position / 5)
                track.position = track.player.currentTime
                if previous != Int(track.position / 5) { self.save(track) }
            }
        }
    }

    func pause() {
        guard let current, playing else { return }
        ticker?.cancel()
        current.player.pause()
        playing = false
        current.position = current.player.currentTime
        save(current)
        publish()
    }

    func seek(_ track: Track, to seconds: Double) {
        track.position = min(max(0, seconds), track.duration)
        track.player.currentTime = track.position
        save(track)
        if current === track { publish() }
    }

    private func save(_ track: Track) {
        defaults.set(track.position, forKey: track.positionKey)
    }

    func dismiss() {
        guard let current else { return }
        pause()
        current.player.stop()
        self.current = nil
        if systemControls {
            for (command, token) in commands { command.removeTarget(token) }
            commands.removeAll()
            MPNowPlayingInfoCenter.default().playbackState = .stopped
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
    }

    func forget(_ episode: Episode) {
        if current?.episode.id == episode.id { dismiss() }
        defaults.removeObject(forKey: "position." + episode.id.uuidString)
    }

    func playPreview(_ voice: String, url: URL) throws {
        let wasPlaying = previewing == voice && preview?.isPlaying == true
        stopPreview()
        guard !wasPlaying else { return }
        let player = try AVAudioPlayer(contentsOf: url)
        player.volume = volume
        pause()
        guard player.play() else { throw FolioError.invalid("Could not play the voice preview.") }
        preview = player
        previewing = voice
        Task { [weak self, weak player] in
            while player?.isPlaying == true { try? await Task.sleep(for: .milliseconds(200)) }
            if self?.preview === player { self?.stopPreview() }
        }
    }

    func stopPreview() {
        preview?.stop()
        preview = nil
        previewing = nil
    }

    // macOS extrapolates elapsed time from the playback rate between changes.
    private func publish() {
        guard systemControls, let current else { return }
        if commands.isEmpty { registerCommands() }
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = [
            MPMediaItemPropertyTitle: current.episode.title,
            MPMediaItemPropertyArtist: current.episode.options?.cast ?? "Folio",
            MPMediaItemPropertyPlaybackDuration: current.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: current.player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? speed : 0
        ]
        center.playbackState = playing ? .playing : .paused
    }

    private func registerCommands() {
        let remote = MPRemoteCommandCenter.shared()
        remote.skipBackwardCommand.preferredIntervals = [15]
        remote.skipForwardCommand.preferredIntervals = [15]
        bind(remote.playCommand) { playback, track in playback.play(track) }
        bind(remote.pauseCommand) { playback, _ in playback.pause() }
        bind(remote.togglePlayPauseCommand) { playback, track in playback.toggle(track) }
        bind(remote.skipBackwardCommand) { playback, track in playback.seek(track, to: track.position - 15) }
        bind(remote.skipForwardCommand) { playback, track in playback.seek(track, to: track.position + 15) }
        let seek = remote.changePlaybackPositionCommand
        let token = seek.addTarget { @Sendable [weak self] event in
            guard let seconds = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in
                if let self, let track = self.current { self.seek(track, to: seconds) }
            }
            return .success
        }
        commands.append((seek, token))
    }

    private func bind(_ command: MPRemoteCommand, action: @escaping @MainActor (Playback, Track) -> Void) {
        let token = command.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in
                if let self, let track = self.current { action(self, track) }
            }
            return .success
        }
        commands.append((command, token))
    }
}
