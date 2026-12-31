import Foundation

public enum ExportErrorCode: Sendable, Equatable, Hashable, Codable {
    case credential
    case httpStatus(Int)
    case redirectNotAllowed
    case tls
    case offline
    case timeout
    case invalidRequest
    case serialization
    case exportFailed

    public var rawCode: String {
        switch self {
        case .credential: "E_CREDENTIAL"
        case let .httpStatus(status): (100 ... 599).contains(status) ? "E_HTTP_\(status)" : "E_HTTP_UNKNOWN"
        case .redirectNotAllowed: "E_REDIRECT_NOT_ALLOWED"
        case .tls: "E_TLS"
        case .offline: "E_OFFLINE"
        case .timeout: "E_TIMEOUT"
        case .invalidRequest: "E_INVALID_REQUEST"
        case .serialization: "E_SERIALIZATION"
        case .exportFailed: "E_EXPORT_FAILED"
        }
    }

    public var safeSummary: String {
        switch self {
        case .credential: "The export credential is missing or unavailable."
        case .httpStatus: "The destination returned an unexpected HTTP status."
        case .redirectNotAllowed: "The destination attempted a redirect."
        case .tls: "A secure connection could not be established."
        case .offline: "The network or destination is unreachable."
        case .timeout: "The request timed out."
        case .invalidRequest: "The export request is invalid."
        case .serialization: "The export data could not be encoded."
        case .exportFailed: "The export failed."
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawCode)
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if raw.hasPrefix("E_HTTP_"), let status = Int(raw.dropFirst(7)), Self.httpStatus(status).rawCode == raw {
            self = .httpStatus(status)
            return
        }
        let codes: [Self] = [
            .credential, .redirectNotAllowed, .tls, .offline, .timeout, .invalidRequest, .serialization, .exportFailed,
        ]
        self = codes.first { $0.rawCode == raw } ?? .exportFailed
    }
}

public enum ExportErrorSanitizer {
    public static func classify(_ error: any Error) -> ExportErrorCode {
        switch error {
        case let destination as RESTDestinationError:
            switch destination {
            case .missingCredential, .credentialUnavailable: return .credential
            case let .httpFailure(status): return .httpStatus(status)
            case .payloadAutomationMismatch, .missingOrInvalidURL, .unsupportedURLScheme, .urlUserinfoNotAllowed, .reservedHeaderNotAllowed:
                return .invalidRequest
            }
        case let transport as HTTPTransportError:
            switch transport {
            case .redirectNotAllowed: return .redirectNotAllowed
            case .invalidResponse: return .exportFailed
            }
        case is ExportSerializationError, is EncodingError:
            return .serialization
        case let network as URLError:
            return classifyNetwork(network.code)
        default:
            let network = error as NSError
            guard network.domain == NSURLErrorDomain else { return .exportFailed }
            return classifyNetwork(URLError.Code(rawValue: network.code))
        }
    }

    public static func sanitizedMessage(for error: any Error) -> String {
        classify(error).safeSummary
    }

    private static func classifyNetwork(_ code: URLError.Code) -> ExportErrorCode {
        switch code {
        case .timedOut:
            .timeout
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff:
            .offline
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
             .clientCertificateRequired, .appTransportSecurityRequiresSecureConnection:
            .tls
        case .badURL, .unsupportedURL:
            .invalidRequest
        case .httpTooManyRedirects, .redirectToNonExistentLocation:
            .redirectNotAllowed
        case .userAuthenticationRequired, .userCancelledAuthentication:
            .credential
        default:
            .exportFailed
        }
    }
}
