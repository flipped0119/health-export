import Foundation
@testable import HealthExportCore
import Testing

private struct StubDataSource: HealthDataSource {
    let batch: HealthFetchBatch

    func fetchBatch(for _: ExportAutomation, since _: SyncAnchor?) async throws -> HealthFetchBatch {
        batch
    }
}

private actor PagedDataSource: HealthDataSource {
    private let pages: [Data?: HealthFetchBatch]
    private(set) var requestedAnchors: [SyncAnchor?] = []

    init(pages: [(SyncAnchor?, HealthFetchBatch)]) {
        self.pages = Dictionary(
            pages.map { ($0.0?.rawValue, $0.1) },
            uniquingKeysWith: { _, latest in latest }
        )
    }

    func fetchBatch(for _: ExportAutomation, since anchor: SyncAnchor?) async throws -> HealthFetchBatch {
        requestedAnchors.append(anchor)
        return pages[anchor?.rawValue] ?? HealthFetchBatch(payload: HealthExportPayload(), nextAnchor: nil)
    }
}

private actor RecordingDestination: ExportDestination {
    var received: [PreparedDeliveryPayload] = []
    var shouldFail: Error?

    init(shouldFail: Error? = nil) {
        self.shouldFail = shouldFail
    }

    func send(_ payload: PreparedDeliveryPayload, for _: ExportAutomation) async throws {
        if let shouldFail {
            throw shouldFail
        }
        received.append(payload)
    }
}

private actor StubHTTPTransport: HTTPTransport {
    var lastRequest: URLRequest?
    let statusCode: Int

    init(statusCode: Int) {
        self.statusCode = statusCode
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lastRequest = request
        guard let url = request.url else { throw URLError(.badURL) }
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        ) else {
            throw URLError(.badServerResponse)
        }
        return (Data(), response)
    }
}

private struct StaticCredentialProvider: CredentialProvider {
    let token: String?
    func bearerToken(for _: String) async throws -> String? { token }
}

private enum SampleError: Error {
    case networkUnavailable
}

@Suite("HealthExportCore")
struct ExportCoordinatorTests {
    private func samplePayload() -> HealthExportPayload {
        let timestamp = Date(timeIntervalSince1970: 1_765_324_800)
        return HealthExportPayload(
            metrics: [
                HealthMetricSeries(
                    name: "heart_rate",
                    units: "count/min",
                    data: [
                        HealthMetricPoint(date: timestamp, min: 58, avg: 64, max: 72, source: "Apple Watch"),
                    ]
                ),
            ],
            workouts: [
                WorkoutRecord(
                    id: "workout-1",
                    name: "Outdoor Run",
                    start: timestamp,
                    end: timestamp.addingTimeInterval(1800),
                    durationSeconds: 1800,
                    activeEnergyKcal: 260,
                    distanceMeters: 5000,
                    route: [
                        WorkoutRoutePoint(timestamp: timestamp, latitude: 31.2304, longitude: 121.4737, altitude: 12.5, speed: 3.45),
                    ]
                ),
            ]
        )
    }

    @Test("Commits anchor only after successful delivery")
    func commitsAnchorAfterDelivery() async {
        let anchorStore = InMemoryAnchorStore()
        let nextAnchor = SyncAnchor(rawValue: Data("anchor-v2".utf8))
        let coordinator = ExportCoordinator(
            dataSource: StubDataSource(batch: HealthFetchBatch(payload: samplePayload(), nextAnchor: nextAnchor)),
            anchorStore: anchorStore
        )
        let automation = ExportAutomation(name: "Hourly Sync", format: .jsonV2, metricIdentifiers: ["heart_rate"])
        let destination = RecordingDestination()

        let result = await coordinator.run(automation: automation, destination: destination)

        #expect(result.status == .succeeded)
        #expect(result.metricPointCount == 1)
        #expect(result.workoutCount == 1)
        #expect(result.bytesSent > 0)
        #expect(await anchorStore.anchor(for: automation.id) == nextAnchor)
        #expect(await destination.received.count == 1)
    }

