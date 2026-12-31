import Foundation
@testable import HealthExportCore
import Testing

private actor CountingTransport: HTTPTransport {
    private(set) var calls = 0

    func send(_: URLRequest) async throws -> (Data, HTTPURLResponse) {
        calls += 1
        throw URLError(.cancelled)
    }
}

private struct TestCredentials: CredentialProvider {
    let token: String?
    func bearerToken(for _: String) async throws -> String? { token }
}

private struct UnavailableCredentials: CredentialProvider {
    func bearerToken(for _: String) async throws -> String? { throw URLError(.cancelled) }
}

@Suite("Webhook validation")
struct RESTValidationTests {
    private func reject(
        _ expected: RESTDestinationError,
        url: String? = "https://example.com/ingest",
        ref: String? = "test-ref",
        credentials: any CredentialProvider = TestCredentials(token: "placeholder"),
        headers: [String: String] = [:]
    ) async {
        let transport = CountingTransport()
        let destination = RESTWebhookDestination(transport: transport, credentials: credentials, extraHeaders: headers)
        let automation = ExportAutomation(name: "Webhook", endpointURL: url, credentialRef: ref)
        let prepared = PreparedDeliveryPayload(
            serialized: SerializedExport(data: Data(), contentType: "application/json", fileExtension: "json"),
            metricPointCount: 0,
            workoutCount: 0,
            automation: automation
        )
        await #expect(throws: expected) {
            try await destination.send(prepared, for: automation)
        }
        #expect(await transport.calls == 0)
    }

    @Test("A prepared payload cannot be reused after an automation or privacy change")
    func rejectsMismatchedPolicy() async throws {
        let automation = ExportAutomation(
            name: "Webhook",
            endpointURL: "https://example.com/ingest",
            metricIdentifiers: ["heart_rate"],
            includeWorkouts: true,
            includeWorkoutRoutes: true
        )
        let point = HealthMetricPoint(date: Date(), qty: 72)
        let source = HealthExportPayload(metrics: [HealthMetricSeries(name: "heart_rate", units: "count/min", data: [point])])
        let prepared = try #require(try ExportPayloadPreparer.prepare(payload: source, for: automation))
        let transport = CountingTransport()
        let destination = RESTWebhookDestination(transport: transport)
        var routes = automation
        routes.includeWorkoutRoutes = false
        var metrics = automation
        metrics.metricIdentifiers = []
        var workouts = automation
        workouts.includeWorkouts = false
        var format = automation
        format.format = .csv
        var identity = automation
        identity.id = UUID()

        for changed in [routes, metrics, workouts, format, identity] {
            await #expect(throws: RESTDestinationError.payloadAutomationMismatch) {
                try await destination.send(prepared, for: changed)
            }
            #expect(await transport.calls == 0)
        }
    }

    @Test("A prepared payload cannot be redirected to a different destination target or credential")
    func rejectsMismatchedDeliveryTarget() async throws {
        let automation = ExportAutomation(
            name: "Webhook",
            destinationKind: .restAPI,
            endpointURL: "https://example.com/ingest",
            credentialRef: "cred-primary",
            metricIdentifiers: ["heart_rate"],
            includeWorkouts: false
        )
        let point = HealthMetricPoint(date: Date(), qty: 72)
        let source = HealthExportPayload(metrics: [HealthMetricSeries(name: "heart_rate", units: "count/min", data: [point])])
        let prepared = try #require(try ExportPayloadPreparer.prepare(payload: source, for: automation))
        let transport = CountingTransport()
        let destination = RESTWebhookDestination(transport: transport, credentials: UnavailableCredentials())

        var differentEndpoint = automation
        differentEndpoint.endpointURL = "https://other.example.com/ingest"
        var clearedEndpoint = automation
        clearedEndpoint.endpointURL = nil
        var differentKind = automation
        differentKind.destinationKind = .homeAssistant
        var differentCredential = automation
        differentCredential.credentialRef = "cred-secondary"
        var clearedCredential = automation
        clearedCredential.credentialRef = nil

        for changed in [differentEndpoint, clearedEndpoint, differentKind, differentCredential, clearedCredential] {
            await #expect(throws: RESTDestinationError.payloadAutomationMismatch) {
                try await destination.send(prepared, for: changed)
            }
            #expect(await transport.calls == 0)
        }

        // Re-preparing for the updated target allows delivery to proceed to transport.
        var retargeted = differentEndpoint
        retargeted.credentialRef = nil
        let reprepared = try #require(try ExportPayloadPreparer.prepare(payload: source, for: retargeted))
        let retargetedTransport = CountingTransport()
        let retargetedDestination = RESTWebhookDestination(transport: retargetedTransport)
        await #expect(throws: URLError(.cancelled)) {
            try await retargetedDestination.send(reprepared, for: retargeted)
        }
        #expect(await retargetedTransport.calls == 1)
    }

    @Test("Credential failures stop delivery")
    func credentials() async {
        let tokens: [String?] = [nil, "", "  \n\t", "a\rb", "a\nb", "a\r\nb"]
        for token in tokens {
            await reject(.missingCredential, credentials: TestCredentials(token: token))
        }
        for ref in ["", " \t\n"] {
            await reject(.missingCredential, ref: ref, credentials: UnavailableCredentials())
        }
        await reject(.credentialUnavailable, credentials: UnavailableCredentials())
    }

    @Test("Header validation is deterministic and independent of credentials")
    func headers() async {
        let names = [
            "authorization", "Authorization", "Content-Type", "content-type", "IDEMPOTENCY-KEY", "idempotency-key",
            " Authorization ", "", "  ", "X-Name\r", "X-Name\nInjected",
        ]
        for key in names {
            await reject(.reservedHeaderNotAllowed(key), headers: [key: "value"])
            await reject(.reservedHeaderNotAllowed(key), ref: nil, headers: [key: "value"])
        }
        await reject(.reservedHeaderNotAllowed("X-Test"), headers: ["X-Test": "a\r\nb"])
        await reject(.reservedHeaderNotAllowed("Authorization"), headers: ["Content-Type": "a", "Authorization": "b"])
    }

    @Test("Only HTTPS endpoints with a host and no userinfo are accepted")
    func endpoints() async {
        await reject(.unsupportedURLScheme("http"), url: "http://example.com/ingest")
        await reject(.urlUserinfoNotAllowed, url: "https://user:pass@example.com/ingest")
        await reject(.urlUserinfoNotAllowed, url: "https://user@example.com/ingest")
        await reject(.missingOrInvalidURL, url: "https:///ingest")
        await reject(.missingOrInvalidURL, url: "example.com/ingest")
        await reject(.missingOrInvalidURL, url: nil)
    }
}
