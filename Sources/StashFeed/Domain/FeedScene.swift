import Foundation

/// UI/domain-level representation of a Stash scene shown in the vertical feed.
struct FeedScene: Identifiable, Equatable {
    let id: String
    let title: String
    let streamURL: URL
    /// True for the original file, false for a stream Stash converts on the fly.
    let isDirectStream: Bool
    /// HLS stream converted by Stash, for files AVPlayer can't play as they are.
    let fallbackURL: URL?
    let videoCodec: String?
    /// Size of the original file, as known to Stash.
    let fileWidth: Int
    let fileHeight: Int
    let bitRate: Int?
    let posterURL: URL?
    let spriteURL: URL?
    let spriteCuesURL: URL?
    let durationSeconds: Double?
    var resumeTimeSeconds: Double?
    /// True when the video is taller than wide -> fill the screen (crop). Unknown -> false (fit).
    let isPortrait: Bool
    var oCounter: Int
    var playCount: Int
    let performers: [LibraryOption]
    /// Tagged "VR" in Stash: a 180° video.
    let isVr: Bool
    /// Stash markers that put this scene on the "À revoir" list (normally none or one).
    var reviewMarkerIds: [String]

    /// Where to pick the video up again; nil when it was barely started or nearly finished.
    var resumePositionSeconds: Double? {
        guard let position = resumeTimeSeconds, let duration = durationSeconds,
              position >= 20, position < duration * 0.95 else { return nil }
        return position
    }
}

/// "m:ss", or "h:mm:ss" from one hour.
func timeLabel(seconds: Double) -> String {
    let total = Int(seconds.rounded())
    if total >= 3600 {
        return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
    }
    return String(format: "%d:%02d", total / 60, total % 60)
}
