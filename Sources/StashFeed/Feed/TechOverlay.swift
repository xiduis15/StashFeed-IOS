import AVFoundation
import SwiftUI

/// "Stats for nerds": refreshed every second, never intercepts touches. Mirrors TechOverlay.kt.
struct TechOverlay: View {
    let scene: FeedScene
    let player: AVPlayer
    let pageIndex: Int
    let playerPool: FeedPlayerPool

    @State private var text = "…"

    var body: some View {
        Text(text)
            .font(.system(size: 10, design: .monospaced))
            .foregroundColor(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.6)))
            .task(id: scene.id) {
                while !Task.isCancelled {
                    text = describe()
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
    }

    private func describe() -> String {
        let item = player.currentItem
        let size = item?.presentationSize ?? .zero
        let isDirect = scene.isDirectStream && !playerPool.usesFallback(index: pageIndex)
        // Stash sends its pre-generated copy, when it has one, in place of the original file.
        // Long sides, as rotated files swap width and height.
        let isReducedCopy = isDirect && size.width > 0 &&
            max(size.width, size.height) < Double(max(scene.fileWidth, scene.fileHeight)) * 0.9

        let source: String
        if !isDirect {
            source = "convertie par Stash"
        } else if isReducedCopy {
            source = "copie réduite de Stash (original \(scene.fileWidth)×\(scene.fileHeight))"
        } else {
            source = "directe, sans conversion"
        }
        var lines = ["Source   \(source)"]

        let codec = isDirect && !isReducedCopy ? scene.videoCodec?.uppercased() : nil
        let resolution = size.width > 0 ? "\(Int(size.width))×\(Int(size.height))" : nil
        let rate = item?.tracks.map(\.currentVideoFrameRate).max().flatMap { $0 > 0 ? "\(Int($0.rounded())) i/s" : nil }
        lines.append("Vidéo    " + [codec, resolution, rate].compactMap { $0 }.joined(separator: " "))

        if isDirect, !isReducedCopy, let bitRate = scene.bitRate {
            lines.append("Fichier  \(decimal(Double(bitRate) / 1_000_000)) Mb/s")
        }
        // AVPlayer doesn't always keep this log for a plain file.
        if let events = item?.accessLog()?.events, let last = events.last {
            if last.observedBitrate > 0 {
                lines.append("Débit    \(decimal(last.observedBitrate / 1_000_000)) Mb/s")
            }
            let bytes = events.reduce(0.0) { $0 + Double(max($1.numberOfBytesTransferred, 0)) }
            if bytes > 0 { lines.append("Reçu     \(Int(bytes / 1_000_000)) Mo") }
            let dropped = events.reduce(0) { $0 + max($1.numberOfDroppedVideoFrames, 0) }
            lines.append("Perdues  \(dropped) images")
        }
        lines.append("Tampon   \(decimal(FeedPlayerPool.bufferedSeconds(of: player))) s")
        if playerPool.prioritizeCurrent {
            lines.append("Voisines " + (playerPool.neighboursOnHold ? "en attente" : "autorisées"))
        }
        return lines.joined(separator: "\n")
    }

    private func decimal(_ value: Double) -> String {
        String(format: "%.1f", locale: Locale(identifier: "fr_FR"), value)
    }
}
