import Foundation
import Network

/// How this device reaches Stash.
enum StashRoute {
    /// True over mobile data, or through a VPN (the WireGuard app), or if Stash doesn't answer
    /// within 3 seconds. Asks the connection itself: a VPN that only carries Stash's address doesn't
    /// show on the device's main network.
    static func isAway(baseURL: URL) async -> Bool {
        guard let host = baseURL.host,
              let port = NWEndpoint.Port(rawValue: UInt16(baseURL.port ?? (baseURL.scheme == "https" ? 443 : 80)))
        else { return true }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        let queue = DispatchQueue(label: "stash-route")
        return await withCheckedContinuation { continuation in
            var isDone = false
            // Only ever called on `queue`.
            func finish(_ away: Bool) {
                guard !isDone else { return }
                isDone = true
                connection.stateUpdateHandler = nil
                connection.cancel()
                continuation.resume(returning: away)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let path = connection.currentPath
                    let isLocal = path?.usesInterfaceType(.wifi) == true || path?.usesInterfaceType(.wiredEthernet) == true
                    finish(!isLocal || path?.usesInterfaceType(.other) == true || path?.isExpensive == true)
                case .failed, .cancelled:
                    finish(true)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 3) { finish(true) }
        }
    }
}
