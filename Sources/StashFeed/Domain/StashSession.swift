import Foundation

/// Bundles every client built from the authenticated URLSession (GraphQL, repositories). Built
/// once after the user has entered valid server credentials. Mirrors StashSession.kt.
@MainActor
final class StashSession {
    let urlSession: URLSession
    let feedRepository: FeedRepository
    let actionsRepository: SceneActionsRepository
    private let credentials: ServerCredentials
    private let baseURL: URL

    private init(credentials: ServerCredentials, baseURL: URL, urlSession: URLSession, feedRepository: FeedRepository, actionsRepository: SceneActionsRepository) {
        self.credentials = credentials
        self.baseURL = baseURL
        self.urlSession = urlSession
        self.feedRepository = feedRepository
        self.actionsRepository = actionsRepository
    }

    static func create(credentials: ServerCredentials) -> StashSession? {
        guard let baseURL = URL(string: credentials.baseURL) else { return nil }
        let urlSession = StashURLSessionFactory.make(apiKey: credentials.apiKey)
        let client = GraphQLClient(baseURL: baseURL, urlSession: urlSession)
        return StashSession(
            credentials: credentials,
            baseURL: baseURL,
            urlSession: urlSession,
            feedRepository: FeedRepository(client: client),
            actionsRepository: SceneActionsRepository(client: client)
        )
    }

    /// The light VR version of a scene, served by Stash from a folder outside its library; nil when
    /// there is none. AVPlayer can't send the "ApiKey" header, so the key goes into the address, as
    /// Stash does for its own streams.
    func findLightVr(sceneId: String) async -> URL? {
        let url = baseURL.appendingPathComponent("custom/vr-legere/\(sceneId).mp4")
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await urlSession.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              // Without that folder, Stash answers any unknown address with its web page.
              http.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("video/") == true
        else { return nil }
        return url.appending(queryItems: [URLQueryItem(name: "apikey", value: credentials.apiKey)])
    }

    func isAwayFromHome() async -> Bool {
        await StashRoute.isAway(baseURL: baseURL)
    }
}
