// The request parser's limits, and one round trip over a real socket on
// this machine (the VerifNer side is still the fake).
@testable import ExampleServer
import Foundation
import XCTest

final class HTTPTests: XCTestCase {
    func parse(_ text: String) -> RequestParser.Outcome {
        var p = RequestParser()
        return p.feed(Data(text.utf8))
    }

    func testARequestInPieces() throws {
        var p = RequestParser()
        guard case .more = p.feed(Data("POST /api/session?x=1&y=a%20b HTTP/1.1\r\nHost: localhost\r\nContent-Length: 14\r\nX-Thing:  v \r\n".utf8)) else {
            return XCTFail("complete too soon")
        }
        guard case .more = p.feed(Data("\r\n{\"scenario\"".utf8)) else { return XCTFail("complete too soon") }
        guard case let .request(r) = p.feed(Data(":1}".utf8)) else { return XCTFail("not complete") }
        XCTAssertEqual(r.method, "POST")
        XCTAssertEqual(r.path, "/api/session")
        XCTAssertEqual(r.query, ["x": "1", "y": "a b"])
        XCTAssertEqual(r.headers["x-thing"], "v")
        XCTAssertEqual(String(decoding: r.body, as: UTF8.self), #"{"scenario":1}"#)
    }

    func testABodyLargerThanTheLimitIsRefusedBeforeItIsRead() {
        guard case .refuse(413) = parse("POST / HTTP/1.1\r\nContent-Length: \(maxBodyBytes + 1)\r\n\r\n") else {
            return XCTFail("not refused")
        }
    }

    func testHeadersLargerThanTheLimitAreRefused() {
        let long = String(repeating: "a", count: maxHeaderBytes + 1)
        guard case .refuse(431) = parse("GET / HTTP/1.1\r\nX: \(long)") else { return XCTFail("not refused") }
    }

    func testChunkedBodiesAreRefused() {
        guard case .refuse(411) = parse("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n") else {
            return XCTFail("not refused")
        }
    }

    func testMalformedRequestsAreRefused() {
        for text in ["GARBAGE\r\n\r\n", "GET nopath HTTP/1.1\r\n\r\n", "GET / HTTP/1.1\r\nno colon\r\n\r\n",
                     "POST / HTTP/1.1\r\nContent-Length: -1\r\n\r\n"] {
            guard case .refuse(400) = parse(text) else { return XCTFail(text) }
        }
    }

    func testAnAnswerIsJsonAndNeverCached() {
        let text = String(decoding: HTTPResponse.json(200, ["ok": true]).serialized(), as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("HTTP/1.1 200 OK\r\n"))
        XCTAssertTrue(text.contains("Content-Type: application/json; charset=utf-8\r\n"))
        XCTAssertTrue(text.contains("Cache-Control: no-store\r\n"))
        XCTAssertTrue(text.hasSuffix("\r\n\r\n{\"ok\":true}"))
    }

    func testOverASocket() async throws {
        let up = FakeUpstream(["POST /v1/sessions": .success(session)])
        let server = DemoServer(config: .init(api: "https://api.example"), upstream: up)
        let listener = try Listener(server: server, port: 0, host: "127.0.0.1")
        let port = try await listener.start()
        defer { listener.stop() }

        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/api/session")!)
        req.httpMethod = "POST"
        req.httpBody = Data("{}".utf8)
        let (data, res) = try await URLSession.shared.data(for: req)
        XCTAssertEqual((res as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(JSON.parse(data)?["clientToken"], "vn_ct_example")

        let (_, missing) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/nothing")!)
        XCTAssertEqual((missing as? HTTPURLResponse)?.statusCode, 404)
    }
}
