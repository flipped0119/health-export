import Foundation
@testable import HealthExportCore
import Testing

private final class RedirectProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with _: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, url.host == "example.com" else {
            Issue.record("Transport followed the redirect")
            client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
            return
        }
        let location = "https://redirected.example.com/leak"
        guard let target = URL(string: location), let response = HTTPURLResponse(
            url: url,
            statusCode: 302,
            httpVersion: "HTTP/1.1",
            headerFields: ["Location": location]
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        if url.path == "/redirect" {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
        }
        // Supply the original response body when the delegate declines the redirect.
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Controlled HTTP transport")
struct HTTPTransportTests {
    @Test("Redirect callbacks and direct 302 responses never reach another host", arguments: ["redirect", "status"])
    func blocksRedirects(path: String) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RedirectProtocol.self]
        configuration.timeoutIntervalForRequest = 3
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let transport = URLSessionHTTPTransport(session: session)
        let url = try #require(URL(string: "https://example.com/\(path)"))
        await #expect(throws: HTTPTransportError.redirectNotAllowed(statusCode: 302)) {
            _ = try await transport.send(URLRequest(url: url))
        }
    }

    @Test("Default transport has no persistent state")
    func defaultPolicy() {
        let configuration = URLSessionHTTPTransport.makeDefault().configuration
        #expect(configuration.httpCookieStorage == nil)
        #expect(!configuration.httpShouldSetCookies)
        #expect(configuration.urlCredentialStorage == nil)
        #expect(configuration.urlCache == nil)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalAndRemoteCacheData)
        #expect(configuration.timeoutIntervalForRequest == 30)
        #expect(URLSessionHTTPTransport.makeDefault(timeoutInterval: 7).configuration.timeoutIntervalForRequest == 7)
    }
}
