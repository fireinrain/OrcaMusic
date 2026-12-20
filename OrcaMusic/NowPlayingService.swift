//
//  NowPlayingService.swift
//  OrcaMusic
//
//  Created by go love on 11/10/26.
//

import AppKit
import MediaPlayer

/// 系统媒体中心集成服务 (MPNowPlayingInfoCenter & MPRemoteCommandCenter)
@MainActor
final class NowPlayingService {
    static let shared = NowPlayingService()

    private var cachedArtwork: MPMediaItemArtwork?

    private init() {}

    func update(
        song: APISong?,
        duration: TimeInterval,
        currentTime: TimeInterval,
        isPlaying: Bool
    ) {
        guard let song else {
            cachedArtwork = nil
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.name,
            MPMediaItemPropertyArtist: song.displayArtist,
            MPMediaItemPropertyAlbumTitle: song.displayAlbum,
            MPMediaItemPropertyPlaybackDuration: duration > 0 ? duration : Double(song.durationMs) / 1000.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let cachedArtwork {
            info[MPMediaItemPropertyArtwork] = cachedArtwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func setArtwork(_ nsImage: NSImage) {
        let artwork = MPMediaItemArtwork(boundsSize: nsImage.size) { _ in nsImage }
        cachedArtwork = artwork
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyArtwork] = artwork
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clearArtwork() {
        cachedArtwork = nil
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info.removeValue(forKey: MPMediaItemPropertyArtwork)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func setupRemoteCommands(
        onPlay: @escaping @MainActor () -> Void,
        onPause: @escaping @MainActor () -> Void,
        onToggle: @escaping @MainActor () -> Void,
        onNext: @escaping @MainActor () -> Void,
        onPrevious: @escaping @MainActor () -> Void,
        onSeek: @escaping @MainActor (TimeInterval) -> Void
    ) {
        let center = MPRemoteCommandCenter.shared()
        let actions: [(MPRemoteCommand, @MainActor () -> Void)] = [
            (center.playCommand, onPlay),
            (center.pauseCommand, onPause),
            (center.togglePlayPauseCommand, onToggle),
            (center.nextTrackCommand, onNext),
            (center.previousTrackCommand, onPrevious)
        ]

        for (command, handler) in actions {
            command.removeTarget(nil)
            command.isEnabled = true
            command.addTarget { _ in
                Task { @MainActor in handler() }
                return .success
            }
        }

        center.changePlaybackPositionCommand.removeTarget(nil)
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in onSeek(posEvent.positionTime) }
            return .success
        }
    }
}
