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
        _ payload: PreparedDeliveryPayload,
        for automation: ExportAutomation
    ) async throws
}

/// Coordinates fetch -> project -> serialize -> deliver -> commit anchor atomically per automation.
public actor ExportCoordinator {
    private let dataSource: any HealthDataSource
    private let anchorStore: any AnchorStore
    private let clock: @Sendable () -> Date
    private let maxScanPages: Int

    public init(
        dataSource: any HealthDataSource,
        anchorStore: any AnchorStore,
        clock: @escaping @Sendable () -> Date = { Date() },
        maxScanPages: Int = 100
    ) {
        self.dataSource = dataSource
        self.anchorStore = anchorStore
        self.clock = clock
        self.maxScanPages = max(1, maxScanPages)
    }

    public func run(
        automation: ExportAutomation,
        destination: any ExportDestination
    ) async -> ExportRunResult {
        let startedAt = clock()
        do {
            let committedAnchor = await anchorStore.anchor(for: automation.id)
            var scanAnchor = committedAnchor
            var visitedAnchors: Set<Data> = committedAnchor.map { [$0.rawValue] } ?? []
            var skippedFilteredBatch = false
            var scannedPages = 0

            while scannedPages < maxScanPages {
                try Task.checkCancellation()
                scannedPages += 1
                let batch = try await dataSource.fetchBatch(for: automation, since: scanAnchor)

                if batch.payload.isEmpty {
                    if !skippedFilteredBatch {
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
                    guard let nextAnchor = batch.nextAnchor, visitedAnchors.insert(nextAnchor.rawValue).inserted else {
                        return ExportRunResult(
                            automationID: automation.id,
                            startedAt: startedAt,
                            finishedAt: clock(),
                            status: .skippedEmpty
                        )
                    }
                    scanAnchor = nextAnchor
                    continue
                }

                guard let prepared = try ExportPayloadPreparer.prepare(payload: batch.payload, for: automation) else {
                    // A selection change may make this batch deliverable later.
                    // Keep the committed anchor intact while scanning subsequent pages.
                    skippedFilteredBatch = true
                    guard let nextAnchor = batch.nextAnchor, visitedAnchors.insert(nextAnchor.rawValue).inserted else {
                        return ExportRunResult(
                            automationID: automation.id,
                            startedAt: startedAt,
                            finishedAt: clock(),
                            status: .skippedEmpty
                        )
                    }
                    scanAnchor = nextAnchor
                    continue
                }

                try await destination.send(prepared, for: automation)

                // Invariant: commit anchor ONLY after destination confirms delivery.
                if let nextAnchor = batch.nextAnchor {
                    try await anchorStore.save(anchor: nextAnchor, for: automation.id)
                }

                return ExportRunResult(
                    automationID: automation.id,
                    startedAt: startedAt,
                    finishedAt: clock(),
                    status: .succeeded,
                    metricPointCount: prepared.metricPointCount,
                    workoutCount: prepared.workoutCount,
                    bytesSent: prepared.serialized.data.count
                )
            }

            return ExportRunResult(
                automationID: automation.id,
                startedAt: startedAt,
                finishedAt: clock(),
                status: .skippedEmpty
            )
        } catch {
            let code = ExportErrorSanitizer.classify(error)
            return ExportRunResult(
                automationID: automation.id,
                startedAt: startedAt,
                finishedAt: clock(),
                status: .failed,
                errorCode: code,
                errorMessage: code.safeSummary
            )
        }
    }
}
