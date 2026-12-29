import Foundation
@testable import HealthExportCore
import Testing

@Suite("Export failure persistence")
struct ExportErrorTests {
    @Test("Legacy run records decode without counters or error codes")
    func legacyResult() throws {
        let json = """
        {"automationID":"\(UUID().uuidString)","startedAt":0,"finishedAt":1,"status":"failed","errorMessage":"Failed"}
        """
        let result = try JSONDecoder().decode(ExportRunResult.self, from: Data(json.utf8))
        #expect(result.errorCode == nil)
        #expect(result.errorMessage == "Failed")
        #expect(result.status == .failed)
        #expect(result.metricPointCount == 0)
        #expect(result.workoutCount == 0)
        #expect(result.bytesSent == 0)
    }

    @Test("Codes round-trip as strings and unknown values degrade safely")
    func codes() throws {
        let codes: [ExportErrorCode] = [
            .credential, .httpStatus(100), .httpStatus(599), .redirectNotAllowed, .tls, .offline, .timeout,
            .invalidRequest, .serialization, .exportFailed,
        ]
        for code in codes {
            let data = try JSONEncoder().encode(code)
            #expect(try JSONDecoder().decode(String.self, from: data) == code.rawCode)
            #expect(try JSONDecoder().decode(ExportErrorCode.self, from: data) == code)
        }
        #expect(ExportErrorCode.httpStatus(600).rawCode == "E_HTTP_UNKNOWN")
        for raw in ["E_FUTURE", "E_HTTP_099", "E_HTTP_600", "E_HTTP_UNKNOWN"] {
            let data = try JSONEncoder().encode(raw)
            #expect(try JSONDecoder().decode(ExportErrorCode.self, from: data) == .exportFailed)
        }
    }

    @Test("Classification only uses typed failures and network codes")
    func classification() {
        let samples: [(any Error, ExportErrorCode)] = [
            (RESTDestinationError.missingCredential, .credential),
            (RESTDestinationError.credentialUnavailable, .credential),
            (RESTDestinationError.httpFailure(statusCode: 503), .httpStatus(503)),
            (RESTDestinationError.urlUserinfoNotAllowed, .invalidRequest),
            (RESTDestinationError.payloadAutomationMismatch, .invalidRequest),
            (HTTPTransportError.redirectNotAllowed(statusCode: 302), .redirectNotAllowed),
            (HTTPTransportError.invalidResponse, .exportFailed),
            (ExportSerializationError.encodingFailed, .serialization),
            (EncodingError.invalidValue(0, .init(codingPath: [], debugDescription: "private")), .serialization),
            (URLError(.serverCertificateUntrusted), .tls),
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet), .offline),
            (NSError(domain: "Other", code: NSURLErrorTimedOut), .exportFailed),
        ]
        for (error, expected) in samples {
            #expect(ExportErrorSanitizer.classify(error) == expected)
            #expect(ExportErrorSanitizer.sanitizedMessage(for: error) == expected.safeSummary)
        }
    }
}
