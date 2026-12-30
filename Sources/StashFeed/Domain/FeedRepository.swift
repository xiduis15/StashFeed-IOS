import Foundation

/// Loads the infinite video feed from Stash using a stable random order: the same
/// "random_<seed>" sort value is reused across pages so scrolling never repeats or skips a
/// scene (see stash/pkg/sqlite/sql.go randomSeedPrefix). Mirrors FeedRepository.kt.
@MainActor
final class FeedRepository {
    private static let reviewChunk = 15
    private static let vrTag = "VR"
    private static let reviewTag = "À revoir"

    private let client: GraphQLClient
    private var seed: Int
    private var tagIds: [String: String] = [:]

    init(client: GraphQLClient) {
        self.client = client
        self.seed = Int.random(in: 0...99_999_999)
    }

    /// Regenerates the random-sort seed. Called whenever the filter or sort option changes so
    /// a new filtered set (or a switch back to `.random`) starts on a fresh stable order,
    /// rather than reusing whatever order the previous filter happened to settle on.
    func resetSeed() {
        seed = Int.random(in: 0...99_999_999)
    }

    func loadPage(
        page: Int,
        perPage: Int = 24,
        sort: SceneSortOption,
        filter: SceneFeedFilter
    ) async throws -> [FeedScene] {
        let vrTagId = filter.withoutVr ? try await findTagId(name: Self.vrTag) : nil
        guard filter.toReviewOnly else {
            return try await findScenes(page: page, perPage: perPage, sort: sort, filter: filter, vrTagId: vrTagId)
        }

        // The whole list comes as page 1, in chunks: Stash's database rejects a filter naming more
        // than 28 scenes. Each chunk is only sorted within itself, so sort again here.
        guard page == 1 else { return [] }
        let ids = try await reviewSceneIds()
        var scenes: [FeedScene] = []
        for start in stride(from: 0, to: ids.count, by: Self.reviewChunk) {
            let chunk = Array(ids[start..<min(start + Self.reviewChunk, ids.count)])
            scenes += try await findScenes(
                page: 1, perPage: Self.reviewChunk, sort: sort, filter: filter, vrTagId: vrTagId, onlyIds: chunk
            )
        }
        return Self.sorted(scenes, by: sort)
    }

    private static func sorted(_ scenes: [FeedScene], by sort: SceneSortOption) -> [FeedScene] {
        // Ids grow with the date added.
        func number(_ scene: FeedScene) -> Int { Int(scene.id) ?? 0 }
        switch sort {
        case .random: return scenes.shuffled()
        case .dateAddedDesc: return scenes.sorted { number($0) > number($1) }
        case .dateAddedAsc: return scenes.sorted { number($0) < number($1) }
        case .titleAsc: return scenes.sorted { $0.title.lowercased() < $1.title.lowercased() }
        case .titleDesc: return scenes.sorted { $0.title.lowercased() > $1.title.lowercased() }
        case .oCounterDesc: return scenes.sorted { $0.oCounter > $1.oCounter }
        case .oCounterAsc: return scenes.sorted { $0.oCounter < $1.oCounter }
        case .playCountDesc: return scenes.sorted { $0.playCount > $1.playCount }
        case .playCountAsc: return scenes.sorted { $0.playCount < $1.playCount }
        }
    }

    private func findScenes(
        page: Int,
        perPage: Int,
        sort: SceneSortOption,
        filter: SceneFeedFilter,
        vrTagId: String?,
        onlyIds: [String] = []
    ) async throws -> [FeedScene] {
        var variables: [String: Any] = [
            "page": page,
            "perPage": perPage,
            "sort": sort.field ?? "random_\(seed)",
            "direction": sort.direction,
        ]
        // Stash's own search (title, file path, details...) needs every word to match. The
        // "title INCLUDES" filter would return scenes matching any single word.
        let search = filter.titleQuery.trimmingCharacters(in: .whitespaces)
        if !search.isEmpty {
            variables["q"] = search
        }
        let sceneFilter = Self.sceneFilterDict(filter, vrTagId: vrTagId, onlyIds: onlyIds)
        if !sceneFilter.isEmpty {
            variables["sceneFilter"] = sceneFilter
        }

        let data = try await client.execute(
            query: GraphQLQueries.findScenesFeed,
            variables: variables,
            as: FindScenesData.self
        )

        return data.findScenes.scenes.compactMap(Self.toFeedScene)
    }

