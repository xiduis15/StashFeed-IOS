import Foundation

/// Mirrors FeedViewModel.kt: owns the scenes list, pagination (incl. the active filter/sort),
/// the player pool, and every like/view-count action (with optimistic UI + rollback on failure
/// where it matters).
@MainActor
final class FeedViewModel: ObservableObject {
    @Published private(set) var scenes: [FeedScene] = []
    @Published private(set) var isLoadingMore = false
    /// The server has no more scenes for this filter - with an empty list, "no results".
    @Published private(set) var endReached = false
    @Published var errorMessage: String?
    @Published var randomStartEnabled: Bool
    @Published var isMuted: Bool
    @Published private(set) var discreet: Bool
    @Published private(set) var autoAdvance: Bool
    @Published private(set) var prioritizeCurrent: Bool
    @Published private(set) var techOverlay: Bool
    @Published private(set) var filter: SceneFeedFilter
    @Published private(set) var sortOption: SceneSortOption

    let playerPool: FeedPlayerPool

    private let session: StashSession
    private let settingsStore: ServerSettingsStore
    private var nextPage = 1
    /// Bumped on every restart so a page still in flight for the previous filter is dropped.
    private var loadGeneration = 0
    private var reviewChanges = Set<String>()

    init(session: StashSession, settingsStore: ServerSettingsStore) {
        self.session = session
        self.settingsStore = settingsStore
        self.playerPool = FeedPlayerPool(urlSession: session.urlSession)
        self.randomStartEnabled = settingsStore.randomStartEnabled
        self.playerPool.randomStartEnabled = settingsStore.randomStartEnabled
        self.isMuted = settingsStore.isMuted
        self.playerPool.isMuted = settingsStore.isMuted
        self.discreet = settingsStore.discreet
        self.autoAdvance = settingsStore.autoAdvance
        self.playerPool.autoAdvance = settingsStore.autoAdvance
        self.prioritizeCurrent = settingsStore.prioritizeCurrent
        self.playerPool.prioritizeCurrent = settingsStore.prioritizeCurrent
        self.techOverlay = settingsStore.techOverlay
        let saved = settingsStore.savedWall
        self.filter = saved.filter
        self.sortOption = saved.sort
        loadNextPage()
    }

    func toggleRandomStart() {
        let newValue = !randomStartEnabled
        randomStartEnabled = newValue
        playerPool.randomStartEnabled = newValue
        settingsStore.setRandomStartEnabled(newValue)
    }

    func toggleMute() {
        let newValue = !isMuted
        isMuted = newValue
        playerPool.isMuted = newValue
        settingsStore.setMuted(newValue)
    }

    func toggleDiscreet() {
        discreet.toggle()
        settingsStore.discreet = discreet
    }

    func toggleAutoAdvance() {
        autoAdvance.toggle()
        playerPool.autoAdvance = autoAdvance
        settingsStore.autoAdvance = autoAdvance
    }

    func togglePrioritizeCurrent() {
        prioritizeCurrent.toggle()
        playerPool.prioritizeCurrent = prioritizeCurrent
        settingsStore.prioritizeCurrent = prioritizeCurrent
    }

    func toggleTechOverlay() {
        techOverlay.toggle()
        settingsStore.techOverlay = techOverlay
    }

    /// `remember` is false for a passing visit (a performer's scenes) that keeps the saved filters.
    func updateFilter(_ newFilter: SceneFeedFilter, remember: Bool = true) {
        guard newFilter != filter else { return }
        filter = newFilter
        if remember { saveWall() }
        restartFeed()
    }

    func updateTitleQuery(_ query: String) {
        var updated = filter
        updated.titleQuery = query
        updateFilter(updated)
    }

    private func saveWall() {
        // The text search isn't kept: it would be a surprise the next day.
        var saved = filter
        saved.titleQuery = ""
        settingsStore.savedWall = SavedWall(filter: saved, sort: sortOption)
    }

    func updateSort(_ newSort: SceneSortOption) {
        // `.random` is special-cased: re-picking it while it's already the active sort is how
        // the user asks for a fresh shuffle (the seed otherwise stays fixed for the whole
        // session - see FeedRepository.resetSeed, only called from restartFeed below). Every
        // other sort is deterministic, so re-picking an unchanged one would be a no-op reload.
        guard newSort != sortOption || newSort == .random else { return }
        sortOption = newSort
        saveWall()
        restartFeed()
    }

    func searchTags(query: String) async -> [LibraryOption] {
        (try? await session.feedRepository.searchTags(query: query)) ?? []
    }

