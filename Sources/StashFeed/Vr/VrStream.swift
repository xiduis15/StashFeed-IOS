import Foundation

/// One way of playing a VR scene. Mirrors VrStream.kt.
struct VrStream: Equatable {
    enum Kind {
        /// One eye, made for slow connections.
        case light
        case original
        /// Converted by Stash on the fly: slow, only when this device can't decode the original.
        case converted

        var source: VrSource { self == .light ? .mono180 : .sideBySide180 }

        var label: String {
            switch self {
            case .light: return "Légère"
            case .original: return "Originale"
            case .converted: return "Convertie"
            }
        }
    }

    let url: URL
    let kind: Kind

    /// What to play, best first: the next one is for when the device can't play the previous one.
    static func ordered(light: VrStream?, original: VrStream, converted: VrStream?, isAway: Bool) -> [VrStream] {
        (isAway ? [light, original, converted] : [original, light, converted]).compactMap { $0 }
    }

    /// Stash sends its pre-generated copy (720p at most), when it has one, in place of the original.
    /// Long sides, as rotated files swap width and height.
    static func isReducedCopy(videoWidth: Double, videoHeight: Double, fileWidth: Int, fileHeight: Int) -> Bool {
        videoWidth > 0 && max(videoWidth, videoHeight) < Double(max(fileWidth, fileHeight)) * 0.9
    }
}

extension Array where Element == VrStream {
    /// The version the button switches to; nil when there is only one worth offering.
    func alternative(to current: VrStream, unplayable: [VrStream]) -> VrStream? {
        let others = filter { $0 != current && !unplayable.contains($0) }
        return current.kind == .light ? others.first : others.first { $0.kind == .light }
    }
}
