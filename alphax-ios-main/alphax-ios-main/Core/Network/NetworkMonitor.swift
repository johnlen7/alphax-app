import Foundation
import Network

enum NetworkConnectivityTransition: Equatable {
    case initial(isConnected: Bool, timestamp: Date)
    case offline(timestamp: Date)
    case onlineRestored(timestamp: Date)
}

@MainActor
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()

    @Published private(set) var isConnected: Bool = true
    @Published private(set) var isExpensive: Bool = false
    @Published private(set) var lastTransition: NetworkConnectivityTransition = .initial(
        isConnected: true,
        timestamp: Date()
    )

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "NetworkMonitorQueue")
    private var didReceiveInitialPathUpdate = false

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                let now = Date()
                let connectedNow = path.status == .satisfied
                let previous = self.didReceiveInitialPathUpdate ? self.isConnected : nil
                self.isConnected = connectedNow
                self.isExpensive = path.isExpensive
                if let transition = Self.transitionEvent(previous: previous, current: connectedNow, now: now) {
                    self.lastTransition = transition
                }
                self.didReceiveInitialPathUpdate = true
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }

    nonisolated static func transitionEvent(
        previous: Bool?,
        current: Bool,
        now: Date
    ) -> NetworkConnectivityTransition? {
        guard let previous else {
            return .initial(isConnected: current, timestamp: now)
        }
        guard previous != current else { return nil }
        if current {
            return .onlineRestored(timestamp: now)
        }
        return .offline(timestamp: now)
    }
}
