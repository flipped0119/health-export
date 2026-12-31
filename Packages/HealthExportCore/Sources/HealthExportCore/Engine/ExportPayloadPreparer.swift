import Foundation

public struct PreparedDeliveryPayload: Sendable, Equatable {
    public let serialized: SerializedExport
    public let metricPointCount: Int
    public let workoutCount: Int

    struct DeliveryPolicy: Equatable, Sendable {
        let automationID: UUID
        let format: ExportFormat
        let destinationKind: ExportDestinationKind
        let endpointURL: String?
        let credentialRef: String?
        let metricIdentifiers: Set<String>
        let includeWorkouts: Bool
        let includeWorkoutRoutes: Bool

        init(_ automation: ExportAutomation) {
            automationID = automation.id
            format = automation.format
            destinationKind = automation.destinationKind
            endpointURL = automation.endpointURL
            credentialRef = automation.credentialRef
            metricIdentifiers = Set(automation.metricIdentifiers)
            includeWorkouts = automation.includeWorkouts
            includeWorkoutRoutes = automation.includeWorkoutRoutes
        }
    }

    private let policy: DeliveryPolicy

    init(serialized: SerializedExport, metricPointCount: Int, workoutCount: Int, automation: ExportAutomation) {
        policy = DeliveryPolicy(automation)
        self.serialized = serialized
        self.metricPointCount = metricPointCount
        self.workoutCount = workoutCount
    }

    func matches(_ automation: ExportAutomation) -> Bool {
        policy == DeliveryPolicy(automation)
    }
}

public enum ExportPayloadPreparer {
    public static func project(_ payload: HealthExportPayload, for automation: ExportAutomation) -> HealthExportPayload {
        let selected = Set(automation.metricIdentifiers)
        let metrics = payload.data.metrics.filter { selected.contains($0.name) }
        var workouts = automation.includeWorkouts ? payload.data.workouts : []
        if !automation.includeWorkoutRoutes {
            for index in workouts.indices {
                workouts[index].route = []
            }
        }
        return HealthExportPayload(schemaVersion: payload.schemaVersion, metrics: metrics, workouts: workouts)
    }

    public static func prepare(payload: HealthExportPayload, for automation: ExportAutomation) throws -> PreparedDeliveryPayload? {
        let projected = project(payload, for: automation)
        let metricPointCount = projected.data.metrics.reduce(0) { $0 + $1.data.count }
        let deliveredMetrics: Int
        let deliveredWorkouts: Int
        switch automation.format {
        case .jsonV2:
            guard !projected.isEmpty else { return nil }
            deliveredMetrics = metricPointCount
            deliveredWorkouts = projected.data.workouts.count
        case .csv:
            // CSV has no workout rows. A header alone must never commit the batch.
            guard metricPointCount > 0 else { return nil }
            deliveredMetrics = metricPointCount
            deliveredWorkouts = 0
        case .gpx:
            guard !projected.isEmpty else { return nil }
            deliveredMetrics = 0
            deliveredWorkouts = projected.data.workouts.filter { !$0.route.isEmpty }.count
        }
        let serialized = try HealthExportSerializer.serialize(projected, format: automation.format)
        return PreparedDeliveryPayload(
            serialized: serialized,
            metricPointCount: deliveredMetrics,
            workoutCount: deliveredWorkouts,
            automation: automation
        )
    }
}