    func searchTags(query: String, perPage: Int = 20) async throws -> [LibraryOption] {
        let data = try await client.execute(
            query: GraphQLQueries.findTags,
            variables: ["q": query, "perPage": perPage],
            as: FindTagsData.self
        )
        return data.findTags.tags.map { LibraryOption(id: $0.id, name: $0.name) }
    }

    func searchPerformers(query: String, perPage: Int = 20) async throws -> [LibraryOption] {
        let data = try await client.execute(
            query: GraphQLQueries.findPerformers,
            variables: ["q": query, "perPage": perPage],
            as: FindPerformersData.self
        )
        return data.findPerformers.performers.map { LibraryOption(id: $0.id, name: $0.name) }
    }

    func searchStudios(query: String, perPage: Int = 20) async throws -> [LibraryOption] {
        let data = try await client.execute(
            query: GraphQLQueries.findStudios,
            variables: ["q": query, "perPage": perPage],
            as: FindStudiosData.self
        )
        return data.findStudios.studios.map { LibraryOption(id: $0.id, name: $0.name) }
    }

    private func findTagId(name: String) async throws -> String? {
        if let known = tagIds[name] { return known }
        let data = try await client.execute(
            query: GraphQLQueries.findTagByName,
            variables: ["name": name],
            as: FindTagsData.self
        )
        let id = data.findTags.tags.first?.id
        tagIds[name] = id
        return id
    }

    /// Puts a scene on the "À revoir" list and returns the marker's id. A marker rather than a tag
    /// on the scene: updating a scene triggers the server's renamer, which may move its file.
    func addToReview(sceneId: String, positionSeconds: Double) async throws -> String {
        let tagId: String
        if let existing = try await findTagId(name: Self.reviewTag) {
            tagId = existing
        } else {
            tagId = try await client.execute(
                query: GraphQLQueries.tagCreate,
                variables: ["name": Self.reviewTag],
                as: TagCreateData.self
            ).tagCreate.id
            tagIds[Self.reviewTag] = tagId
        }
        return try await client.execute(
            query: GraphQLQueries.sceneMarkerCreate,
            variables: [
                "title": Self.reviewTag,
                "seconds": positionSeconds,
                "sceneId": sceneId,
                "tagId": tagId,
            ],
            as: SceneMarkerCreateData.self
        ).sceneMarkerCreate.id
    }

    func removeMarker(id: String) async throws {
        _ = try await client.execute(
            query: GraphQLQueries.sceneMarkerDestroy,
            variables: ["id": id],
            as: SceneMarkerDestroyData.self
        )
    }

    /// Newest first. Stash 0.32 silently ignores markers_filter on scenes, hence the detour.
    private func reviewSceneIds() async throws -> [String] {
        guard let tagId = try await findTagId(name: Self.reviewTag) else { return [] }
        let data = try await client.execute(
            query: GraphQLQueries.findMarkedScenes,
            variables: ["tagId": tagId, "perPage": 500],
            as: FindMarkedScenesData.self
        )
        var seen = Set<String>()
        return data.findSceneMarkers.scene_markers.map(\.scene.id).filter { seen.insert($0).inserted }
    }