    func searchPerformers(query: String) async -> [LibraryOption] {
        (try? await session.feedRepository.searchPerformers(query: query)) ?? []
    }

    func searchStudios(query: String) async -> [LibraryOption] {
        (try? await session.feedRepository.searchStudios(query: query)) ?? []
    }

    /// Clears the current page/scene list and starts loading fresh - used whenever the filter
    /// or sort changes, so the wall doesn't show a mix of scenes matching two different
    /// filters/sorts.
    private func restartFeed() {
        loadGeneration += 1
        isLoadingMore = false
        scenes = []
        nextPage = 1
        endReached = false
        session.feedRepository.resetSeed()
        loadNextPage()
    }

    func loadNextPage() {
        guard !endReached, !isLoadingMore else { return }
        isLoadingMore = true
        errorMessage = nil
        let generation = loadGeneration
        Task {
            do {
                let newScenes = try await session.feedRepository.loadPage(
                    page: nextPage,
                    sort: sortOption,
                    filter: filter
                )
                guard generation == loadGeneration else { return }
                if newScenes.isEmpty {
                    endReached = true
                } else {
                    nextPage += 1
                    // Views and O counts change the order while scrolling: the same scene can come
                    // back on a later page, and the wall needs unique ids.
                    var known = Set(scenes.map(\.id))
                    scenes.append(contentsOf: newScenes.filter { known.insert($0.id).inserted })
                }
            } catch {
                guard generation == loadGeneration else { return }
                errorMessage = error.localizedDescription
            }
            isLoadingMore = false
        }
    }

    func onApproachingEnd(index: Int) {
        if index >= scenes.count - 3 {
            loadNextPage()
        }
    }

    /// Double-tap "like" -> increments Stash's O-counter for the scene.
    func toggleLike(sceneId: String) {
        updateScene(sceneId) { $0.oCounter += 1 }
        Task {
            _ = try? await session.actionsRepository.addO(sceneId: sceneId)
        }
    }

    /// Undo/error tap on the drop icon -> decrements the O-counter (never below 0).
    func decrementLike(sceneId: String) {
        guard let scene = scenes.first(where: { $0.id == sceneId }), scene.oCounter > 0 else { return }
        updateScene(sceneId) { $0.oCounter -= 1 }
        Task {
            do {
                _ = try await session.actionsRepository.deleteO(sceneId: sceneId)
            } catch {
                updateScene(sceneId) { $0.oCounter += 1 }
            }
        }
    }

    /// Adds the scene to the "À revoir" list at this position, or takes it off.
    func toggleReview(sceneId: String, positionSeconds: Double) {
        guard let markers = scenes.first(where: { $0.id == sceneId })?.reviewMarkerIds,
              reviewChanges.insert(sceneId).inserted else { return }
        Task {
            defer { reviewChanges.remove(sceneId) }
            do {
                var remaining: [String] = []
                if markers.isEmpty {
                    remaining = [try await session.feedRepository.addToReview(sceneId: sceneId, positionSeconds: positionSeconds)]
                } else {
                    for marker in markers { try await session.feedRepository.removeMarker(id: marker) }
                }
                updateScene(sceneId) { $0.reviewMarkerIds = remaining }
            } catch {
                // The icon only changes once Stash has confirmed.
            }
        }
    }

    /// Called once a scene has really played for 10 seconds -> counts as a view.
    func countPlay(sceneId: String) {
        updateScene(sceneId) { $0.playCount += 1 }
        Task {
            _ = try? await session.actionsRepository.addPlay(sceneId: sceneId)
        }
    }

    func findLightVr(sceneId: String) async -> URL? {
        await session.findLightVr(sceneId: sceneId)
    }

    func isAwayFromHome() async -> Bool {
        await session.isAwayFromHome()
    }

    func saveActivity(sceneId: String, resumeTimeSeconds: Double?, playDurationSeconds: Double) {
        if let resumeTimeSeconds { updateScene(sceneId) { $0.resumeTimeSeconds = resumeTimeSeconds } }
        Task {
            try? await session.actionsRepository.saveActivity(
                sceneId: sceneId,
                resumeTimeSeconds: resumeTimeSeconds,
                playDurationSeconds: playDurationSeconds
            )
        }
    }

    private func updateScene(_ sceneId: String, _ mutate: (inout FeedScene) -> Void) {
        guard let index = scenes.firstIndex(where: { $0.id == sceneId }) else { return }
        mutate(&scenes[index])
    }
}
