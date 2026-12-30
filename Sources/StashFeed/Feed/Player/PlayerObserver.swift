import AVFoundation
import Combine

/// Watches one AVPlayer's buffering state, playback progress and failures, publishing them for
/// a SwiftUI view to bind to. Kept as its own object (rather than raw KVO in a View's @State) so
/// observer tokens have a stable owner independent of View re-renders.
@MainActor
final class PlayerObserver: ObservableObject {
    @Published var isBuffering = true
    @Published var progressFraction: Double = 0
    @Published var errorMessage: String?

    /// Called once, when the video has really played for 10 seconds.
    var onTenSecondsPlayed: (() -> Void)?
    private var totalWatchedSeconds: Double = 0
    var hasPlayedTenSeconds: Bool { totalWatchedSeconds >= 10 }

    /// Time really spent playing (pauses, buffering and seeks excluded) and last known position.
    private var watchedSeconds: Double = 0
    private var positionSeconds: Double = 0
    private var lastTick: Date?

    private weak var player: AVPlayer?
    private var timeControlObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeObserverToken: Any?

    func attach(to player: AVPlayer, knownDuration: Double? = nil) {
        detach()
        self.player = player
        errorMessage = nil
        totalWatchedSeconds = 0

        timeControlObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] observedPlayer, _ in
            Task { @MainActor in
                self?.isBuffering = observedPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate
            }
        }

        // Through the player: its item is loaded late on a slow connection, and replaced when Stash
        // has to convert the video.
        itemStatusObservation = player.observe(\.currentItem?.status, options: [.initial, .new]) { [weak self] observedPlayer, _ in
            Task { @MainActor in
                guard let item = observedPlayer.currentItem, item.status == .failed else {
                    self?.errorMessage = nil
                    return
                }
                self?.errorMessage = item.error?.localizedDescription ?? "Erreur de lecture inconnue"
            }
        }

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.trackWatchTime(at: time)
                guard let duration = knownDuration ?? self.player?.currentItem?.duration.seconds,
                      duration.isFinite, duration > 0 else { return }
                self.progressFraction = min(max(time.seconds / duration, 0), 1)
            }
        }
    }

    private func trackWatchTime(at time: CMTime) {
        guard player?.timeControlStatus == .playing else {
            lastTick = nil
            return
        }
        let now = Date()
        if let lastTick {
            // Ticks come every 0.25s while playing - the cap ignores any longer gap.
            let elapsed = min(now.timeIntervalSince(lastTick), 1)
            watchedSeconds += elapsed
            if totalWatchedSeconds < 10, totalWatchedSeconds + elapsed >= 10 { onTenSecondsPlayed?() }
            totalWatchedSeconds += elapsed
        }
        lastTick = now
        if time.seconds.isFinite { positionSeconds = time.seconds }
    }

    /// Returns what was watched since the last call and resets it, nil if nothing was. No position
    /// under 10 seconds played: a mere glance must not move the resume point.
    func takeActivity() -> (position: Double?, watched: Double)? {
        guard watchedSeconds > 0 else { return nil }
        defer {
            watchedSeconds = 0
            lastTick = nil
        }
        return (totalWatchedSeconds >= 10 ? positionSeconds : nil, watchedSeconds)
    }

    func detach() {
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
        }
        timeObserverToken = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        player = nil
    }

    deinit {
        timeControlObservation?.invalidate()
        itemStatusObservation?.invalidate()
    }
}
