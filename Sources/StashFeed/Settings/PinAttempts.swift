import Foundation

/// Makes guessing the PIN slow: after 5 wrong codes in a row, each new one costs a longer wait.
/// Kept in the Keychain so that closing the app doesn't reset it, and measured with the uptime
/// clock so that changing the date doesn't shorten it. Mirrors PinAttempts.kt.
enum PinAttempts {
    private struct State: Codable {
        var failures = 0
        var sinceUptime: Double = 0
    }

    private static let key = "pin_attempts"
    private static let freeAttempts = 5

    static func remainingSeconds() -> Int {
        var state = load()
        let wait = delay(for: state.failures)
        guard wait > 0 else { return 0 }
        // The uptime clock restarts with the phone: start the wait over.
        if uptime() < state.sinceUptime {
            state.sinceUptime = uptime()
            save(state)
        }
        return Int(max(0, state.sinceUptime + wait - uptime()).rounded(.up))
    }

    static func onFailure() {
        save(State(failures: load().failures + 1, sinceUptime: uptime()))
    }

    static func onSuccess() {
        KeychainStore.remove(forKey: key)
    }

    /// Seconds since boot, time asleep included.
    private static func uptime() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
    }

    private static func delay(for failures: Int) -> Double {
        switch failures {
        case ..<freeAttempts: return 0
        case freeAttempts: return 30
        case freeAttempts + 1: return 60
        case freeAttempts + 2: return 5 * 60
        default: return 15 * 60
        }
    }

    private static func load() -> State {
        guard let json = KeychainStore.get(forKey: key) else { return State() }
        return (try? JSONDecoder().decode(State.self, from: Data(json.utf8))) ?? State()
    }

    private static func save(_ state: State) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        KeychainStore.set(String(decoding: data, as: UTF8.self), forKey: key)
    }
}
