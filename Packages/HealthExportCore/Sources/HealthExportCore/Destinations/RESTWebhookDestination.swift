import Foundation

public enum RESTDestinationError: Error, Sendable, Equatable {
    case payloadAutomationMismatch
    case missingOrInvalidURL
    case unsupportedURLScheme(String)
    case urlUserinfoNotAllowed
    case reservedHeaderNotAllowed(String)
    case missingCredential
    case credentialUnavailable
    case httpFailure(statusCode: Int)
}

public protocol CredentialProvider: Sendable {
    func bearerToken(for ref: String) async throws -> String?
}

public struct NoopCredentialProvider: CredentialProvider {
    public init() {}
    public func bearerToken(for _: String) async throws -> String? { nil }
}

public struct RESTWebhookDestination: ExportDestination {
    private let transport: any HTTPTransport
    private let credentials: any CredentialProvider
    private let extraHeaders: [String: String]
    private let timeoutInterval: TimeInterval

    public init(
        transport: any HTTPTransport = URLSessionHTTPTransport.makeDefault(),
        credentials: any CredentialProvider = NoopCredentialProvider(),
        extraHeaders: [String: String] = [:],
        timeoutInterval: TimeInterval = 30
    ) {
        self.transport = transport
        self.credentials = credentials
        self.extraHeaders = extraHeaders
        self.timeoutInterval = timeoutInterval
    }

    public func send(_ payload: PreparedDeliveryPayload, for automation: ExportAutomation) async throws {
        guard payload.matches(automation) else {
            throw RESTDestinationError.payloadAutomationMismatch
        }
        let url = try validatedURL(automation.endpointURL)
        var request = URLRequest(url: url, timeoutInterval: timeoutInterval)
        request.httpMethod = "POST"
        request.httpBody = payload.serialized.data
        request.setValue(payload.serialized.contentType, forHTTPHeaderField: "Content-Type")
        for key in extraHeaders.keys.sorted() {
            let normalized = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard
                !normalized.isEmpty,
                !["authorization", "content-type", "idempotency-key"].contains(normalized),
                key.rangeOfCharacter(from: .newlines) == nil,
                let value = extraHeaders[key],
                value.rangeOfCharacter(from: .newlines) == nil
            else {
                throw RESTDestinationError.reservedHeaderNotAllowed(key)
            }
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let ref = automation.credentialRef {
            let token = try await validatedToken(for: ref)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (_, response) = try await transport.send(request)
        guard (200 ..< 300).contains(response.statusCode) else {
            throw RESTDestinationError.httpFailure(statusCode: response.statusCode)
        }
    }

    private func validatedURL(_ rawURL: String?) throws -> URL {
        guard
            let rawURL,
            let url = URL(string: rawURL),
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let scheme = url.scheme?.lowercased()
        else {
            throw RESTDestinationError.missingOrInvalidURL
        }
        guard scheme == "https" else {
            throw RESTDestinationError.unsupportedURLScheme(scheme)
        }
        guard
            url.user == nil, url.password == nil,
            components.percentEncodedUser == nil, components.percentEncodedPassword == nil
        else {
            throw RESTDestinationError.urlUserinfoNotAllowed
        }
        guard let host = url.host, !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RESTDestinationError.missingOrInvalidURL
        }
        return url
    }

    private func validatedToken(for ref: String) async throws -> String {
        guard !ref.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RESTDestinationError.missingCredential
        }
        let token: String?
        do {
            token = try await credentials.bearerToken(for: ref)
        } catch {
            throw RESTDestinationError.credentialUnavailable
        }
        guard
            let token,
            !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            token.rangeOfCharacter(from: .newlines) == nil
        else {
            throw RESTDestinationError.missingCredential
        }
        return token
    }
}
