// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Foundation
import MediaPlayer

public typealias RewaveRemoteCallback = @convention(c) (Int32, Double) -> Void

private enum RemoteAction: Int32 {
    case play = 1
    case pause = 2
    case toggle = 3
    case next = 4
    case previous = 5
    case seek = 6
}

private final class NowPlayingBridge: @unchecked Sendable {
    static let shared = NowPlayingBridge()

    private let lock = NSLock()
    private var callback: RewaveRemoteCallback?
    private var targets: [(MPRemoteCommand, Any)] = []
    private var cachedArtworkPath: String = ""
    private var cachedArtwork: MPMediaItemArtwork?

    private init() {}

    private func dispatch(_ action: RemoteAction, value: Double = 0.0) -> MPRemoteCommandHandlerStatus {
        lock.lock()
        let cb = callback
        lock.unlock()
        guard let cb else {
            return .commandFailed
        }
        cb(action.rawValue, value)
        return .success
    }

    private func removeRegisteredTargets() {
        lock.lock()
        let existing = targets
        targets.removeAll()
        lock.unlock()

        for (command, token) in existing {
            command.removeTarget(token)
            command.isEnabled = false
        }
    }

    private func normalizePath(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        if raw.hasPrefix("file://") {
            return URL(string: raw)?.path ?? ""
        }
        if raw.contains("://") {
            return ""
        }
        return raw
    }

    private func artwork(for rawPath: String) -> MPMediaItemArtwork? {
        let path = normalizePath(rawPath)
        if path.isEmpty {
            lock.lock()
            cachedArtworkPath = ""
            cachedArtwork = nil
            lock.unlock()
            return nil
        }

        lock.lock()
        if path == cachedArtworkPath {
            let cached = cachedArtwork
            lock.unlock()
            return cached
        }
        lock.unlock()

        var loaded: MPMediaItemArtwork? = nil
        if let image = NSImage(contentsOfFile: path),
           image.size.width > 0,
           image.size.height > 0
        {
            let size = image.size
            loaded = MPMediaItemArtwork(boundsSize: size) { _ in image }
        }

        lock.lock()
        cachedArtworkPath = path
        cachedArtwork = loaded
        lock.unlock()
        return loaded
    }

    func initialize(callback cb: RewaveRemoteCallback?) -> Int32 {
        removeRegisteredTargets()

        guard let cb else {
            lock.lock()
            callback = nil
            lock.unlock()
            return 0
        }

        lock.lock()
        callback = cb
        lock.unlock()

        let center = MPRemoteCommandCenter.shared()
        var registered: [(MPRemoteCommand, Any)] = []

        center.playCommand.isEnabled = true
        let playToken = center.playCommand.addTarget { [weak self] _ in
            self?.dispatch(.play) ?? .commandFailed
        }
        registered.append((center.playCommand, playToken))

        center.pauseCommand.isEnabled = true
        let pauseToken = center.pauseCommand.addTarget { [weak self] _ in
            self?.dispatch(.pause) ?? .commandFailed
        }
        registered.append((center.pauseCommand, pauseToken))

        center.togglePlayPauseCommand.isEnabled = true
        let toggleToken = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.dispatch(.toggle) ?? .commandFailed
        }
        registered.append((center.togglePlayPauseCommand, toggleToken))

        center.nextTrackCommand.isEnabled = false
        let nextToken = center.nextTrackCommand.addTarget { [weak self] _ in
            self?.dispatch(.next) ?? .commandFailed
        }
        registered.append((center.nextTrackCommand, nextToken))

        center.previousTrackCommand.isEnabled = false
        let prevToken = center.previousTrackCommand.addTarget { [weak self] _ in
            self?.dispatch(.previous) ?? .commandFailed
        }
        registered.append((center.previousTrackCommand, prevToken))

