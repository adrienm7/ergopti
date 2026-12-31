// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedHTTPAnswerEdgeTests.swift

// ==============================================================================
// MODULE: Managed HTTP Answer Edge Tests
// DESCRIPTION:
// Answers at the limits of what a transfer passes on, a receiver that refuses
// one frame, a time already spent before a lookup, and a role called with a
// wait or a budget that is not a time.
// ==============================================================================

import CFNetwork
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedHTTPAnswerEdgeTests: XCTestCase {
	/// The frames of one transfer; `refused` names the one tag the receiver refuses, once.
	private final class Frames: @unchecked Sendable {
		var all: [(tag: UInt8, bytes: Data)] = []
		var refused: UInt8?
		func receive(_ frame: Data) -> Bool {
			all.append((frame[4], Data(frame.dropFirst(5))))
			guard frame[4] == refused else { return true }
			refused = nil
			return false
		}
		var reason: String? {
			all.last { $0.tag == 67 }.flatMap { try? JSONSerialization.jsonObject(with: $0.bytes) as? [String: Any] }?["reason"] as? String
		}
		func count(_ tag: UInt8) -> Int { all.filter { $0.tag == tag }.count }
	}
	private var frames = Frames()
	private let headers: UInt8 = 72, body: UInt8 = 68

	@discardableResult
	private func execute(_ url: URL, refusing tag: UInt8? = nil) -> Int32 {
		frames = Frames()
		frames.refused = tag
		let request = ManagedHTTPRequest(url: url, method: "GET", headers: [], timeout: 20, idleTimeout: 20, direct: true)
		return ManagedHTTPWorker.execute(request, maximumSelections: 3, settingsProvider: { nil }, environment: [:], output: frames.receive)
	}

	private func capturedStandardError(_ body: () -> Void) throws -> String {
		let file = NSTemporaryDirectory() + "http-answers-" + UUID().uuidString
		let writing = Darwin.open(file, O_RDWR | O_CREAT | O_TRUNC, 0o600), saved = dup(STDERR_FILENO)
		defer { unlink(file) }
		dup2(writing, STDERR_FILENO)
		body()
		dup2(saved, STDERR_FILENO)
		Darwin.close(saved)
		Darwin.close(writing)
		return try String(contentsOfFile: file, encoding: .utf8)
	}

	// MARK: - Answers

	func testTheLastStatusOfHTTPIsPassedOnAndNoneAboveIt() throws {
		let server = try ManagedHTTPLocalServer { ManagedHTTPLocalServer.response("\($0.dropFirst()) Word") }
		XCTAssertEqual(execute(server.url("/599")), 0)
		XCTAssertEqual(frames.count(headers), 1)
		XCTAssertEqual(execute(server.url("/600")), 74)
		XCTAssertEqual(frames.count(headers), 0)
		XCTAssertEqual(frames.reason, "protocol")
	}

	func testHeadersTheReceiverRefusesAreAProtocolFailure() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK") }
		XCTAssertEqual(execute(server.url("/a"), refusing: headers), 74)
		XCTAssertEqual(frames.reason, "protocol")
	}

	/// The receiver has a hole after a refused piece: no later piece may follow it.
	func testNoPieceFollowsTheOneTheReceiverRefused() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", body: Data(count: 2_000_000)) }
		XCTAssertEqual(execute(server.url("/a"), refusing: body), 74)
		XCTAssertEqual(frames.count(body), 1)
		XCTAssertEqual(frames.reason, "protocol")
	}

	/// A refused answer is left at once, whatever its server still means to send. Its encoding is one that Apple does
	/// not know either: it would fail on its own to undo a known one. Its kind is said and its start is not tiny: Apple
	/// keeps an answer back as long as it guesses the kind.
	func testARefusedAnswerIsNotWaitedFor() throws {
		let start = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Encoding: unheard-of\r\nContent-Length: 9000\r\n\r\n"
			+ String(repeating: "s", count: 4096)
		let server = try RawAnswerServer(Data(start.utf8), staysOpen: true)
		let started = ProcessInfo.processInfo.systemUptime
		XCTAssertEqual(execute(server.url("http")), 74)
		XCTAssertEqual(frames.reason, "content_encoding")
		XCTAssertEqual(frames.count(body), 0)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 10, "its wait is twenty seconds")
	}

	/// Its kind is said and its first piece is not tiny: Apple keeps the first bytes back as long as it guesses the kind.
	func testATransferWhosePieceIsRefusedIsNotWaitedFor() throws {
		let start = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 900000\r\n\r\n" + String(repeating: "s", count: 4096)
		let server = try RawAnswerServer(Data(start.utf8), staysOpen: true)
		let started = ProcessInfo.processInfo.systemUptime
		XCTAssertEqual(execute(server.url("http"), refusing: body), 74)
		XCTAssertEqual(frames.reason, "protocol")
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 10, "its wait is twenty seconds")
	}

	#if DEBUG
	/// Words in clear are no TLS server's: the handshake is refused before any certificate.
	func testARefusedHandshakeIsExplainedForTheFieldReport() throws {
		let server = try RawAnswerServer(Data("HTTP/1.1 400 Clear\r\n\r\n".utf8))
		let refused = try capturedStandardError { self.execute(server.url("https")) }
		XCTAssertEqual(frames.reason, "certificate")
		XCTAssertTrue(refused.contains("# native_http_tls_failure {"), refused)
	}

	func testAnUnreachableServerIsNotExplainedAsARefusedCertificate() throws {
		let absent = try XCTUnwrap(URL(string: "http://127.0.0.1:1/a"))
		let unreachable = try capturedStandardError { self.execute(absent) }
		XCTAssertEqual(frames.reason, "connect")
		XCTAssertFalse(unreachable.contains("native_http_tls_failure"), unreachable)
	}

	/// Small numbers share one kind on some systems, so each value here is too large for the kind before its own.
	func testAStreamCodeOfAnyWidthIsKept() {
		let values: [NSNumber] = [NSNumber(value: Int8.min), NSNumber(value: UInt8.max), NSNumber(value: Int16.min),
			NSNumber(value: UInt16.max), NSNumber(value: Int32.min), NSNumber(value: Int64(Int32.max))]
		for value in values {
			let error = NSError(domain: NSURLErrorDomain, code: -1,
				userInfo: ["_kCFStreamErrorDomainKey": value, "_kCFStreamErrorCodeKey": value])
			XCTAssertEqual(managedHTTPNativeErrorFacts(error).first?.hasSuffix("stream_domain=\(value) stream_code=\(value)"), true,
				String(cString: value.objCType))
		}
	}

	/// A whole number no 32-bit code can hold is no code, whatever its last bits say.
	func testAStreamCodeTooLargeIsNotKept() {
		let error = NSError(domain: NSURLErrorDomain, code: -1,
			userInfo: ["_kCFStreamErrorDomainKey": NSNumber(value: UInt64.max), "_kCFStreamErrorCodeKey": NSNumber(value: 1)])
		XCTAssertEqual(managedHTTPNativeErrorFacts(error).first?.hasSuffix("stream_domain=none stream_code=none"), true)
	}
	#endif

	func testTheExplanationOfAnErrorSaysItsVersionAndItsAuthorities() {
		let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted)
		for (count, mode) in [(0, "native_default"), (2, "added_anchors")] {
			let said = managedHTTPTLSDiagnostic(error, additionalAnchorCount: count)
			XCTAssertEqual(said["version"] as? Int, 1)
			XCTAssertEqual(said["trust_mode"] as? String, mode)
			XCTAssertEqual(said["additional_anchor_count"] as? Int, count)
		}
	}

	/// A list that ends by a separator names an empty folder: refused as an authority, not as a missing file.
	func testAnEmptyFolderNameIsARefusedAuthority() throws {
		let folder = NSTemporaryDirectory() + "authorities-" + UUID().uuidString
		XCTAssertEqual(mkdir(folder, 0o700), 0)
		defer { rmdir(folder) }
		XCTAssertThrowsError(try ManagedCertificateAuthorities.load(environment: ["SSL_CERT_DIR": folder + ":"])) {
			XCTAssertTrue($0 is ManagedCertificateAuthorities.Refusal, "\($0)")
		}
	}

	// MARK: - The route

	/// The first character after the space is an ordinary one in a relay's name.
	func testARelayMayHoldTheFirstOrdinaryCharacter() {
		let route: [String: Any] = [kCFProxyTypeKey as String: kCFProxyTypeHTTP as String,
			kCFProxyHostNameKey as String: "relay!corp", kCFProxyPortNumberKey as String: NSNumber(value: 8080)]
		XCTAssertEqual(ManagedProxyLookup.dictionary(route: route)?[kCFNetworkProxiesHTTPProxy as String] as? String, "relay!corp")
	}

	func testALookupWhoseTimeIsOverAsksNothing() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", body: Data("x".utf8)) }
		let target = try XCTUnwrap(URL(string: "http://origin.example/")), past = ProcessInfo.processInfo.systemUptime - 1
		var asked = 0
		func stage(_ result: Result<[[String: Any]], ManagedLookupFailure>) -> ManagedHTTPFailureStage? {
			if case .failure(let failure) = result { return failure.stage }
			return nil
		}
		XCTAssertEqual(stage(ManagedProxyLookup.discoverStaged(url: target, deadline: past, maximumSelections: 3, metadataProvider: {
			asked += 1
			return ManagedWPADMetadata(dhcpOption: nil, searchDomains: [])
		})), .proxyBudget)
		XCTAssertEqual(asked, 0)
		XCTAssertEqual(stage(ManagedProxyLookup.evaluateStaged(url: target, pacURL: server.url("/proxy.pac"), script: nil, deadline: past)), .proxyBudget)
		XCTAssertEqual(server.requests.count, 0)
	}

	/// Beside a time this long the clock stands still: nothing is left of it, and nothing is sent.
	func testATransferWithNoTimeLeftSendsNothing() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK") }, budget = 1e300
		frames = Frames()
		let request = ManagedHTTPRequest(url: server.url("/a"), method: "GET", headers: [], timeout: budget, idleTimeout: 20, direct: true)
		XCTAssertEqual(ManagedHTTPWorker.execute(request, maximumSelections: 3, started: -budget, settingsProvider: { nil }, environment: [:],
			output: frames.receive), 75)
		XCTAssertEqual(frames.reason, "deadline")
		XCTAssertEqual(server.requests.count, 0)
	}

	// MARK: - The role's call

	/// The words of the call are judged before the input is read: a folder in its place would be a failure.
	func testAWaitOrABudgetThatIsNoTimeIsRefusedBeforeTheRequestIsRead() {
		let unreadable = Darwin.open(NSTemporaryDirectory(), O_RDONLY), saved = dup(STDIN_FILENO)
		dup2(unreadable, STDIN_FILENO)
		Darwin.close(unreadable)
		let calls = [("0", "none"), ("-1", "none"), ("inf", "none"), ("5", "0"), ("5", "-1"), ("5", "inf")]
		let answers = calls.map { ManagedHTTPWorker.run(arguments: ["launcher", ManagedHTTPWorker.flag, $0.0, $0.1]) }
		let short = [("0.5", "none"), ("5", "0.5")].map { ManagedHTTPWorker.run(arguments: ["launcher", ManagedHTTPWorker.flag, $0.0, $0.1]) }
		dup2(saved, STDIN_FILENO)
		Darwin.close(saved)
		XCTAssertEqual(short, [74, 74], "half a second is a time, so the input was read")
		XCTAssertEqual(answers, calls.map { _ in 64 })
	}
}
