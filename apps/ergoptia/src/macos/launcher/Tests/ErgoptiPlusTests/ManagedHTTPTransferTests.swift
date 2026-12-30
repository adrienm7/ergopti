// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedHTTPTransferTests.swift

// ==============================================================================
// MODULE: Managed HTTP Transfer Tests
// DESCRIPTION:
// The frames a request produces: from a server on this computer through the
// system's network code, and without any network for the refusals that come
// before it. Also the word each network error is given.
// ==============================================================================

import CFNetwork
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class ManagedHTTPTransferTests: XCTestCase {
	/// The frames of one transfer: a tag, then its content.
	private final class Frames: @unchecked Sendable {
		var all: [(tag: UInt8, bytes: Data)] = []
		var accepts = true
		func receive(_ frame: Data) -> Bool {
			XCTAssertEqual(frame.prefix(4).reduce(0) { $0 << 8 | Int($1) }, frame.count - 4)
			all.append((frame[4], frame.dropFirst(5)))
			return accepts
		}
		func json(_ tag: UInt8) -> NSDictionary? {
			all.first { $0.tag == tag }.flatMap { try? JSONSerialization.jsonObject(with: $0.bytes) as? NSDictionary }
		}
		var body: Data { all.filter { $0.tag == 68 }.reduce(Data()) { $0 + $1.bytes } }
	}
	private var frames = Frames()

	private func request(_ url: URL, method: String = "GET", headers: [(String, String)] = [], timeout: TimeInterval? = 20,
						 idle: TimeInterval = 20, direct: Bool = true) -> ManagedHTTPRequest {
		ManagedHTTPRequest(url: url, method: method, headers: headers, timeout: timeout, idleTimeout: idle, direct: direct)
	}

	private func execute(_ request: ManagedHTTPRequest, maximum: Int = 3, elapsed: TimeInterval = 0,
						 environment: [String: String] = [:], fallback: Bool = true,
						 onFallback: (ManagedHTTPFailureStage) -> Void = { _ in }) -> Int32 {
		frames = Frames()
		return ManagedHTTPWorker.execute(request, maximumSelections: maximum,
			started: ProcessInfo.processInfo.systemUptime - elapsed, settingsProvider: { nil },
			environment: environment, directFallback: fallback, onDirectFallback: onFallback,
			output: frames.receive)
	}

	private func ending(_ reason: String, stage: String? = nil) -> NSDictionary {
		var fields: [String: Any] = ["version": 1, "success": reason == "complete", "reason": reason]
		fields["native_refusal_stage"] = stage
		return fields as NSDictionary
	}

	func testAnAnswerIsPassedOnWholeWithItsHeaders() throws {
		let body = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 / 3) })
		let server = try ManagedHTTPLocalServer { _ in
			ManagedHTTPLocalServer.response("206 Partial", headers: ["X-Mark: value"], body: body)
		}
		XCTAssertEqual(execute(request(server.url("/a?b=c"), headers: [("X-Sent", "one"), ("Accept-Encoding", "identity")])), 0)
		let headers = try XCTUnwrap(frames.json(72))
		XCTAssertEqual(headers["version"] as? Int, 1)
		XCTAssertEqual(headers["status"] as? Int, 206)
		XCTAssertTrue(try XCTUnwrap(headers["headers"] as? [[String]]).contains(["X-Mark", "value"]))
		XCTAssertEqual(frames.body, body)
		XCTAssertLessThan(frames.all.filter { $0.tag == 68 }.map(\.bytes.count).max() ?? 0, ManagedHTTPFrame.maximumPayload)
		XCTAssertEqual(frames.all.last?.tag, 67)
		XCTAssertEqual(frames.json(67), ending("complete"))
		XCTAssertEqual(server.requests.count, 1)
		XCTAssertTrue(server.requests[0].hasPrefix("GET /a?b=c HTTP/1.1\r\n"))
		XCTAssertTrue(server.requests[0].contains("X-Sent: one\r\n"))
	}

	/// The caller checks every address itself, so a redirect is an answer like another.
	func testARedirectIsReportedAndNeverFollowed() throws {
		let server = try ManagedHTTPLocalServer { _ in
			ManagedHTTPLocalServer.response("302 Found", headers: ["Location: /next"])
		}
		XCTAssertEqual(execute(request(server.url("/first"))), 0)
		XCTAssertEqual(frames.json(72)?["status"] as? Int, 302)
		XCTAssertEqual(server.requests.count, 1)
	}

	func testAnEncodedAnswerIsRefusedAndAnIdentityOneIsNot() throws {
		let server = try ManagedHTTPLocalServer { path in
			ManagedHTTPLocalServer.response("200 OK", headers: ["Content-Encoding: " + path.dropFirst()], body: Data("x".utf8))
		}
		XCTAssertEqual(execute(request(server.url("/Identity"))), 0)
		XCTAssertEqual(execute(request(server.url("/unknown"))), 74)
		XCTAssertEqual(frames.json(67), ending("content_encoding", stage: "native_session_terminal"))
		XCTAssertNil(frames.json(72))
	}

	func testAClosedServerIsAConnectionFailure() throws {
		var url: URL?
		do { url = try ManagedHTTPLocalServer { _ in Data() }.url("/a") }
		XCTAssertEqual(execute(request(try XCTUnwrap(url))), 74)
		XCTAssertEqual(frames.json(67), ending("connect", stage: "native_session_terminal"))
	}

	func testAReaderThatStopsEndsTheTransfer() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", body: Data("x".utf8)) }
		let stopped = Frames()
		stopped.accepts = false
		XCTAssertEqual(ManagedHTTPWorker.execute(request(server.url("/a")), maximumSelections: 1, environment: [:],
			output: stopped.receive), 74)
		XCTAssertEqual(stopped.body, Data())
	}

	// MARK: - Refusals before any network

	func testEachRefusalNamesItsStage() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK") }
		let url = server.url("/a")
		let cases: [(Int32, String, String, () -> Int32)] = [
			(74, "certificate", "native_certificate_load",
				{ self.execute(self.request(url), environment: ["SSL_CERT_FILE": "/absent"]) }),
			(78, "unavailable", "native_selection_bound", { self.execute(self.request(url), maximum: 0) }),
			(75, "deadline", "native_dispatch_deadline", { self.execute(self.request(url), elapsed: 19) }),
			(75, "deadline", "native_lookup_deadline", { self.execute(self.request(url, direct: false), elapsed: 19) }),
			(78, "unavailable", "native_proxy_lookup", { self.execute(self.request(url, direct: false), fallback: false) }),
		]
		for (status, reason, stage, run) in cases {
			XCTAssertEqual(run(), status, stage)
			XCTAssertEqual(frames.json(67), ending(reason, stage: stage))
			XCTAssertEqual(frames.all.count, 1)
		}
		XCTAssertEqual(server.requests.count, 0)
	}

	func testUnreadableProxySettingsGoDirectOnlyWhenAllowed() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK") }
		var stages: [ManagedHTTPFailureStage] = []
		XCTAssertEqual(execute(request(server.url("/a"), direct: false), onFallback: { stages.append($0) }), 0)
		XCTAssertEqual(stages, [.proxyLookup])
		XCTAssertEqual(execute(request(server.url("/a"), direct: false), fallback: false), 78)
		XCTAssertEqual(frames.json(67), ending("unavailable", stage: "native_proxy_lookup"))
		XCTAssertEqual(server.requests.count, 1)
	}

	// MARK: - Requests and error words

	func testEachFieldOfARequestKeepsItsLimits() throws {
		let fields: [String: Any] = ["version": 1, "url": "http://a.example/", "method": "HEAD", "headers": [["X-A", "b"]],
			"timeout": 0.5, "idle_timeout": 0.5, "direct": true]
		let bytes = { (changes: [String: Any]) in try JSONSerialization.data(withJSONObject: fields.merging(changes) { $1 }) }
		let parse = { (changes: [String: Any]) in ManagedHTTPRequest.parse(try bytes(changes)) }
		let parsed = try XCTUnwrap(parse([:]))
		XCTAssertEqual(parsed.headers.map { [$0.0, $0.1] }, [["X-A", "b"]])
		XCTAssertEqual([parsed.timeout, parsed.idleTimeout], [0.5, 0.5])
		XCTAssertTrue(parsed.direct)
		let many = { (count: Int) in (0..<count).map { ["h\($0)", ""] } }
		for changes in [["headers": many(128)], ["headers": [["09AZaz!#$%&'*+-.^_`|~", " ~"]]], ["direct": false]] as [[String: Any]] {
			XCTAssertNotNil(try parse(changes), "\(changes)")
		}
		for changes in [["extra": 1], ["headers": many(129)], ["headers": [["a"]]], ["headers": [["", "b"]]], ["headers": [["a", "\u{1F}"]]],
						["headers": [["a", "\u{7F}"]]], ["timeout": true], ["timeout": 0], ["url": "ftp://a.example/"], ["url": "http:///a"],
						["url": "http://a.example/\0"], ["url": "http://u@a.example/"]] as [[String: Any]] {
			XCTAssertNil(try parse(changes), "\(changes)")
		}
		for name in ["/", ":", "@", "[", "{", "}", " ", "é"] { XCTAssertNil(try parse(["headers": [[name, "b"]]]), name) }
		let size = try bytes([:]).count
		XCTAssertNotNil(ManagedHTTPRequest.parse(Data(repeating: 32, count: 65_536 - size) + (try bytes([:]))))
		XCTAssertNil(ManagedHTTPRequest.parse(Data(repeating: 32, count: 65_537 - size) + (try bytes([:]))))
	}

	func testEveryNetworkErrorHasItsWord() {
		let words: [(String, [Int])] = [
			("deadline", [NSURLErrorTimedOut]), ("cancelled", [NSURLErrorCancelled]), ("connect", [NSURLErrorCannotConnectToHost]),
			("offline", [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed]),
			("certificate", [NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
				NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid, NSURLErrorSecureConnectionFailed,
				NSURLErrorClientCertificateRejected, NSURLErrorClientCertificateRequired]),
			("unavailable", [NSURLErrorUserAuthenticationRequired, NSURLErrorBadURL]),
		]
		for (word, codes) in words {
			for code in codes { XCTAssertEqual(managedHTTPFailure(NSError(domain: NSURLErrorDomain, code: code)), word, "\(code)") }
		}
		XCTAssertEqual(managedHTTPFailure(NSError(domain: NSPOSIXErrorDomain, code: NSURLErrorTimedOut)), "unavailable")
	}

	func testATerminalNamesOnlyTheReasonsItsStageAllows() {
		let session = ManagedHTTPFailureStage.sessionTerminal
		for reason in ["deadline", "cancelled", "offline", "certificate", "proxy", "connect", "unavailable", "protocol", "content_encoding"] {
			XCTAssertTrue(session.permits(reason: reason), reason)
		}
		for stage in ManagedHTTPFailureStage.allCases { XCTAssertFalse(stage.permits(reason: "complete"), stage.rawValue) }
		XCTAssertTrue(ManagedHTTPWorker.handles(arguments: ["launcher", "--managed-http-worker"]))
		XCTAssertFalse(ManagedHTTPWorker.handles(arguments: ["launcher", "--other", "--managed-http-worker"]))
	}

	func testAFrameSpellsItsLengthOnFourBytes() {
		for (size, prefix) in [(0, [0, 0, 0, 1]), (255, [0, 0, 1, 0]), (65_534, [0, 0, 255, 255]), (65_535, [0, 1, 0, 0])] as [(Int, [UInt8])] {
			XCTAssertEqual(ManagedHTTPFrame.encode(tag: 9, bytes: Data(count: size)).map { Array($0.prefix(5)) }, prefix + [9])
		}
	}
}
