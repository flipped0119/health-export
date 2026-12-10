import Foundation
import Testing
@testable import HealthExportCore

private struct StubDataSource: HealthDataSource {
    let batch: HealthFetchBatch

    func fetchBatch(for automation: ExportAutomation, since anchor: SyncAnchor?) async throws -> HealthFetchBatch {
        batch
    }
}

private actor RecordingDestination: ExportDestination {
    var received: [SerializedExport] = []
    var shouldFail: Error?

    init(shouldFail: Error? = nil) {
        self.shouldFail = shouldFail
    }

    func send(_ serialized: SerializedExport, for automation: ExportAutomation) async throws {
        if let shouldFail {
            throw shouldFail
        }
        received.append(serialized)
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
        let url = request.url ?? URL(string: "https://example.invalid")!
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
    func bearerToken(for ref: String) async throws -> String? { token }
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
                        WorkoutRoutePoint(timestamp: timestamp, latitude: 31.2304, longitude: 121.4737, altitude: 12.5),
                    ]
                ),
            ]
        )
    }

    @Test("Commits anchor only after successful delivery")
    func commitsAnchorAfterDelivery() async throws {
        let anchorStore = InMemoryAnchorStore()
        let nextAnchor = SyncAnchor(rawValue: Data("anchor-v2".utf8))
        let coordinator = ExportCoordinator(
            dataSource: StubDataSource(batch: HealthFetchBatch(payload: samplePayload(), nextAnchor: nextAnchor)),
            anchorStore: anchorStore
        )
        let automation = ExportAutomation(name: "Hourly Sync", format: .jsonV2)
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
    func preservesAnchorOnFailure() async throws {
        let automation = ExportAutomation(name: "Failing Sync", format: .jsonV2)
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
        let serialized = try HealthExportSerializer.serialize(samplePayload(), format: .jsonV2)

        try await destination.send(serialized, for: automation)

        let captured = await transport.lastRequest
        #expect(captured?.httpMethod == "POST")
        #expect(captured?.value(forHTTPHeaderField: "Authorization") == "Bearer demo-token-placeholder")
        #expect(captured?.value(forHTTPHeaderField: "X-Source") == "HealthExport")

        let failingDestination = RESTWebhookDestination(transport: StubHTTPTransport(statusCode: 503))
        await #expect(throws: RESTDestinationError.httpFailure(statusCode: 503)) {
            try await failingDestination.send(serialized, for: automation)
        }
    }
}
