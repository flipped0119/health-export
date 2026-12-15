import Foundation

public enum RESTDestinationError: Error, Sendable, Equatable {
    case missingOrInvalidURL
    case unsupportedURLScheme(String)
    case httpFailure(statusCode: Int)
}

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionHTTPTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, httpResponse)
    }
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
        transport: any HTTPTransport = URLSessionHTTPTransport(),
        credentials: any CredentialProvider = NoopCredentialProvider(),
        extraHeaders: [String: String] = [:],
        timeoutInterval: TimeInterval = 30
    ) {
        self.transport = transport
        self.credentials = credentials
        self.extraHeaders = extraHeaders
        self.timeoutInterval = timeoutInterval
    }

    public func send(
        _ serialized: SerializedExport,
        for automation: ExportAutomation
    ) async throws {
        guard
            let rawURL = automation.endpointURL,
            let url = URL(string: rawURL),
            let scheme = url.scheme?.lowercased(),
            url.host != nil
        else {
            throw RESTDestinationError.missingOrInvalidURL
        }
        guard scheme == "https" || scheme == "http" else {
            throw RESTDestinationError.unsupportedURLScheme(scheme)
        }

        var request = URLRequest(url: url, timeoutInterval: timeoutInterval)
        request.httpMethod = "POST"
        request.httpBody = serialized.data
        request.setValue(serialized.contentType, forHTTPHeaderField: "Content-Type")
        for (key, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let ref = automation.credentialRef,
           let token = try await credentials.bearerToken(for: ref),
           !token.isEmpty
        {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (_, response) = try await transport.send(request)
        guard (200 ..< 300).contains(response.statusCode) else {
            throw RESTDestinationError.httpFailure(statusCode: response.statusCode)
        }
    }
}
