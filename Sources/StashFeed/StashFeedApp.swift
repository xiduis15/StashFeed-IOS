import AVFoundation
import SwiftUI

@main
struct StashFeedApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var appState = AppState()
    @State private var privacyCover = PrivacyCover()

    init() {
        // Default category (.soloAmbient) respects the physical silent switch, which is wrong
        // for a video app - .playback matches TikTok/Instagram/YouTube and plays regardless of
        // the switch's position, same as the in-app mute toggle already controls independently.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                    privacyCover.show()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    privacyCover.hide()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                    appState.handleWillEnterForeground()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .background {
                        appState.handleDidEnterBackground()
                    }
                }
        }
    }
}
