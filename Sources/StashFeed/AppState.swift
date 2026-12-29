import UIKit

/// App-wide state that must survive independently of which screen is showing: the settings
/// store, the PIN-lock flag, and the "jump back to the wall" reset signal. Mirrors the
/// ProcessLifecycleOwner-driven state kept in MainActivity.kt's StashFeedRoot.
@MainActor
final class AppState: ObservableObject {
    let settingsStore = ServerSettingsStore()

    @Published var isLocked = false
    @Published var resetSignal = 0

    /// Only lock/reset when there's actually a session to protect (not on the login screen).
    var hasActiveSession = false

    private var exitTask: Task<Void, Never>?
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    /// Called when the app enters the background: bumps the reset signal so the feed jumps back
    /// to the thumbnail wall and stops playback instead of resuming mid-video, and additionally
    /// locks the app immediately (not on return) if PIN lock is enabled, so nothing is ever
    /// visible for even a frame when the user comes back to it.
    func handleDidEnterBackground() {
        guard hasActiveSession else { return }
        resetSignal += 1
        if settingsStore.isPinLockEnabled {
            isLocked = true
        }
        exitShortly()
    }

    /// Closes the app a few seconds after it was left. iOS doesn't let an app send itself to the
    /// Home Screen as the Android version does with the power button; but once it is closed,
    /// unlocking the device shows the Home Screen rather than a code prompt. The delay leaves time
    /// for the watched time to reach Stash.
    private func exitShortly() {
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
        exitTask = Task {
            do {
                try await Task.sleep(nanoseconds: 3_000_000_000)
            } catch {
                return
            }
            exit(0)
        }
    }

    func handleWillEnterForeground() {
        exitTask?.cancel()
        exitTask = nil
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
