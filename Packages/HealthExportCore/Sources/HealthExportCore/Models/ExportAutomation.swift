import Foundation

public enum ExportFormat: String, Codable, Sendable, CaseIterable {
    case jsonV2 = "json_v2"
    case csv
    case gpx
}

public enum AggregationInterval: String, Codable, Sendable, CaseIterable {
    case raw
    case minute
    case hour
    case day
    case week
    case month
}

public enum ExportDestinationKind: String, Codable, Sendable, CaseIterable {
    case restAPI = "rest_api"
    case homeAssistant = "home_assistant"
    case mqtt
    case localFile = "local_file"
    case iCloudDrive = "icloud_drive"
}

/// Persistent configuration for a scheduled or background-triggered export automation.
/// Sensitive secrets (Bearer tokens, passwords) MUST NOT be stored here; use `credentialRef` to resolve from Keychain.
public struct ExportAutomation: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var format: ExportFormat
    public var aggregation: AggregationInterval
    public var destinationKind: ExportDestinationKind
    public var endpointURL: String?
    public var credentialRef: String?
    /// Explicit allowlist. An empty list selects no metrics.
    public var metricIdentifiers: [String]
    public var includeWorkouts: Bool
    public var includeWorkoutRoutes: Bool
    public var wifiOnly: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        format: ExportFormat = .jsonV2,
        aggregation: AggregationInterval = .hour,
        destinationKind: ExportDestinationKind = .restAPI,
        endpointURL: String? = nil,
        credentialRef: String? = nil,
        metricIdentifiers: [String] = [],
        includeWorkouts: Bool = true,
        includeWorkoutRoutes: Bool = false,
        wifiOnly: Bool = false
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.format = format
        self.aggregation = aggregation
        self.destinationKind = destinationKind
        self.endpointURL = endpointURL
        self.credentialRef = credentialRef
        self.metricIdentifiers = metricIdentifiers
        self.includeWorkouts = includeWorkouts
        self.includeWorkoutRoutes = includeWorkoutRoutes
        self.wifiOnly = wifiOnly
    }
}

public struct ExportRunResult: Codable, Sendable, Equatable {
    public enum Status: String, Codable, Sendable {
        case succeeded
        case skippedEmpty = "skipped_empty"
        case failed

        public init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer().decode(String.self)
            self = Status(rawValue: value) ?? .failed
        }
    }

    public var automationID: UUID
    public var startedAt: Date
    public var finishedAt: Date
    public var status: Status
    public var metricPointCount: Int
    public var workoutCount: Int
    public var bytesSent: Int
    public var errorCode: ExportErrorCode?
    public var errorMessage: String?

    public init(
        automationID: UUID,
        startedAt: Date,
        finishedAt: Date,
        status: Status,
        metricPointCount: Int = 0,
        workoutCount: Int = 0,
        bytesSent: Int = 0,
        errorCode: ExportErrorCode? = nil,
        errorMessage: String? = nil
    ) {
        self.automationID = automationID
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.status = status
        self.metricPointCount = metricPointCount
        self.workoutCount = workoutCount
        self.bytesSent = bytesSent
        self.errorCode = errorCode
        self.errorMessage = errorMessage
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            automationID: fields.decode(UUID.self, forKey: .automationID),
            startedAt: fields.decode(Date.self, forKey: .startedAt),
            finishedAt: fields.decode(Date.self, forKey: .finishedAt),
            status: fields.decode(Status.self, forKey: .status),
            metricPointCount: fields.decodeIfPresent(Int.self, forKey: .metricPointCount) ?? 0,
            workoutCount: fields.decodeIfPresent(Int.self, forKey: .workoutCount) ?? 0,
            bytesSent: fields.decodeIfPresent(Int.self, forKey: .bytesSent) ?? 0,
            errorCode: fields.decodeIfPresent(ExportErrorCode.self, forKey: .errorCode),
            errorMessage: fields.decodeIfPresent(String.self, forKey: .errorMessage)
        )
    }
}