    /// Builds Stash's `SceneFilterType` dict, only including the fields actually set.
    private static func sceneFilterDict(_ filter: SceneFeedFilter, vrTagId: String?, onlyIds: [String]) -> [String: Any] {
        var dict: [String: Any] = [:]
        if !filter.tags.isEmpty || vrTagId != nil {
            var tags: [String: Any] = ["value": filter.tags.map(\.id), "modifier": "INCLUDES_ALL"]
            if let vrTagId { tags["excludes"] = [vrTagId] }
            dict["tags"] = tags
        }
        if let performer = filter.performer {
            dict["performers"] = ["value": [performer.id], "modifier": "INCLUDES"]
        }
        if let studio = filter.studio {
            // -1: sub-studios included, at any depth.
            dict["studios"] = ["value": [studio.id], "modifier": "INCLUDES", "depth": -1] as [String: Any]
        }
        if let duration = filter.duration {
            dict["duration"] = duration.criterion
        }
        if filter.unwatchedOnly {
            dict["play_count"] = ["value": 0, "modifier": "EQUALS"] as [String: Any]
        }
        if filter.favoritesOnly {
            dict["performer_favorite"] = true
        }
        // Stash has no "one of these ids" filter that combines with the others: chain them with OR.
        var chain: [String: Any]?
        for id in onlyIds.reversed() {
            var link: [String: Any] = ["id": ["value": Int(id) ?? 0, "modifier": "EQUALS"] as [String: Any]]
            if let chain { link["OR"] = chain }
            chain = link
        }
        if let chain { dict["AND"] = chain }
        return dict
    }

    private static func toFeedScene(_ dto: SceneDTO) -> FeedScene? {
        guard let stream = bestStream(dto) else { return nil }
        let primaryFile = dto.files.first
        let isPortrait = primaryFile.map { $0.height > $0.width } ?? false

        let candidates = [dto.title, primaryFile?.basename.map { ($0 as NSString).deletingPathExtension }]
        let title = candidates.compactMap { $0 }
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "Scène #\(dto.id)"

        return FeedScene(
            id: dto.id,
            title: title,
            streamURL: stream.url,
            isDirectStream: stream.isDirect,
            fallbackURL: fallbackStream(dto, file: primaryFile),
            videoCodec: primaryFile?.video_codec,
            fileWidth: primaryFile?.width ?? 0,
            fileHeight: primaryFile?.height ?? 0,
            bitRate: primaryFile?.bit_rate,
            posterURL: dto.paths?.screenshot.flatMap(URL.init(string:)),
            spriteURL: dto.paths?.sprite.flatMap(URL.init(string:)),
            spriteCuesURL: dto.paths?.vtt.flatMap(URL.init(string:)),
            durationSeconds: primaryFile?.duration,
            resumeTimeSeconds: dto.resume_time,
            isPortrait: isPortrait,
            oCounter: dto.o_counter ?? 0,
            playCount: dto.play_count ?? 0,
            performers: dto.performers.map { LibraryOption(id: $0.id, name: $0.name) },
            isVr: dto.tags.contains { $0.name == "VR" },
            reviewMarkerIds: dto.scene_markers.filter { $0.primary_tag.name == reviewTag }.map(\.id)
        )
    }

    /// Full HD at most: beyond that the network wouldn't follow.
    private static func fallbackStream(_ dto: SceneDTO, file: VideoFileDTO?) -> URL? {
        let hls = dto.sceneStreams.filter { $0.mime_type?.localizedCaseInsensitiveContains("mpegurl") == true }
        let isLarge = file.map { max($0.width, $0.height) > 1920 } ?? false
        let fullHd = hls.first { $0.label?.contains("1080p") == true }
        return ((isLarge ? fullHd : nil) ?? hls.first).flatMap { URL(string: $0.url) }
    }

    private struct PickedStream {
        let url: URL
        let isDirect: Bool
    }

    /// Prefers the original file: every HLS/DASH stream is transcoded on the fly by Stash, which
    /// makes each start and seek slow. Same choice as FeedRepository.kt.
    private static func bestStream(_ dto: SceneDTO) -> PickedStream? {
        if let streamPath = dto.paths?.stream, let url = URL(string: streamPath) {
            return PickedStream(url: url, isDirect: true)
        }
        let hls = dto.sceneStreams.first {
            $0.mime_type?.localizedCaseInsensitiveContains("mpegurl") == true
        }
        let dash = dto.sceneStreams.first {
            $0.mime_type?.localizedCaseInsensitiveContains("dash+xml") == true
        }
        if let adaptive = hls ?? dash, let url = URL(string: adaptive.url) {
            return PickedStream(url: url, isDirect: false)
        }
        if let first = dto.sceneStreams.first, let url = URL(string: first.url) {
            return PickedStream(url: url, isDirect: false)
        }
        return nil
    }
}
