import Foundation

/// A tag, performer or studio picked from Stash's library.
struct LibraryOption: Identifiable, Equatable, Codable {
    let id: String
    let name: String
}

enum DurationRange: String, Codable, CaseIterable, Hashable {
    case short
    case medium
    case long

    var label: String {
        switch self {
        case .short: return "Moins de 10 min"
        case .medium: return "10 à 30 min"
        case .long: return "Plus de 30 min"
        }
    }

    /// Stash's IntCriterionInput for the `duration` field.
    var criterion: [String: Any] {
        switch self {
        case .short: return ["value": 600, "modifier": "LESS_THAN"]
        case .medium: return ["value": 600, "value2": 1800, "modifier": "BETWEEN"]
        case .long: return ["value": 1800, "modifier": "GREATER_THAN"]
        }
    }
}

/// Content filter applied to the video wall - all set fields are combined with AND by
/// Stash's `SceneFilterType` (see FeedRepository.loadPage), several tags included.
struct SceneFeedFilter: Equatable, Codable {
    var titleQuery: String = ""
    var tags: [LibraryOption] = []
    var performer: LibraryOption?
    var studio: LibraryOption?
    var duration: DurationRange?
    var toReviewOnly = false
    var unwatchedOnly = false
    var favoritesOnly = false
    var withoutVr = false

    /// The same text search with every other filter removed.
    var onlyTitle: SceneFeedFilter { SceneFeedFilter(titleQuery: titleQuery) }
}

/// What the wall goes back to when the app is opened again.
struct SavedWall: Codable {
    var filter = SceneFeedFilter()
    var sort: SceneSortOption = .random
}
