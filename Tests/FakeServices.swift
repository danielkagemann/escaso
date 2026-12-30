import Foundation

/// Beantwortet alle Webabfragen der Tests selbst, damit keine den Mac verlässt. Ohne hinterlegte Antwort meldet der Dienst einen Fehler.
final class FakeServices: URLProtocol {
    /// Antwort je Dienst; der Schlüssel ist ein Teil der Adresse.
    @MainActor static var replies: [String: String] = [:]
    @MainActor static var requests: [String] = []

    @MainActor static func start() {
        URLProtocol.registerClass(FakeServices.self)
        replies = [:]
        requests = []
    }

    @MainActor static func count(_ service: String) -> Int { requests.filter { $0.contains(service) }.count }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let reply = DispatchQueue.main.sync {
            Self.requests.append(url.absoluteString)
            return Self.replies.first { url.absoluteString.contains($0.key) }?.value
        }
        let response = HTTPURLResponse(url: url, statusCode: reply == nil ? 503 : 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((reply ?? "").utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// Wartet, bis die Bedingung stimmt, höchstens fünf Sekunden.
@MainActor func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    return condition()
}