    @Test("Preserves previous anchor when delivery fails")
    func preservesAnchorOnFailure() async {
        let automation = ExportAutomation(name: "Failing Sync", format: .jsonV2, metricIdentifiers: ["heart_rate"])
        let oldAnchor = SyncAnchor(rawValue: Data("anchor-v1".utf8))
        let nextAnchor = SyncAnchor(rawValue: Data("anchor-v2".utf8))
        let anchorStore = InMemoryAnchorStore(initial: [automation.id: oldAnchor])
        let coordinator = ExportCoordinator(
            dataSource: StubDataSource(batch: HealthFetchBatch(payload: samplePayload(), nextAnchor: nextAnchor)),
            anchorStore: anchorStore
        )
        let destination = RecordingDestination(shouldFail: SampleError.networkUnavailable)

        let result = await coordinator.run(automation: automation, destination: destination)

        #expect(result.status == .failed)
        #expect(result.errorMessage != nil)
        #expect(await anchorStore.anchor(for: automation.id) == oldAnchor)
    }

    @Test("Skips delivery when payload is empty")
    func skipsEmptyPayload() async {
        let anchorStore = InMemoryAnchorStore()
        let nextAnchor = SyncAnchor(rawValue: Data("anchor-empty".utf8))
        let coordinator = ExportCoordinator(
            dataSource: StubDataSource(batch: HealthFetchBatch(payload: HealthExportPayload(), nextAnchor: nextAnchor)),
            anchorStore: anchorStore
        )
        let automation = ExportAutomation(name: "Empty Sync")
        let destination = RecordingDestination()

        let result = await coordinator.run(automation: automation, destination: destination)

        #expect(result.status == .skippedEmpty)
        #expect(await destination.received.isEmpty)
        #expect(await anchorStore.anchor(for: automation.id) == nextAnchor)
    }

    @Test("Serializes JSON v2, CSV, and GPX formats")
    func serializesFormats() throws {
        let payload = samplePayload()

        let json = try HealthExportSerializer.serialize(payload, format: .jsonV2)
        #expect(json.contentType == "application/json")
        #expect(String(data: json.data, encoding: .utf8)?.contains("\"heart_rate\"") == true)

        let csv = try HealthExportSerializer.serialize(payload, format: .csv)
        let csvText = String(data: csv.data, encoding: .utf8) ?? ""
        #expect(csvText.contains("metric,units,date,qty,min,avg,max,source"))
        #expect(csvText.contains("heart_rate,count/min"))

        let gpx = try HealthExportSerializer.serialize(payload, format: .gpx)
        let gpxText = String(data: gpx.data, encoding: .utf8) ?? ""
        #expect(gpxText.contains("<gpx version=\"1.1\""))
        #expect(gpxText.contains("<name>Outdoor Run</name>"))
    }

