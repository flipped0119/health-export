import Foundation

/// Opaque incremental sync token (wraps serialized HKQueryAnchor on HealthKit platforms).
public struct SyncAnchor: Codable, Sendable, Equatable {
    public var rawValue: Data

    public init(rawValue: Data) {
        self.rawValue = rawValue
    }
}

public struct HealthFetchBatch: Sendable, Equatable {
    public var payload: HealthExportPayload
    public var nextAnchor: SyncAnchor?

    public init(payload: HealthExportPayload, nextAnchor: SyncAnchor?) {
        self.payload = payload
        self.nextAnchor = nextAnchor
    }
}

/// Platform-agnostic abstraction over HealthKit (iOS/iPadOS/watchOS) and CloudKit snapshots (macOS).
public protocol HealthDataSource: Sendable {
    func fetchBatch(
        for automation: ExportAutomation,
        since anchor: SyncAnchor?
    ) async throws -> HealthFetchBatch
}

/// Stores the last confirmed sync anchor per automation.
public protocol AnchorStore: Sendable {
    func anchor(for automationID: UUID) async -> SyncAnchor?
    func save(anchor: SyncAnchor, for automationID: UUID) async throws
}

/// Delivers serialized health export bytes to an external target (REST, Home Assistant, MQTT, File).
public protocol ExportDestination: Sendable {
    func send(
        _ serialized: SerializedExport,
        for automation: ExportAutomation
    ) async throws
}

/// Coordinates fetch -> serialize -> deliver -> commit anchor atomically per automation.
public actor ExportCoordinator {
    private let dataSource: any HealthDataSource
    private let anchorStore: any AnchorStore
    private let clock: @Sendable () -> Date

    public init(
        dataSource: any HealthDataSource,
        anchorStore: any AnchorStore,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.dataSource = dataSource
        self.anchorStore = anchorStore
        self.clock = clock
    }

    public func run(
        automation: ExportAutomation,
        destination: any ExportDestination
    ) async -> ExportRunResult {
        let startedAt = clock()
        do {
            let previousAnchor = await anchorStore.anchor(for: automation.id)
            let batch = try await dataSource.fetchBatch(for: automation, since: previousAnchor)

            if batch.payload.isEmpty {
                if let nextAnchor = batch.nextAnchor {
                    try await anchorStore.save(anchor: nextAnchor, for: automation.id)
                }
                return ExportRunResult(
                    automationID: automation.id,
                    startedAt: startedAt,
                    finishedAt: clock(),
                    status: .skippedEmpty
                )
            }

            let serialized = try HealthExportSerializer.serialize(
                batch.payload,
                format: automation.format
            )
            try await destination.send(serialized, for: automation)

            // Invariant: commit anchor ONLY after destination confirms delivery.
            if let nextAnchor = batch.nextAnchor {
                try await anchorStore.save(anchor: nextAnchor, for: automation.id)
            }

            let metricPoints = batch.payload.data.metrics.reduce(0) { $0 + $1.data.count }
            return ExportRunResult(
                automationID: automation.id,
                startedAt: startedAt,
                finishedAt: clock(),
                status: .succeeded,
                metricPointCount: metricPoints,
                workoutCount: batch.payload.data.workouts.count,
                bytesSent: serialized.data.count
            )
        } catch {
            return ExportRunResult(
                automationID: automation.id,
                startedAt: startedAt,
                finishedAt: clock(),
                status: .failed,
                errorMessage: String(describing: error)
            )
        }
    }
}
