import AVFoundation

/// Keeps a handful of AVPlayer instances alive at once (current feed position plus its
/// neighbours) so the next/previous video is already buffering by the time the user swipes,
/// instead of starting cold on every page change. Mirrors FeedPlayerPool.kt.
@MainActor
final class FeedPlayerPool {
    private final class Entry {
        let scene: FeedScene
        let player = AVPlayer()
        var isLoaded = false
        var usesFallback = false
        /// Where to jump once the video is ready: resume point, or random start.
        var startSeconds: Double?
        var endObserver: NSObjectProtocol?
        var statusObservation: NSKeyValueObservation?

        init(scene: FeedScene) {
            self.scene = scene
        }
    }

    let urlSession: URLSession
    var randomStartEnabled = false
    /// When true a video's end calls `onEnded` instead of looping.
    var autoAdvance = false
    /// "Connexion lente": neighbours are only loaded once the current video is well ahead.
    var prioritizeCurrent = false
    /// Moves on to the page after this one; returns false when it is the last.
    var onEnded: ((Int) -> Bool)?
    var isMuted = false {
        didSet { entries.values.forEach { $0.player.isMuted = isMuted } }
    }

    private(set) var neighboursOnHold = false
    private var entries: [Int: Entry] = [:]
    private var activeIndex: Int?
    private var holdTask: Task<Void, Never>?

    private static let enoughAdvanceSeconds: Double = 15
    /// How far a neighbour loads before it is watched.
    private static let neighbourBufferSeconds: Double = 5

    init(urlSession: URLSession) {
        self.urlSession = urlSession
    }

    func player(for index: Int, scene: FeedScene) -> AVPlayer {
        entry(for: index, scene: scene).player
    }

    func usesFallback(index: Int) -> Bool {
        entries[index]?.usesFallback ?? false
    }

    /// Plays this page's video, loading it first if it was held back.
    func play(index: Int, scene: FeedScene) {
        let entry = entry(for: index, scene: scene)
        activeIndex = index
        if !entry.isLoaded { load(entry, index: index, url: scene.streamURL) }
        entry.player.currentItem?.preferredForwardBufferDuration = 0
        // Coming back to a video that had played to its end.
        if let duration = scene.durationSeconds, entry.player.currentTime().seconds >= duration - 0.5 {
            entry.player.seek(to: .zero)
        }
        entry.player.play()
    }

    /// While the VR player is open: this page's video stops playing, and loading much.
    func suspendActive() {
        guard let activeIndex, let entry = entries[activeIndex] else { return }
        entry.player.pause()
        entry.player.currentItem?.preferredForwardBufferDuration = Self.neighbourBufferSeconds
    }

    func resumeActive(at seconds: Double) {
        guard let activeIndex, let entry = entries[activeIndex] else { return }
        entry.player.currentItem?.preferredForwardBufferDuration = 0
        entry.player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        entry.player.play()
    }

    /// Frees the players far from `index` and gets its neighbours ready, right away or - on a slow
    /// connection - once the current video has enough in advance.
    func prepareNeighbours(of index: Int, scenes: [FeedScene]) {
        for far in entries.keys.filter({ abs($0 - index) > 1 }) { release(index: far) }
        holdTask?.cancel()
        let neighbours = [index + 1, index - 1].filter(scenes.indices.contains)
        neighboursOnHold = prioritizeCurrent
        holdTask = Task { [weak self] in
            while let self, self.neighboursOnHold {
                if self.hasEnoughAdvance(index) {
                    self.neighboursOnHold = false
                } else {
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                }
            }
            guard let self, !Task.isCancelled else { return }
            for neighbour in neighbours {
                let entry = self.entry(for: neighbour, scene: scenes[neighbour])
                if !entry.isLoaded { self.load(entry, index: neighbour, url: entry.scene.streamURL) }
            }
        }
    }

    func releaseAll() {
        holdTask?.cancel()
        holdTask = nil
        activeIndex = nil
        for index in Array(entries.keys) { release(index: index) }
    }

    /// Seconds already loaded after the current position.
    static func bufferedSeconds(of player: AVPlayer) -> Double {
        guard let item = player.currentItem else { return 0 }
        let position = player.currentTime().seconds
        let range = item.loadedTimeRanges.map(\.timeRangeValue)
            .first { $0.start.seconds <= position + 0.5 && $0.end.seconds >= position }
        return range.map { $0.end.seconds - position } ?? 0
    }