    @Test("RESTWebhookDestination attaches bearer token and checks HTTP status")
    func restDestinationAuthAndStatus() async throws {
        let transport = StubHTTPTransport(statusCode: 202)
        let destination = RESTWebhookDestination(
            transport: transport,
            credentials: StaticCredentialProvider(token: "demo-token-placeholder"),
            extraHeaders: ["X-Source": "HealthExport"]
        )
        let automation = ExportAutomation(
            name: "Webhook",
            endpointURL: "https://example.com/ingest",
            credentialRef: "healthexport.webhook.demo"
        )
        let prepared = try #require(try ExportPayloadPreparer.prepare(payload: samplePayload(), for: automation))

        try await destination.send(prepared, for: automation)

        let captured = await transport.lastRequest
        #expect(captured?.httpMethod == "POST")
        #expect(captured?.value(forHTTPHeaderField: "Authorization") == "Bearer demo-token-placeholder")
        #expect(captured?.value(forHTTPHeaderField: "X-Source") == "HealthExport")

        #expect(captured?.httpBody == prepared.serialized.data)
        #expect(captured?.value(forHTTPHeaderField: "Content-Type") == prepared.serialized.contentType)
        let failingDestination = RESTWebhookDestination(
            transport: StubHTTPTransport(statusCode: 503),
            credentials: StaticCredentialProvider(token: "demo-token-placeholder")
        )
        await #expect(throws: RESTDestinationError.httpFailure(statusCode: 503)) {
            try await failingDestination.send(prepared, for: automation)
        }
    }

    @Test("Workout-only delivery keeps metadata and removes every route point")
    func stripsRoutes() async throws {
        let automation = ExportAutomation(name: "Workouts", includeWorkouts: true, includeWorkoutRoutes: false)
        var source = samplePayload()
        source.schemaVersion = 3
        let coordinator = ExportCoordinator(
            dataSource: StubDataSource(batch: HealthFetchBatch(payload: source, nextAnchor: nil)),
            anchorStore: InMemoryAnchorStore()
        )
        let destination = RecordingDestination()
        let result = await coordinator.run(automation: automation, destination: destination)
        let received = await destination.received
        let bytes = try #require(received.first?.serialized.data)
        let json = String(decoding: bytes, as: UTF8.self)
        for excluded in ["31.2304", "121.4737", "12.5", "3.45", "heart_rate"] {
            #expect(!json.contains(excluded))
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let delivered = try decoder.decode(HealthExportPayload.self, from: bytes)
        var expected = try #require(source.data.workouts.first)
        expected.route = []
        #expect(delivered == HealthExportPayload(schemaVersion: 3, workouts: [expected]))
        #expect(result.metricPointCount == 0)
        #expect(result.workoutCount == 1)
        #expect(result.bytesSent == bytes.count)
    }

    @Test("Metric selection and workout exclusion apply to both bytes and counts")
    func filtersMetricsAndWorkouts() async throws {
        var source = samplePayload()
        source.data.metrics.append(HealthMetricSeries(name: "steps", units: "count", data: [HealthMetricPoint(date: Date(), qty: 10)]))
        let automation = ExportAutomation(
            name: "Metrics",
            metricIdentifiers: ["heart_rate"],
            includeWorkouts: false,
            includeWorkoutRoutes: true
        )
        let coordinator = ExportCoordinator(
            dataSource: StubDataSource(batch: HealthFetchBatch(payload: source, nextAnchor: nil)),
            anchorStore: InMemoryAnchorStore()
        )
        let destination = RecordingDestination()
        let result = await coordinator.run(automation: automation, destination: destination)
        let received = await destination.received
        let bytes = try #require(received.first?.serialized.data)
        let json = String(decoding: bytes, as: UTF8.self)
        #expect(json.contains("heart_rate"))
        #expect(!json.contains("steps"))
        #expect(!json.contains("workout-1"))
        #expect(!json.contains("Outdoor Run"))
        #expect(result.metricPointCount == 1)
        #expect(result.workoutCount == 0)
        #expect(result.bytesSent == bytes.count)
    }

    @Test("A filtered-out batch leaves the previous anchor intact")
    func skipsProjectedEmpty() async {
        let automation = ExportAutomation(name: "None", metricIdentifiers: [], includeWorkouts: false)
        let previous = SyncAnchor(rawValue: Data([1]))
        let store = InMemoryAnchorStore(initial: [automation.id: previous])
        let batch = HealthFetchBatch(payload: samplePayload(), nextAnchor: SyncAnchor(rawValue: Data([2])))
        let coordinator = ExportCoordinator(dataSource: StubDataSource(batch: batch), anchorStore: store)
        let destination = RecordingDestination()
        let result = await coordinator.run(automation: automation, destination: destination)
        #expect(result.status == .skippedEmpty)
        #expect(await destination.received.isEmpty)
        #expect(await store.anchor(for: automation.id) == previous)
    }

    @Test("CSV without selected metric points preserves the previous anchor")
    func skipsHeaderOnlyCSV() async {
        let automation = ExportAutomation(name: "CSV", format: .csv, metricIdentifiers: [], includeWorkouts: true)
        let previous = SyncAnchor(rawValue: Data([1]))
        let anchorStore = InMemoryAnchorStore(initial: [automation.id: previous])
        let batch = HealthFetchBatch(payload: samplePayload(), nextAnchor: SyncAnchor(rawValue: Data([2])))
        let coordinator = ExportCoordinator(dataSource: StubDataSource(batch: batch), anchorStore: anchorStore)
        let destination = RecordingDestination()

        let result = await coordinator.run(automation: automation, destination: destination)

        #expect(result.status == .skippedEmpty)
        #expect(await destination.received.isEmpty)
        #expect(await anchorStore.anchor(for: automation.id) == previous)
    }

    @Test("CSV delivers and counts only selected metric points")
    func deliversMetricCSV() async throws {
        let automation = ExportAutomation(name: "CSV", format: .csv, metricIdentifiers: ["heart_rate"], includeWorkouts: true)
        let batch = HealthFetchBatch(payload: samplePayload(), nextAnchor: nil)
        let coordinator = ExportCoordinator(dataSource: StubDataSource(batch: batch), anchorStore: InMemoryAnchorStore())
        let destination = RecordingDestination()

        let result = await coordinator.run(automation: automation, destination: destination)

        #expect(result.status == .succeeded)
        #expect(result.metricPointCount == 1)
        #expect(result.workoutCount == 0)
        let received = await destination.received
        let bytes = try #require(received.first?.serialized.data)
        #expect(String(decoding: bytes, as: UTF8.self).contains("heart_rate,count/min"))
    }

    @Test("Scans past filtered metric page and delivers matching subsequent page")
    func scansPastFilteredMetricPage() async throws {
        let anchor0 = SyncAnchor(rawValue: Data("anchor-0".utf8))
        let anchor1 = SyncAnchor(rawValue: Data("anchor-1".utf8))
        let anchor2 = SyncAnchor(rawValue: Data("anchor-2".utf8))
        let timestamp = Date(timeIntervalSince1970: 1_765_324_800)
        let page1 = HealthExportPayload(metrics: [
            HealthMetricSeries(name: "steps", units: "count", data: [HealthMetricPoint(date: timestamp, qty: 100)]),
        ])
        let page2 = HealthExportPayload(metrics: [
            HealthMetricSeries(name: "heart_rate", units: "count/min", data: [HealthMetricPoint(date: timestamp, avg: 68)]),
        ])
        let dataSource = PagedDataSource(pages: [
            (anchor0, HealthFetchBatch(payload: page1, nextAnchor: anchor1)),
            (anchor1, HealthFetchBatch(payload: page2, nextAnchor: anchor2)),
        ])
        let automation = ExportAutomation(
            name: "Heart Rate Only",
            format: .jsonV2,
            metricIdentifiers: ["heart_rate"],
            includeWorkouts: false
        )
        let anchorStore = InMemoryAnchorStore(initial: [automation.id: anchor0])
        let coordinator = ExportCoordinator(dataSource: dataSource, anchorStore: anchorStore)
        let destination = RecordingDestination()

        let result = await coordinator.run(automation: automation, destination: destination)

        #expect(result.status == .succeeded)
        #expect(result.metricPointCount == 1)
        #expect(result.workoutCount == 0)
        #expect(await anchorStore.anchor(for: automation.id) == anchor2)
        #expect(await dataSource.requestedAnchors == [anchor0, anchor1])
        let received = await destination.received
        #expect(received.count == 1)
        let bytes = try #require(received.first?.serialized.data)
        let json = String(decoding: bytes, as: UTF8.self)
        #expect(json.contains("heart_rate"))
        #expect(!json.contains("steps"))
    }

    @Test("Scans past workout-only CSV page and delivers subsequent metric page")
    func scansPastWorkoutOnlyCSVPage() async throws {
        let anchor1 = SyncAnchor(rawValue: Data("csv-anchor-1".utf8))
        let anchor2 = SyncAnchor(rawValue: Data("csv-anchor-2".utf8))
        let workoutsOnly = HealthExportPayload(workouts: samplePayload().data.workouts)
        let metricsOnly = HealthExportPayload(metrics: samplePayload().data.metrics)
        let dataSource = PagedDataSource(pages: [
            (nil, HealthFetchBatch(payload: workoutsOnly, nextAnchor: anchor1)),
            (anchor1, HealthFetchBatch(payload: metricsOnly, nextAnchor: anchor2)),
        ])
        let automation = ExportAutomation(
            name: "CSV Metrics",
            format: .csv,
            metricIdentifiers: ["heart_rate"],
            includeWorkouts: true
        )
        let anchorStore = InMemoryAnchorStore()
        let coordinator = ExportCoordinator(dataSource: dataSource, anchorStore: anchorStore)
        let destination = RecordingDestination()

        let result = await coordinator.run(automation: automation, destination: destination)

        #expect(result.status == .succeeded)
        #expect(result.metricPointCount == 1)
        #expect(result.workoutCount == 0)
        #expect(await anchorStore.anchor(for: automation.id) == anchor2)
        #expect(await dataSource.requestedAnchors == [nil, anchor1])
        let received = await destination.received
        #expect(received.count == 1)
        let bytes = try #require(received.first?.serialized.data)
        let csv = String(decoding: bytes, as: UTF8.self)
        #expect(csv.contains("heart_rate,count/min"))
    }

    @Test("Preserves committed anchor when scanning filtered pages ends without confirmed delivery")
    func preservesAnchorAcrossUnconfirmedFilteredScan() async {
        let anchor0 = SyncAnchor(rawValue: Data("a0".utf8))
        let anchor1 = SyncAnchor(rawValue: Data("a1".utf8))
        let anchor2 = SyncAnchor(rawValue: Data("a2".utf8))
        let timestamp = Date(timeIntervalSince1970: 1_765_324_800)
        let unselected = HealthExportPayload(metrics: [
            HealthMetricSeries(name: "steps", units: "count", data: [HealthMetricPoint(date: timestamp, qty: 10)]),
        ])
        let selected = HealthExportPayload(metrics: [
            HealthMetricSeries(name: "heart_rate", units: "count/min", data: [HealthMetricPoint(date: timestamp, avg: 70)]),
        ])
        let automation = ExportAutomation(
            name: "Filtered Scan",
            format: .jsonV2,
            metricIdentifiers: ["heart_rate"],
            includeWorkouts: false
        )

        // Delivery failure on page 2 must not commit page 1's scan anchor.
        let failingSource = PagedDataSource(pages: [
            (anchor0, HealthFetchBatch(payload: unselected, nextAnchor: anchor1)),
            (anchor1, HealthFetchBatch(payload: selected, nextAnchor: anchor2)),
        ])
        let failingStore = InMemoryAnchorStore(initial: [automation.id: anchor0])
        let failingCoordinator = ExportCoordinator(dataSource: failingSource, anchorStore: failingStore)
        let failedResult = await failingCoordinator.run(
            automation: automation,
            destination: RecordingDestination(shouldFail: SampleError.networkUnavailable)
        )
        #expect(failedResult.status == .failed)
        #expect(await failingStore.anchor(for: automation.id) == anchor0)

        // Filtered page 1 followed by empty page 2 must not commit any anchor.
        let emptyTailSource = PagedDataSource(pages: [
            (anchor0, HealthFetchBatch(payload: unselected, nextAnchor: anchor1)),
            (anchor1, HealthFetchBatch(payload: HealthExportPayload(), nextAnchor: anchor2)),
            (anchor2, HealthFetchBatch(payload: HealthExportPayload(), nextAnchor: nil)),
        ])
        let emptyTailStore = InMemoryAnchorStore(initial: [automation.id: anchor0])
        let emptyTailCoordinator = ExportCoordinator(dataSource: emptyTailSource, anchorStore: emptyTailStore)
        let emptyTailDest = RecordingDestination()
        let emptyTailResult = await emptyTailCoordinator.run(automation: automation, destination: emptyTailDest)
        #expect(emptyTailResult.status == .skippedEmpty)
        #expect(await emptyTailDest.received.isEmpty)
        #expect(await emptyTailStore.anchor(for: automation.id) == anchor0)

        // Cyclic anchors during filtered scan must stop without advancing committed anchor.
        let cyclicSource = PagedDataSource(pages: [
            (anchor0, HealthFetchBatch(payload: unselected, nextAnchor: anchor1)),
            (anchor1, HealthFetchBatch(payload: unselected, nextAnchor: anchor0)),
        ])
        let cyclicStore = InMemoryAnchorStore(initial: [automation.id: anchor0])
        let cyclicCoordinator = ExportCoordinator(dataSource: cyclicSource, anchorStore: cyclicStore)
        let cyclicDest = RecordingDestination()
        let cyclicResult = await cyclicCoordinator.run(automation: automation, destination: cyclicDest)
        #expect(cyclicResult.status == .skippedEmpty)
        #expect(await cyclicDest.received.isEmpty)
        #expect(await cyclicStore.anchor(for: automation.id) == anchor0)
        #expect(await cyclicSource.requestedAnchors == [anchor0, anchor1])
    }

    @Test("GPX requires explicit route permission")
    func routeOptIn() throws {
        let denied = ExportAutomation(name: "GPX", format: .gpx)
        #expect(throws: ExportSerializationError.noWorkoutRoutesForGPX) {
            try ExportPayloadPreparer.prepare(payload: samplePayload(), for: denied)
        }
        let allowed = ExportAutomation(name: "GPX", format: .gpx, includeWorkoutRoutes: true)
        let prepared = try #require(try ExportPayloadPreparer.prepare(payload: samplePayload(), for: allowed))
        #expect(String(decoding: prepared.serialized.data, as: UTF8.self).contains("31.2304"))
    }

    @Test("Failed run JSON contains only allowlisted failure details")
    func sanitizesPersistedErrors() async throws {
        struct SensitiveError: Error, CustomStringConvertible {
            let description: String
        }
        let raw = "https://alice:hunter2@example.com/ingest?api_key=secret-token-xyz"
        let url = try #require(URL(string: raw))
        let bearer = "Bearer super-secret-jwt"
        let network = URLError(.timedOut, userInfo: [
            NSURLErrorFailingURLErrorKey: url,
            NSLocalizedDescriptionKey: bearer,
        ])
        let errors: [(any Error, ExportErrorCode)] = [
            (SensitiveError(description: "\(raw) \(bearer)"), .exportFailed),
            (network, .timeout),
        ]
        let batch = HealthFetchBatch(payload: samplePayload(), nextAnchor: nil)
        let coordinator = ExportCoordinator(dataSource: StubDataSource(batch: batch), anchorStore: InMemoryAnchorStore())
        for (error, code) in errors {
            let result = await coordinator.run(
                automation: ExportAutomation(name: "Webhook"),
                destination: RecordingDestination(shouldFail: error)
            )
            #expect(result.status == .failed)
            #expect(result.errorCode == code)
            #expect(result.errorMessage == code.safeSummary)
            let json = try String(decoding: JSONEncoder().encode(result), as: UTF8.self)
            #expect(json.contains(code.rawCode))
            for secret in ["secret-token-xyz", "api_key", "super-secret-jwt", "hunter2", "example.com", "Bearer"] {
                #expect(!json.contains(secret))
            }
        }
    }
}
