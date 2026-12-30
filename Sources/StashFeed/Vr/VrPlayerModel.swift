import AVFoundation

/// Plays a VR scene: the light version when away from home, the original otherwise, the next one if
/// the device can't decode it. Mirrors VrScenePlayer.kt.
@MainActor
final class VrPlayerModel: ObservableObject {
    @Published private(set) var current: VrStream?
    @Published private(set) var videoOutput: AVPlayerItemVideoOutput?
    @Published private(set) var isPaused = false
    @Published private(set) var errorText: String?
    /// "Originale" is really the small copy Stash made of it.
    @Published private var isReduced = false
    @Published private var unplayable: [VrStream] = []

    let player = AVPlayer()

    private let scene: FeedScene
    private var streams: [VrStream] = []
    private var chosenByUser = false
    /// Where to jump once the video is ready.
    private var startSeconds: Double?
    private var statusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var isClosed = false

    init(scene: FeedScene, isMuted: Bool) {
        self.scene = scene
        player.isMuted = isMuted
        player.actionAtItemEnd = .none
    }

    /// Name of the version being played; nil when there is no other to switch to.
    var versionLabel: String? {
        guard let current, alternative != nil else { return nil }
        return current.kind == .original && isReduced ? "Réduite" : current.kind.label
    }

    private var alternative: VrStream? {
        current.flatMap { streams.alternative(to: $0, unplayable: unplayable) }
    }

    /// Where the video is, or is about to jump to.
    var positionSeconds: Double {
        if let startSeconds { return startSeconds }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    func start(lightURL: URL?, isAway: Bool, at seconds: Double) {
        guard !isClosed, current == nil else { return }
        streams = VrStream.ordered(
            light: lightURL.map { VrStream(url: $0, kind: .light) },
            original: VrStream(url: scene.streamURL, kind: scene.isDirectStream ? .original : .converted),
            converted: scene.isDirectStream ? scene.fallbackURL.map { VrStream(url: $0, kind: .converted) } : nil,
            isAway: isAway
        )
        if let first = streams.first { load(first, at: seconds) }
    }

    func switchVersion() {
        guard let alternative else { return }
        chosenByUser = true
        load(alternative, at: positionSeconds)
    }

    func togglePause() {
        isPaused.toggle()
        if isPaused { player.pause() } else { player.play() }
    }

    func seek(to seconds: Double) {
        if startSeconds != nil {
            startSeconds = seconds
        } else {
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        }
    }

    func close() {
        isClosed = true
        player.pause()
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        videoOutput = nil
        player.replaceCurrentItem(with: nil)
    }

    private func load(_ stream: VrStream, at seconds: Double) {
        let item = AVPlayerItem(url: stream.url)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        item.add(output)
        startSeconds = seconds
        errorText = nil
        current = stream
        videoOutput = output

        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                self.statusChanged(of: item, stream: stream)
            }
        }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.player.seek(to: .zero)
                if !self.isPaused { self.player.play() }
            }
        }
        player.replaceCurrentItem(with: item)
        if !isPaused { player.play() }
    }

    private func statusChanged(of item: AVPlayerItem, stream: VrStream) {
        switch item.status {
        case .readyToPlay:
            if let start = startSeconds {
                startSeconds = nil
                if start > 0 { player.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }
            }
            if stream.kind != .converted { checkVideo(of: item, stream: stream) }
        case .failed:
            // Another version wouldn't do better when Stash is unreachable.
            if (item.error as NSError?)?.domain == NSURLErrorDomain {
                errorText = item.error?.localizedDescription ?? "Stash ne répond pas"
            } else {
                playNext(after: stream, error: item.error)
            }
        default:
            break
        }
    }

    private func checkVideo(of item: AVPlayerItem, stream: VrStream) {
        Task { [weak self] in
            guard let track = try? await item.asset.loadTracks(withMediaType: .video).first,
                  let (size, isDecodable) = try? await track.load(.naturalSize, .isDecodable),
                  let self, self.player.currentItem === item else { return }
            // AVPlayer reports no error for these: it plays the sound over a black picture.
            guard isDecodable else {
                self.playNext(after: stream, error: nil)
                return
            }
            guard stream.kind == .original else { return }
            self.isReduced = VrStream.isReducedCopy(
                videoWidth: abs(size.width),
                videoHeight: abs(size.height),
                fileWidth: self.scene.fileWidth,
                fileHeight: self.scene.fileHeight
            )
            // The light version is sharper than Stash's reduced copy.
            if self.isReduced, !self.chosenByUser,
               let light = self.streams.first(where: { $0.kind == .light && !self.unplayable.contains($0) }) {
                self.load(light, at: self.positionSeconds)
            }
        }
    }

    private func playNext(after stream: VrStream, error: Error?) {
        unplayable.append(stream)
        if let next = streams.first(where: { !unplayable.contains($0) }) {
            load(next, at: positionSeconds)
        } else {
            errorText = error?.localizedDescription ?? "Cet appareil ne sait pas lire cette vidéo"
        }
    }
}