    private func hasEnoughAdvance(_ index: Int) -> Bool {
        guard let entry = entries[index] else { return false }
        let buffered = Self.bufferedSeconds(of: entry.player)
        if buffered >= Self.enoughAdvanceSeconds { return true }
        guard let duration = entry.scene.durationSeconds, buffered > 0 else { return false }
        return entry.player.currentTime().seconds + buffered >= duration - 1
    }

    private func entry(for index: Int, scene: FeedScene) -> Entry {
        if let existing = entries[index], existing.scene.id == scene.id { return existing }
        release(index: index)
        let entry = Entry(scene: scene)
        entry.player.actionAtItemEnd = .none
        entry.player.isMuted = isMuted
        // Uses Stash's own known file duration rather than AVPlayerItem.duration, which isn't
        // always populated by the time the item becomes ready.
        if let resume = scene.resumePositionSeconds {
            entry.startSeconds = resume
        } else if randomStartEnabled, let duration = scene.durationSeconds, duration > 0 {
            entry.startSeconds = duration * Double.random(in: 0.15...0.60)
        }
        entries[index] = entry
        return entry
    }

    // No custom "ApiKey" header here: Stash's stream URLs are self-authenticating (either a
    // "?apikey=" query param, or a signed URL with its own cid/expires/sig params).
    private func load(_ entry: Entry, index: Int, url: URL) {
        let item = AVPlayerItem(url: url)
        entry.isLoaded = true
        if index != activeIndex { item.preferredForwardBufferDuration = Self.neighbourBufferSeconds }

        entry.statusObservation = item.observe(\.status, options: [.new]) { [weak self, weak entry] item, _ in
            Task { @MainActor in
                guard let self, let entry, entry.player.currentItem === item else { return }
                self.statusChanged(of: item, entry: entry, index: index)
            }
        }
        if let previous = entry.endObserver { NotificationCenter.default.removeObserver(previous) }
        entry.endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self, weak entry] _ in
            MainActor.assumeIsolated {
                guard let self, let entry else { return }
                if self.autoAdvance, index == self.activeIndex, self.onEnded?(index) == true { return }
                entry.player.seek(to: .zero)
                if index == self.activeIndex { entry.player.play() }
            }
        }
        entry.player.replaceCurrentItem(with: item)
        if index == activeIndex { entry.player.play() }
    }

    private func statusChanged(of item: AVPlayerItem, entry: Entry, index: Int) {
        switch item.status {
        case .readyToPlay:
            if let start = entry.startSeconds {
                entry.startSeconds = nil
                entry.player.seek(to: CMTime(seconds: start, preferredTimescale: 600))
            }
            if entry.scene.isDirectStream, !entry.usesFallback {
                // Unsupported video (AV1 on most devices...): AVPlayer reports no error, it just
                // plays the sound over a black picture.
                Task { [weak self, weak entry] in
                    guard let track = try? await item.asset.loadTracks(withMediaType: .video).first,
                          let isDecodable = try? await track.load(.isDecodable), !isDecodable,
                          let self, let entry, entry.player.currentItem === item else { return }
                    self.switchToFallback(entry, index: index)
                }
            }
        case .failed:
            // Stash being unreachable is no reason to ask it for a conversion.
            if (item.error as NSError?)?.domain != NSURLErrorDomain { switchToFallback(entry, index: index) }
        default:
            break
        }
    }

    private func switchToFallback(_ entry: Entry, index: Int) {
        guard entry.scene.isDirectStream, !entry.usesFallback, let url = entry.scene.fallbackURL else { return }
        entry.usesFallback = true
        let position = entry.player.currentTime().seconds
        if entry.startSeconds == nil, position.isFinite, position > 1 { entry.startSeconds = position }
        load(entry, index: index, url: url)
    }

    private func release(index: Int) {
        guard let entry = entries.removeValue(forKey: index) else { return }
        entry.player.pause()
        entry.statusObservation?.invalidate()
        if let observer = entry.endObserver { NotificationCenter.default.removeObserver(observer) }
        entry.player.replaceCurrentItem(with: nil)
    }
}
