import Foundation

/// Raw GraphQL documents sent to the Stash server - kept in sync with
/// GraphQLQueries.kt on the Android port.
enum GraphQLQueries {

    static let findScenesFeed = """
        query FindScenesFeed(
          $page: Int!
          $perPage: Int!
          $sort: String!
          $direction: SortDirectionEnum!
          $q: String
          $sceneFilter: SceneFilterType
        ) {
          findScenes(
            filter: { q: $q, page: $page, per_page: $perPage, sort: $sort, direction: $direction }
            scene_filter: $sceneFilter
          ) {
            count
            scenes {
              id
              title
              o_counter
              play_count
              resume_time
              tags {
                id
                name
              }
              performers {
                id
                name
              }
              scene_markers {
                id
                primary_tag {
                  name
                }
              }
              files {
                basename
                width
                height
                duration
                bit_rate
                video_codec
              }
              paths {
                screenshot
                stream
                sprite
                vtt
              }
              sceneStreams {
                url
                mime_type
                label
              }
            }
          }
        }
    """

    static let findTags = """
        query FindTagsForFilter($q: String!, $perPage: Int!) {
          findTags(filter: { q: $q, per_page: $perPage }) {
            tags {
              id
              name
            }
          }
        }
    """

    static let findPerformers = """
        query FindPerformersForFilter($q: String!, $perPage: Int!) {
          findPerformers(filter: { q: $q, per_page: $perPage }) {
            performers {
              id
              name
            }
          }
        }
    """

    static let findStudios = """
        query FindStudiosForFilter($q: String!, $perPage: Int!) {
          findStudios(filter: { q: $q, per_page: $perPage }) {
            studios {
              id
              name
            }
          }
        }
    """

    static let findTagByName = """
        query FindTagByName($name: String!) {
          findTags(tag_filter: { name: { value: $name, modifier: EQUALS } }) {
            tags {
              id
              name
            }
          }
        }
    """

    static let findMarkedScenes = """
        query FindMarkedScenes($tagId: ID!, $perPage: Int!) {
          findSceneMarkers(
            filter: { per_page: $perPage, sort: "created_at", direction: DESC }
            scene_marker_filter: { tags: { value: [$tagId], modifier: INCLUDES } }
          ) {
            scene_markers {
              scene {
                id
              }
            }
          }
        }
    """

    static let tagCreate = """
        mutation CreateTag($name: String!) {
          tagCreate(input: { name: $name }) {
            id
            name
          }
        }
    """

    static let sceneMarkerCreate = """
        mutation CreateMarker($title: String!, $seconds: Float!, $sceneId: ID!, $tagId: ID!) {
          sceneMarkerCreate(input: { title: $title, seconds: $seconds, scene_id: $sceneId, primary_tag_id: $tagId }) {
            id
          }
        }
    """

    static let sceneMarkerDestroy = """
        mutation DestroyMarker($id: ID!) {
          sceneMarkerDestroy(id: $id)
        }
    """

    static let sceneAddO = """
        mutation AddSceneO($id: ID!) {
          sceneAddO(id: $id) {
            count
          }
        }
    """

    static let sceneDeleteO = """
        mutation DeleteSceneO($id: ID!) {
          sceneDeleteO(id: $id) {
            count
          }
        }
    """

    static let sceneAddPlay = """
        mutation AddScenePlay($id: ID!) {
          sceneAddPlay(id: $id) {
            count
          }
        }
    """

    static let sceneSaveActivity = """
        mutation SaveSceneActivity($id: ID!, $resumeTime: Float, $playDuration: Float) {
          sceneSaveActivity(id: $id, resume_time: $resumeTime, playDuration: $playDuration)
        }
    """
}