        center.changePlaybackPositionCommand.isEnabled = true
        let seekToken = center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let posMs = max(0.0, posEvent.positionTime * 1000.0)
            return self?.dispatch(.seek, value: posMs) ?? .commandFailed
        }
        registered.append((center.changePlaybackPositionCommand, seekToken))

        lock.lock()
        targets = registered
        lock.unlock()

        return 1
    }

    func update(
        title: String,
        artist: String,
        album: String,
        artworkPath: String,
        durationSec: Double,
        elapsedSec: Double,
        rate: Double,
        playing: Bool,
        canNext: Bool,
        canPrev: Bool
    ) {
        var info: [String: Any] = [:]

        if !title.isEmpty {
            info[MPMediaItemPropertyTitle] = title
        }
        if !artist.isEmpty {
            info[MPMediaItemPropertyArtist] = artist
        }
        if !album.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if durationSec.isFinite && durationSec > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = NSNumber(value: durationSec)
        }
        if elapsedSec.isFinite && elapsedSec >= 0 {
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = NSNumber(value: elapsedSec)
        }

        let defaultRate = (rate.isFinite && rate > 0) ? rate : 1.0
        let activeRate = playing ? defaultRate : 0.0
        info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = NSNumber(value: defaultRate)
        info[MPNowPlayingInfoPropertyPlaybackRate] = NSNumber(value: activeRate)

        if let art = artwork(for: artworkPath) {
            info[MPMediaItemPropertyArtwork] = art
        }

        let npCenter = MPNowPlayingInfoCenter.default()
        npCenter.nowPlayingInfo = info
        npCenter.playbackState = playing ? .playing : .paused

        let cmdCenter = MPRemoteCommandCenter.shared()
        cmdCenter.nextTrackCommand.isEnabled = canNext
        cmdCenter.previousTrackCommand.isEnabled = canPrev
        cmdCenter.changePlaybackPositionCommand.isEnabled = (durationSec.isFinite && durationSec > 0)
    }

    func clear() {
        lock.lock()
        cachedArtworkPath = ""
        cachedArtwork = nil
        lock.unlock()

        let npCenter = MPNowPlayingInfoCenter.default()
        npCenter.nowPlayingInfo = nil
        npCenter.playbackState = .stopped

        let cmdCenter = MPRemoteCommandCenter.shared()
        cmdCenter.nextTrackCommand.isEnabled = false
        cmdCenter.previousTrackCommand.isEnabled = false
        cmdCenter.changePlaybackPositionCommand.isEnabled = false
    }

    func shutdown() {
        lock.lock()
        callback = nil
        cachedArtworkPath = ""
        cachedArtwork = nil
        lock.unlock()

        removeRegisteredTargets()

        let npCenter = MPNowPlayingInfoCenter.default()
        npCenter.nowPlayingInfo = nil
        npCenter.playbackState = .stopped
    }
}

private func cStringOrEmpty(_ ptr: UnsafePointer<CChar>?) -> String {
    guard let ptr else { return "" }
    return String(cString: ptr)
}

@_cdecl("rewave_np_init")
public func rewave_np_init(_ cb: RewaveRemoteCallback?) -> Int32 {
    return NowPlayingBridge.shared.initialize(callback: cb)
}

@_cdecl("rewave_np_update")
public func rewave_np_update(
    _ title: UnsafePointer<CChar>?,
    _ artist: UnsafePointer<CChar>?,
    _ album: UnsafePointer<CChar>?,
    _ artworkPath: UnsafePointer<CChar>?,
    _ durationSec: Double,
    _ elapsedSec: Double,
    _ rate: Double,
    _ playing: Int32,
    _ canNext: Int32,
    _ canPrev: Int32
) {
    NowPlayingBridge.shared.update(
        title: cStringOrEmpty(title),
        artist: cStringOrEmpty(artist),
        album: cStringOrEmpty(album),
        artworkPath: cStringOrEmpty(artworkPath),
        durationSec: durationSec,
        elapsedSec: elapsedSec,
        rate: rate,
        playing: playing != 0,
        canNext: canNext != 0,
        canPrev: canPrev != 0
    )
}

@_cdecl("rewave_np_clear")
public func rewave_np_clear() {
    NowPlayingBridge.shared.clear()
}

@_cdecl("rewave_np_shutdown")
public func rewave_np_shutdown() {
    NowPlayingBridge.shared.shutdown()
}
