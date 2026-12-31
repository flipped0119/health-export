import Foundation

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public enum HTTPTransportError: Error, Sendable, Equatable {
    case redirectNotAllowed(statusCode: Int)
    case invalidResponse
}

public struct URLSessionHTTPTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession) {
        self.session = session
    }

    public static func makeDefault(timeoutInterval: TimeInterval = 30) -> URLSessionHTTPTransport {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.timeoutIntervalForRequest = timeoutInterval
        return URLSessionHTTPTransport(session: URLSession(configuration: configuration))
    }

    /// URLSession returns a snapshot, so callers cannot change the live session's policy.
    var configuration: URLSessionConfiguration { session.configuration }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let delegate = RedirectBlocker()
        let (data, response) = try await session.data(for: request, delegate: delegate)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw HTTPTransportError.invalidResponse
        }
        if delegate.rejected || (300 ..< 400).contains(httpResponse.statusCode) {
            throw HTTPTransportError.redirectNotAllowed(statusCode: httpResponse.statusCode)
        }
        return (data, httpResponse)
    }
}

private final class RedirectBlocker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var didReject = false

    var rejected: Bool { lock.withLock { didReject } }

    func urlSession(
        _: URLSession,
        task _: URLSessionTask,
        willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        lock.withLock { didReject = true }
        completionHandler(nil)
    }
}
