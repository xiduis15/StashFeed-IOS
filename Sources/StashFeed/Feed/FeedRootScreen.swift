import SwiftUI

private enum SettingsFlow: Identifiable {
    case settingUpPin
    case confirmingDisablePin

    var id: Int {
        switch self {
        case .settingUpPin: return 0
        case .confirmingDisablePin: return 1
        }
    }
}

/// Mirrors FeedScreen.kt: grid <-> pager navigation, plus a persistent "..." menu (réglages de
/// lecture, PIN, déconnexion) drawn as an overlay so it stays visible
/// on both the wall and the full-screen player.
struct FeedRootScreen: View {
    @ObservedObject var viewModel: FeedViewModel
    let settingsStore: ServerSettingsStore
    let isLocked: Bool
    let resetSignal: Int
    let onLogout: () -> Void
    let onLockNow: () -> Void

    @State private var path = NavigationPath()
    @State private var settingsFlow: SettingsFlow?
    @State private var pinLockEnabled: Bool
    /// The video the wall goes back to when the full-screen feed closes.
    @State private var lastPlayedIndex: Int?
    @State private var vrRequest: VrRequest?
    /// Counted as a view in the VR player: its page in the feed must not count it again.
    @State private var countedInVr: String?

    init(
        viewModel: FeedViewModel,
        settingsStore: ServerSettingsStore,
        isLocked: Bool,
        resetSignal: Int,
        onLogout: @escaping () -> Void,
        onLockNow: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.settingsStore = settingsStore
        self.isLocked = isLocked
        self.resetSignal = resetSignal
        self.onLogout = onLogout
        self.onLockNow = onLockNow
        _pinLockEnabled = State(initialValue: settingsStore.isPinLockEnabled)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            NavigationStack(path: $path) {
                VStack(spacing: 0) {
                    FeedFilterBar(
                        filter: viewModel.filter,
                        sortOption: viewModel.sortOption,
                        onFilterChange: { viewModel.updateFilter($0) },
                        onTitleChange: { viewModel.updateTitleQuery($0) },
                        onSortChange: { viewModel.updateSort($0) },
                        searchTags: { await viewModel.searchTags(query: $0) },
                        searchPerformers: { await viewModel.searchPerformers(query: $0) },
                        searchStudios: { await viewModel.searchStudios(query: $0) }
                    )
                    Group {
                        if viewModel.scenes.isEmpty {
                            loadingOrError
                        } else {
                            VideoGridScreen(
                                scenes: viewModel.scenes,
                                isLoadingMore: viewModel.isLoadingMore,
                                urlSession: viewModel.playerPool.urlSession,
                                discreet: viewModel.discreet,
                                returnTo: lastPlayedIndex,
                                onSceneTap: { index in
                                    guard !viewModel.discreet else { return }
                                    lastPlayedIndex = index
                                    path.append(index)
                                },
                                onApproachingEnd: { index in viewModel.onApproachingEnd(index: index) }
                            )
                        }
                    }
                }
                .navigationDestination(for: Int.self) { startIndex in
                    FeedPagerScreen(
                        scenes: viewModel.scenes,
                        startIndex: startIndex,
                        playerPool: viewModel.playerPool,
                        urlSession: viewModel.playerPool.urlSession,
                        isMuted: viewModel.isMuted,
                        showTechOverlay: viewModel.techOverlay,
                        onLike: { viewModel.toggleLike(sceneId: $0) },
                        onDecrementLike: { viewModel.decrementLike(sceneId: $0) },
                        onToggleMute: { viewModel.toggleMute() },
                        onSaveActivity: { id, resume, duration in
                            viewModel.saveActivity(sceneId: id, resumeTimeSeconds: resume, playDurationSeconds: duration)
                        },
                        onPlayCounted: { id in
                            guard id != countedInVr else { return }
                            viewModel.countPlay(sceneId: id)
                        },
                        onToggleReview: { id, position in
                            viewModel.toggleReview(sceneId: id, positionSeconds: position)
                        },
                        onPerformerTap: { performer in
                            path = NavigationPath()
                            viewModel.updateFilter(SceneFeedFilter(performer: performer), remember: false)
                        },
                        onOpenVr: { vrRequest = $0 },
                        onClosed: { index in
                            lastPlayedIndex = index
                            countedInVr = nil
                        },
                        onApproachingEnd: { index in viewModel.onApproachingEnd(index: index) }
                    )
                }
            }
            .tint(.white)

            settingsMenu
                .padding(.top, 8)
                .padding(.trailing, 8)

            // Not a full screen cover: that would sit above the PIN screen.
            if let vrRequest {
                VrPlayerScreen(
                    request: vrRequest,
                    isMuted: viewModel.isMuted,
                    findLight: { await viewModel.findLightVr(sceneId: vrRequest.scene.id) },
                    isAway: { await viewModel.isAwayFromHome() },
                    onPlayCounted: {
                        countedInVr = vrRequest.scene.id
                        viewModel.countPlay(sceneId: vrRequest.scene.id)
                    },
                    onSaveActivity: { resume, watched in
                        viewModel.saveActivity(
                            sceneId: vrRequest.scene.id,
                            resumeTimeSeconds: resume,
                            playDurationSeconds: watched
                        )
                    },
                    onClose: { position in
                        self.vrRequest = nil
                        viewModel.playerPool.resumeActive(at: position)
                    }
                )
            }
        }
        .fullScreenCover(item: $settingsFlow) { flow in
            switch flow {
            case .settingUpPin:
                PinSetupScreen(
                    onPinConfirmed: { hash in
                        settingsStore.setPin(hash: hash)
                        pinLockEnabled = true
                        settingsFlow = nil
                    },
                    onCancel: { settingsFlow = nil }
                )
            case .confirmingDisablePin:
                AppLockScreen(
                    expectedHash: settingsStore.pinHash ?? "",
                    onUnlocked: {
                        settingsStore.disablePinLock()
                        pinLockEnabled = false
                        settingsFlow = nil
                    },
                    onCancel: { settingsFlow = nil }
                )
            }
        }
        .onChange(of: resetSignal) { _, _ in
            vrRequest = nil
            path = NavigationPath()
            viewModel.playerPool.releaseAll()
        }
        .onChange(of: isLocked) { _, locked in
            if locked {
                settingsFlow = nil
            }
        }
    }

    private var loadingOrError: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .foregroundColor(.white)
                    .padding(24)
            } else if viewModel.endReached {
                Text("Aucun résultat")
                    .foregroundColor(.white)
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
    }

    private var appVersionText: String {
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "Version \(shortVersion) (\(buildNumber)) · \(BuildInfo.gitCommitHash)"
    }

    private var settingsMenu: some View {
        Menu {
            Text(appVersionText)

            Divider()

            Button {
                if !viewModel.discreet { path = NavigationPath() }
                viewModel.toggleDiscreet()
            } label: {
                Label(
                    viewModel.discreet ? "Mode discret : activé" : "Mode discret : désactivé",
                    systemImage: "eye.slash"
                )
            }

            Button {
                viewModel.toggleRandomStart()
            } label: {
                Label(
                    viewModel.randomStartEnabled ? "Démarrage aléatoire : activé" : "Démarrage aléatoire : désactivé",
                    systemImage: "shuffle"
                )
            }
            Button {
                viewModel.toggleAutoAdvance()
            } label: {
                Label(
                    viewModel.autoAdvance ? "Enchaînement automatique : activé" : "Enchaînement automatique : désactivé",
                    systemImage: "forward.end"
                )
            }
            Button {
                viewModel.togglePrioritizeCurrent()
            } label: {
                Label(
                    viewModel.prioritizeCurrent ? "Connexion lente : activé" : "Connexion lente : désactivé",
                    systemImage: "tortoise"
                )
            }
            Button {
                viewModel.toggleTechOverlay()
            } label: {
                Label(
                    viewModel.techOverlay ? "Infos techniques : activées" : "Infos techniques : désactivées",
                    systemImage: "info.circle"
                )
            }
            Button {
                settingsFlow = pinLockEnabled ? .confirmingDisablePin : .settingUpPin
            } label: {
                Label(
                    pinLockEnabled ? "Désactiver le code PIN" : "Activer le code PIN",
                    systemImage: pinLockEnabled ? "lock.open" : "lock"
                )
            }
            if pinLockEnabled {
                Button {
                    onLockNow()
                } label: {
                    Label("Verrouiller maintenant", systemImage: "lock")
                }
            }
            Button(role: .destructive) {
                onLogout()
            } label: {
                Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
            }
        } label: {
            Image(systemName: "ellipsis.circle.fill")
                .font(.title2)
                .foregroundColor(.white)
        }
    }
}
