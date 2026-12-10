import Foundation

public actor InMemoryAnchorStore: AnchorStore {
    private var storage: [UUID: SyncAnchor] = [:]

    public init(initial: [UUID: SyncAnchor] = [:]) {
        self.storage = initial
    }

    public func anchor(for automationID: UUID) async -> SyncAnchor? {
        storage[automationID]
    }

    public func save(anchor: SyncAnchor, for automationID: UUID) async throws {
        storage[automationID] = anchor
    }
}
