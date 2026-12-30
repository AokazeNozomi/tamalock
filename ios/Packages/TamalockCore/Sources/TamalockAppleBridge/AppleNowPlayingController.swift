#if os(iOS)
import AVFoundation
import UIKit
#elseif os(macOS)
import AppKit
#endif
import Foundation
import MediaPlayer

/// Unified `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` controller shared
/// between the iOS and macOS Runner bridges.
public final class AppleNowPlayingController: @unchecked Sendable {
    private let lock = NSLock()
    private var remoteCommandsConfigured = false
    private var commandHandler: ((String, Double?) -> Void)?

    public init(onCommand: ((String, Double?) -> Void)? = nil) {
        self.commandHandler = onCommand
    }

    public func setCommandHandler(_ handler: ((String, Double?) -> Void)?) {
        lock.lock()
        commandHandler = handler
        lock.unlock()
    }

    private func emit(_ command: String, positionSeconds: Double? = nil) {
        lock.lock()
        let handler = commandHandler
        lock.unlock()
        handler?(command, positionSeconds)
    }

    private func ensureRemoteCommands() {
        lock.lock()
        let alreadyConfigured = remoteCommandsConfigured
        if !alreadyConfigured {
            remoteCommandsConfigured = true
        }
        lock.unlock()

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        #endif

        guard !alreadyConfigured else { return }

        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            self?.emit("play")
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            self?.emit("pause")
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.emit("toggle")
            return .success
        }
        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            self?.emit("skipBackward")
            return .success
        }
        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.addTarget { [weak self] _ in
            self?.emit("skipForward")
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.emit("next")
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.emit("previous")
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self?.emit("seek", positionSeconds: posEvent.positionTime)
            return .success
        }
    }

    public func update(
        title: String,
        artist: String?,
        durationSeconds: Double,
        positionSeconds: Double,
        isPlaying: Bool,
        playbackRate: Double,
        artworkBytes: Data?
    ) {
        ensureRemoteCommands()
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? "Tamalock Audio" : title,
            MPMediaItemPropertyPlaybackDuration: durationSeconds,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: positionSeconds,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : 0.0,
        ]
        if let artist, !artist.isEmpty {
            info[MPMediaItemPropertyArtist] = artist
        }
        if let artworkBytes, !artworkBytes.isEmpty {
            #if os(iOS)
            if let img = UIImage(data: artworkBytes) {
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            }
            #elseif os(macOS)
            if let img = NSImage(data: artworkBytes) {
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            }
            #endif
        }
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        #if os(macOS)
        center.playbackState = isPlaying ? .playing : .paused
        #endif
    }

    public func clear() {
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #elseif os(macOS)
        center.playbackState = .stopped
        #endif
    }
}
