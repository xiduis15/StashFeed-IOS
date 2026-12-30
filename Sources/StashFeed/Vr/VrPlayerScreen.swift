import SwiftUI

/// What the feed hands over when "VR 180°" is tapped.
struct VrRequest: Identifiable {
    let scene: FeedScene
    let positionSeconds: Double
    /// This visit already counts as a view.
    let viewCounted: Bool

    var id: String { scene.id }
}

/// 180° player: the finger looks around, pinching zooms, a tap shows the controls. Mirrors
/// VrPlayerScreen.kt.
struct VrPlayerScreen: View {
    let request: VrRequest
    let findLight: () async -> URL?
    let isAway: () async -> Bool
    let onPlayCounted: () -> Void
    let onSaveActivity: (Double?, Double) -> Void
    /// Closing, with the position reached.
    let onClose: (Double) -> Void

    @StateObject private var model: VrPlayerModel
    @StateObject private var observer = PlayerObserver()
    @State private var controlsVisible = true
    @State private var lastTouch = 0
    @State private var recenterCount = 0
    @State private var seekFraction: Double?

    init(
        request: VrRequest,
        isMuted: Bool,
        findLight: @escaping () async -> URL?,
        isAway: @escaping () async -> Bool,
        onPlayCounted: @escaping () -> Void,
        onSaveActivity: @escaping (Double?, Double) -> Void,
        onClose: @escaping (Double) -> Void
    ) {
        self.request = request
        self.findLight = findLight
        self.isAway = isAway
        self.onPlayCounted = onPlayCounted
        self.onSaveActivity = onSaveActivity
        self.onClose = onClose
        _model = StateObject(wrappedValue: VrPlayerModel(scene: request.scene, isMuted: isMuted))
    }

    private var duration: Double { request.scene.durationSeconds ?? 0 }
    private var shownFraction: Double { seekFraction ?? observer.progressFraction }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VrVideoRepresentable(
                videoOutput: model.videoOutput,
                source: model.current?.kind.source ?? .mono180,
                recenterCount: recenterCount,
                onTap: {
                    controlsVisible.toggle()
                    lastTouch += 1
                }
            )
            .ignoresSafeArea()

            if let errorText = model.errorText {
                Text(errorText)
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .allowsHitTesting(false)
            } else if model.current == nil || (observer.isBuffering && !model.isPaused) {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.4)
                    .allowsHitTesting(false)
            }

            if controlsVisible {
                VStack(spacing: 0) {
                    topBar
                    Spacer()
                    bottomBar
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .task {
            async let light = findLight()
            async let away = isAway()
            let (lightURL, isAway) = await (light, away)
            model.start(lightURL: lightURL, isAway: isAway, at: request.positionSeconds)
        }
        .task(id: hideKey) {
            guard controlsVisible, !model.isPaused, seekFraction == nil else { return }
            do {
                try await Task.sleep(nanoseconds: 4_000_000_000)
            } catch {
                return
            }
            controlsVisible = false
        }
        .onAppear {
            observer.attach(to: model.player, knownDuration: request.scene.durationSeconds)
            if !request.viewCounted { observer.onTenSecondsPlayed = onPlayCounted }
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            saveActivity()
            observer.detach()
            model.close()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    /// Any change starts the 4 seconds again.
    private var hideKey: String {
        "\(controlsVisible) \(model.isPaused) \(seekFraction != nil) \(lastTouch)"
    }

    private func saveActivity() {
        guard let activity = observer.takeActivity() else { return }
        onSaveActivity(activity.position, activity.watched)
    }

    private var topBar: some View {
        HStack {
            Button {
                onClose(model.positionSeconds)
            } label: {
                Image(systemName: "xmark")
                    .font(.title3)
                    .frame(width: 48, height: 48)
            }
            .accessibilityLabel("Fermer")
            Spacer()
            if let label = model.versionLabel {
                Button {
                    lastTouch += 1
                    model.switchVersion()
                } label: {
                    Text(label)
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                }
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 4)
        .background(Color.black.opacity(0.45).ignoresSafeArea(edges: [.top, .horizontal]))
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Slider(
                value: Binding(get: { shownFraction }, set: { seekFraction = $0 }),
                in: 0...1,
                onEditingChanged: { editing in
                    guard !editing, let fraction = seekFraction else { return }
                    if duration > 0 {
                        observer.progressFraction = fraction
                        model.seek(to: fraction * duration)
                    }
                    seekFraction = nil
                }
            )
            .tint(.white)
            HStack {
                Button {
                    lastTouch += 1
                    model.togglePause()
                } label: {
                    Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                        .font(.title3)
                        .frame(width: 48, height: 48)
                }
                .accessibilityLabel(model.isPaused ? "Lire" : "Pause")
                Spacer()
                Text("\(timeLabel(seconds: shownFraction * duration)) / \(timeLabel(seconds: duration))")
                    .monospacedDigit()
                Spacer()
                Button {
                    lastTouch += 1
                    recenterCount += 1
                } label: {
                    Label("Recentrer", systemImage: "scope")
                        .frame(height: 48)
                }
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 16)
        .background(Color.black.opacity(0.45).ignoresSafeArea(edges: [.bottom, .horizontal]))
    }
}
