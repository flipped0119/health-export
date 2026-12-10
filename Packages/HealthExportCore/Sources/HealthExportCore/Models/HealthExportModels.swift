import Foundation

/// A single normalized HealthKit-derived metric data point (or aggregated bucket).
public struct HealthMetricPoint: Codable, Sendable, Equatable {
    public var date: Date
    public var qty: Double?
    public var min: Double?
    public var avg: Double?
    public var max: Double?
    public var source: String?

    public init(
        date: Date,
        qty: Double? = nil,
        min: Double? = nil,
        avg: Double? = nil,
        max: Double? = nil,
        source: String? = nil
    ) {
        self.date = date
        self.qty = qty
        self.min = min
        self.avg = avg
        self.max = max
        self.source = source
    }
}

/// A named series of metric points compatible with Health Auto Export v2 JSON payloads.
public struct HealthMetricSeries: Codable, Sendable, Equatable {
    public var name: String
    public var units: String
    public var data: [HealthMetricPoint]

    public init(name: String, units: String, data: [HealthMetricPoint]) {
        self.name = name
        self.units = units
        self.data = data
    }
}

/// A geographic track point belonging to a workout route (for JSON / GPX export).
public struct WorkoutRoutePoint: Codable, Sendable, Equatable {
    public var timestamp: Date
    public var latitude: Double
    public var longitude: Double
    public var altitude: Double?
    public var horizontalAccuracy: Double?
    public var speed: Double?

    public init(
        timestamp: Date,
        latitude: Double,
        longitude: Double,
        altitude: Double? = nil,
        horizontalAccuracy: Double? = nil,
        speed: Double? = nil
    ) {
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.horizontalAccuracy = horizontalAccuracy
        self.speed = speed
    }
}

/// A normalized workout record.
public struct WorkoutRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var start: Date
    public var end: Date
    public var durationSeconds: Double
    public var activeEnergyKcal: Double?
    public var distanceMeters: Double?
    public var route: [WorkoutRoutePoint]

    public init(
        id: String,
        name: String,
        start: Date,
        end: Date,
        durationSeconds: Double,
        activeEnergyKcal: Double? = nil,
        distanceMeters: Double? = nil,
        route: [WorkoutRoutePoint] = []
    ) {
        self.id = id
        self.name = name
        self.start = start
        self.end = end
        self.durationSeconds = durationSeconds
        self.activeEnergyKcal = activeEnergyKcal
        self.distanceMeters = distanceMeters
        self.route = route
    }
}

/// Top-level export payload container matching Health Auto Export's `data.metrics` / `data.workouts` shape.
public struct HealthExportPayload: Codable, Sendable, Equatable {
    public struct Body: Codable, Sendable, Equatable {
        public var metrics: [HealthMetricSeries]
        public var workouts: [WorkoutRecord]

        public init(metrics: [HealthMetricSeries] = [], workouts: [WorkoutRecord] = []) {
            self.metrics = metrics
            self.workouts = workouts
        }
    }

    public var schemaVersion: Int
    public var data: Body

    public init(schemaVersion: Int = 2, metrics: [HealthMetricSeries] = [], workouts: [WorkoutRecord] = []) {
        self.schemaVersion = schemaVersion
        self.data = Body(metrics: metrics, workouts: workouts)
    }

    public var isEmpty: Bool {
        data.metrics.allSatisfy { $0.data.isEmpty } && data.workouts.isEmpty
    }
}
