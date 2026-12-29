import UIKit

/// The small images Stash generates along each scene, all in one picture, and when each one
/// starts. Mirrors SpriteSheet.kt.
struct SpriteSheet {
    private struct Cue {
        let startSeconds: Double
        let rect: CGRect
    }

    private let image: CGImage
    private let cues: [Cue]

    func image(at seconds: Double) -> UIImage? {
        guard let cue = cues.last(where: { $0.startSeconds <= seconds }) ?? cues.first else { return nil }
        return image.cropping(to: cue.rect).map { UIImage(cgImage: $0) }
    }

    /// Nil when Stash hasn't generated them for this scene.
    static func load(scene: FeedScene, urlSession: URLSession) async -> SpriteSheet? {
        guard let spriteURL = scene.spriteURL, let cuesURL = scene.spriteCuesURL,
              let cuesData = await fetch(cuesURL, urlSession),
              let imageData = await fetch(spriteURL, urlSession),
              let image = UIImage(data: imageData)?.cgImage else { return nil }
        let sheet = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let cues = parse(String(decoding: cuesData, as: UTF8.self), within: sheet)
        return cues.isEmpty ? nil : SpriteSheet(image: image, cues: cues)
    }

    private static func parse(_ vtt: String, within sheet: CGRect) -> [Cue] {
        let pattern = #"(?:(\d+):)?(\d{2}):(\d{2}\.\d{3}) -->[^\n]*\n[^\n]*#xywh=(\d+),(\d+),(\d+),(\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let text = vtt.replacingOccurrences(of: "\r", with: "")
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap { match in
            func number(_ group: Int) -> Double {
                let range = match.range(at: group)
                return range.location == NSNotFound ? 0 : Double(source.substring(with: range)) ?? 0
            }
            let rect = CGRect(x: number(4), y: number(5), width: number(6), height: number(7)).intersection(sheet)
            guard rect.width > 0, rect.height > 0 else { return nil }
            return Cue(startSeconds: number(1) * 3600 + number(2) * 60 + number(3), rect: rect)
        }
    }

    private static func fetch(_ url: URL, _ urlSession: URLSession) async -> Data? {
        guard let (data, response) = try? await urlSession.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
