import Foundation

/// Field names here must match stash/graphql/schema/schema.graphql and
/// stash/graphql/schema/types/scene.graphql exactly (same contract as the Android port).

struct GraphQLError: Decodable {
    let message: String
}

struct GraphQLResponse<T: Decodable>: Decodable {
    let data: T?
    let errors: [GraphQLError]?
}

struct FindScenesData: Decodable {
    let findScenes: FindScenesResultDTO
}

struct FindScenesResultDTO: Decodable {
    let count: Int
    let scenes: [SceneDTO]
}

struct SceneDTO: Decodable {
    let id: String
    let title: String?
    let o_counter: Int?
    let play_count: Int?
    let resume_time: Double?
    let tags: [TagDTO]
    let performers: [PerformerDTO]
    let scene_markers: [SceneMarkerDTO]
    let files: [VideoFileDTO]
    let paths: ScenePathsDTO?
    let sceneStreams: [SceneStreamDTO]
}

struct SceneMarkerDTO: Decodable {
    let id: String
    let primary_tag: MarkerTagDTO
}

struct MarkerTagDTO: Decodable {
    let name: String
}

struct VideoFileDTO: Decodable {
    let basename: String?
    let width: Int
    let height: Int
    let duration: Double
    let bit_rate: Int?
    let video_codec: String?
}

struct ScenePathsDTO: Decodable {
    let screenshot: String?
    let stream: String?
    let sprite: String?
    let vtt: String?
}

struct SceneStreamDTO: Decodable {
    let url: String
    let mime_type: String?
    let label: String?
}

struct HistoryMutationResultDTO: Decodable {
    let count: Int
}

struct SceneAddOData: Decodable {
    let sceneAddO: HistoryMutationResultDTO
}

struct SceneDeleteOData: Decodable {
    let sceneDeleteO: HistoryMutationResultDTO
}

struct SceneAddPlayData: Decodable {
    let sceneAddPlay: HistoryMutationResultDTO
}

struct SceneSaveActivityData: Decodable {
    let sceneSaveActivity: Bool
}

struct TagDTO: Decodable {
    let id: String
    let name: String
}

struct FindTagsResultDTO: Decodable {
    let tags: [TagDTO]
}

struct FindTagsData: Decodable {
    let findTags: FindTagsResultDTO
}

struct PerformerDTO: Decodable {
    let id: String
    let name: String
}

struct FindPerformersResultDTO: Decodable {
    let performers: [PerformerDTO]
}

struct FindPerformersData: Decodable {
    let findPerformers: FindPerformersResultDTO
}

struct StudioDTO: Decodable {
    let id: String
    let name: String
}

struct FindStudiosResultDTO: Decodable {
    let studios: [StudioDTO]
}

struct FindStudiosData: Decodable {
    let findStudios: FindStudiosResultDTO
}

struct IdDTO: Decodable {
    let id: String
}

struct MarkedSceneDTO: Decodable {
    let scene: IdDTO
}

struct FindSceneMarkersResultDTO: Decodable {
    let scene_markers: [MarkedSceneDTO]
}

struct FindMarkedScenesData: Decodable {
    let findSceneMarkers: FindSceneMarkersResultDTO
}

struct TagCreateData: Decodable {
    let tagCreate: IdDTO
}

struct SceneMarkerCreateData: Decodable {
    let sceneMarkerCreate: IdDTO
}

struct SceneMarkerDestroyData: Decodable {
    let sceneMarkerDestroy: Bool
}
