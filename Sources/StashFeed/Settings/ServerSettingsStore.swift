import Foundation

/// Stores the Stash server URL and the "random start" preference in UserDefaults (not
/// sensitive), and the API key + PIN lock state in the Keychain (sensitive: full read/write
/// access to the library, or bypasses the privacy lock). Mirrors ServerSettingsStore.kt.
@MainActor
final class ServerSettingsStore: ObservableObject {
    private let baseURLKey = "base_url"
    private let randomStartKey = "random_start_enabled"
    private let isMutedKey = "is_muted"
    private let discreetKey = "discreet_mode"
    private let autoAdvanceKey = "auto_advance"
    private let prioritizeCurrentKey = "prioritize_current"
    private let techOverlayKey = "tech_overlay"
    private let savedWallKey = "saved_wall"
    private let apiKeyKeychainKey = "api_key"
    private let pinHashKeychainKey = "pin_hash"
    private let pinEnabledKeychainKey = "pin_lock_enabled"

    private let defaults = UserDefaults.standard

    @Published var randomStartEnabled: Bool
    @Published var isMuted: Bool

    init() {
        randomStartEnabled = UserDefaults.standard.bool(forKey: "random_start_enabled")
        isMuted = UserDefaults.standard.bool(forKey: "is_muted")
    }

    func getCredentials() -> ServerCredentials? {
        guard let baseURL = defaults.string(forKey: baseURLKey),
              let apiKey = KeychainStore.get(forKey: apiKeyKeychainKey) else {
            return nil
        }
        return ServerCredentials(baseURL: baseURL, apiKey: apiKey)
    }

    func saveCredentials(baseURL: String, apiKey: String) {
        let normalized = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        defaults.set(normalized, forKey: baseURLKey)
        KeychainStore.set(apiKey, forKey: apiKeyKeychainKey)
    }

    /// PIN lock state deliberately survives `clear` (logout) - it's a device/app-level privacy
    /// preference, independent of which Stash server is currently logged in.
    func clear() {
        defaults.removeObject(forKey: baseURLKey)
        KeychainStore.remove(forKey: apiKeyKeychainKey)
    }

    func setRandomStartEnabled(_ enabled: Bool) {
        randomStartEnabled = enabled
        defaults.set(enabled, forKey: randomStartKey)
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        defaults.set(muted, forKey: isMutedKey)
    }

    /// Wall blurred, titles hidden, and no video can be started.
    var discreet: Bool {
        get { defaults.bool(forKey: discreetKey) }
        set { defaults.set(newValue, forKey: discreetKey) }
    }

    /// Go on to the next video at the end of one, instead of looping it.
    var autoAdvance: Bool {
        get { defaults.bool(forKey: autoAdvanceKey) }
        set { defaults.set(newValue, forKey: autoAdvanceKey) }
    }

    /// "Connexion lente": neighbouring videos wait until the current one is well ahead.
    var prioritizeCurrent: Bool {
        get { defaults.bool(forKey: prioritizeCurrentKey) }
        set { defaults.set(newValue, forKey: prioritizeCurrentKey) }
    }

    var techOverlay: Bool {
        get { defaults.bool(forKey: techOverlayKey) }
        set { defaults.set(newValue, forKey: techOverlayKey) }
    }

    /// Filters and sort of the wall; the defaults if nothing (or nothing readable) was saved.
    var savedWall: SavedWall {
        get {
            defaults.data(forKey: savedWallKey)
                .flatMap { try? JSONDecoder().decode(SavedWall.self, from: $0) } ?? SavedWall()
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: savedWallKey) }
    }

    var isPinLockEnabled: Bool {
        KeychainStore.getBool(forKey: pinEnabledKeychainKey)
    }

    var pinHash: String? {
        KeychainStore.get(forKey: pinHashKeychainKey)
    }

    func setPin(hash: String) {
        KeychainStore.set(hash, forKey: pinHashKeychainKey)
        KeychainStore.setBool(true, forKey: pinEnabledKeychainKey)
    }

    func disablePinLock() {
        KeychainStore.remove(forKey: pinHashKeychainKey)
        KeychainStore.setBool(false, forKey: pinEnabledKeychainKey)
    }
}
