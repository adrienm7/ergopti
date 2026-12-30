// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedHTTPChosenNetworkTests.swift

// ==============================================================================
// MODULE: Managed HTTP Chosen Network Tests
// DESCRIPTION:
// What a transfer makes of a network that no server can play: an answer that
// comes twice, a proxy that wants a name and then leaves, a failure whose cause
// is a proxy. The reason told is what the user reads and what decides whether
// another route is tried.
// ==============================================================================

#if os(Linux)
import CFNetwork
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedHTTPChosenNetworkTests: XCTestCase {
	/// What the receiver was given.
	private final class Frames: @unchecked Sendable {
		var all: [(tag: UInt8, bytes: Data)] = []
		var refused: UInt8?
		func receive(_ frame: Data) -> Bool {
			all.append((frame[4], Data(frame.dropFirst(5))))
			return frame[4] != refused
		}
		func sizes(_ tag: UInt8) -> [Int] { all.filter { $0.tag == tag }.map(\.bytes.count) }
		var reason: String? {
			all.last { $0.tag == 67 }.flatMap { try? JSONSerialization.jsonObject(with: $0.bytes) as? [String: Any] }?["reason"] as? String
		}
	}
	private var frames = Frames()
	private let headers: UInt8 = 72, body: UInt8 = 68
	private let proxyDomain = kCFErrorDomainCFNetwork as String
	/// The code of a secure proxy that could not be reached.
	private let proxyUnreached = Int(CFNetworkErrors.cfErrorHTTPSProxyConnectionFailure.rawValue)

	/// The reason a transfer gives on a network that does what `play` says.
	private func reason(refusing tag: UInt8? = nil, _ play: @escaping (ChosenTransport) -> Void) -> String? {
		frames = Frames()
		frames.refused = tag
		let request = ManagedHTTPRequest(url: URL(string: "http://origin.example/a")!, method: "GET", headers: [],
			timeout: 20, idleTimeout: 15, direct: true)
		let status = ChosenTransport.during(play) {
			ManagedHTTPWorker.execute(request, maximumSelections: 3, settingsProvider: { nil }, environment: [:], output: frames.receive)
		}
		XCTAssertEqual(status == 0, frames.reason == "complete")
		return frames.reason
	}

	private func standardError(_ body: () -> Void) throws -> String {
		let file = NSTemporaryDirectory() + "http-chosen-" + UUID().uuidString
		let writing = Darwin.open(file, O_RDWR | O_CREAT | O_TRUNC, 0o600), saved = dup(STDERR_FILENO)
		defer { unlink(file) }
		dup2(writing, STDERR_FILENO)
		body()
		dup2(saved, STDERR_FILENO)
		Darwin.close(saved)
		Darwin.close(writing)
		return try String(contentsOfFile: file, encoding: .utf8)
	}

	// =============================
	// ===== 1.1) The settings =====
	// =============================

	/// Nothing kept from an earlier transfer is given to a server, and the route chosen is the only one.
	func testATransferKeepsNothingAndTakesItsRouteAlone() {
		var seen: URLSessionConfiguration?
		XCTAssertEqual(reason { network in
			seen = network.session?.configuration
			network.answer()
			network.finish()
		}, "complete")
		XCTAssertNotNil(seen)
		XCTAssertNil(seen?.httpCookieStorage)
		XCTAssertNil(seen?.urlCache)
		XCTAssertEqual(seen?.requestCachePolicy, .reloadIgnoringLocalCacheData)
		XCTAssertEqual(seen?.timeoutIntervalForRequest, 15)
		XCTAssertEqual(seen?.timeoutIntervalForResource ?? 0, 19, accuracy: 0.5, "one second before the watchdog")
		XCTAssertEqual(seen?.connectionProxyDictionary?[kCFNetworkProxiesHTTPEnable as String] as? Int, 0)
	}

	// ============================
	// ===== 1.2) The answers =====
	// ============================

	func testASecondAnswerIsRefusedEvenWhenTheTransferEndsWell() {
		XCTAssertEqual(reason { $0.answer(); $0.answer(); $0.finish() }, "protocol")
		XCTAssertEqual(frames.sizes(headers).count, 1)
	}

	func testTheFirstStatusOfHTTPIsPassedOnAndNoneUnderIt() {
		XCTAssertEqual(reason { $0.answer(100); $0.finish() }, "complete")
		XCTAssertEqual(reason { $0.answer(99); $0.finish() }, "protocol")
	}

	/// The first refusal is the one told, whatever happens to the network later.
	func testALaterFailureDoesNotHideARefusedAnswer() {
		XCTAssertEqual(reason(refusing: headers) { $0.answer(); $0.fail(NSURLErrorDomain, NSURLErrorTimedOut) }, "protocol")
		XCTAssertEqual(reason { $0.answer(600); $0.fail(NSURLErrorDomain, NSURLErrorTimedOut) }, "protocol")
	}

	func testAnAnswerTooLongForOneFrameIsNotPassedOn() {
		XCTAssertEqual(reason { $0.answer(200, ["X-Long": String(repeating: "a", count: 70_000)]); $0.finish() }, "protocol")
		XCTAssertEqual(frames.sizes(headers), [])
	}

	func testAnEndWithoutAnAnswerIsNoSuccess() {
		XCTAssertEqual(reason { $0.finish() }, "protocol")
	}

	/// A frame holds one byte less than its limit, for its tag.
	func testALongPieceIsCutIntoFullFrames() {
		XCTAssertEqual(reason { $0.answer(); $0.give(Data(count: 200_000)); $0.finish() }, "complete")
		XCTAssertEqual(frames.sizes(body), [65_535, 65_535, 65_535, 200_000 - 3 * 65_535])
	}

	/// Bytes that come before their answer stop the transfer at its source.
	func testBytesBeforeTheAnswerStopTheTransfer() {
		let stopped = ManagedLocked<Bool>(false), looked = DispatchSemaphore(value: 0)
		XCTAssertNotEqual(reason { network in
			network.give(Data(count: 3))
			let isStopped = network.isStopped()
			stopped.change { $0 = isStopped }
			looked.signal()
			if !isStopped { network.finish() }
		}, "complete")
		XCTAssertEqual(looked.wait(timeout: .now() + 15), .success)
		XCTAssertTrue(stopped.value)
		XCTAssertEqual(frames.sizes(body), [])
	}

	// =================================================
	// ===== 1.3) A failure, and who it comes from =====
	// =================================================

	private func cause(_ domain: String, _ code: Int, _ under: NSError? = nil) -> NSError {
		NSError(domain: domain, code: code, userInfo: under.map { [NSUnderlyingErrorKey: $0] } ?? [:])
	}
	/// The reason after a proxy asked for a name, or a server did, and the failure that followed.
	private func reason(askedByProxy: Bool, _ domain: String, _ code: Int, _ under: NSError? = nil) -> String? {
		reason { network in
			network.ask(NSURLAuthenticationMethodHTTPBasic, byProxy: askedByProxy)
			network.fail(domain, code, because: under)
		}
	}

	/// A company's proxy that wants a name is what the user must hear about.
	func testAProxyThatWantsANameIsTheReasonTold() {
		XCTAssertEqual(reason(askedByProxy: true, NSURLErrorDomain, NSURLErrorUserAuthenticationRequired), "proxy")
		XCTAssertEqual(reason(askedByProxy: true, proxyDomain, proxyUnreached), "proxy")
		XCTAssertEqual(reason(askedByProxy: true, NSURLErrorDomain, NSURLErrorNotConnectedToInternet, cause(proxyDomain, proxyUnreached)), "proxy")
	}

	func testAnotherFailureAfterAProxyAskedKeepsItsOwnReason() {
		XCTAssertEqual(reason(askedByProxy: true, NSURLErrorDomain, NSURLErrorNotConnectedToInternet), "offline")
		XCTAssertEqual(reason(askedByProxy: true, NSPOSIXErrorDomain, NSURLErrorUserAuthenticationRequired), "unavailable")
		XCTAssertEqual(reason(askedByProxy: true, NSURLErrorDomain, NSURLErrorTimedOut, cause(NSPOSIXErrorDomain, Int(ECONNRESET))), "deadline")
	}

	func testAServerThatWantsANameIsNoProxy() {
		XCTAssertEqual(reason(askedByProxy: false, NSURLErrorDomain, NSURLErrorUserAuthenticationRequired), "unavailable")
		XCTAssertEqual(reason(askedByProxy: false, proxyDomain, proxyUnreached), "connect")
	}

	/// The first known cause ends the search: a refused connection is not looked behind.
	func testARefusedConnectionEndsTheSearchOfACause() {
		let proxy = cause(proxyDomain, proxyUnreached)
		XCTAssertEqual(reason(askedByProxy: true, NSPOSIXErrorDomain, Int(ECONNREFUSED), proxy), "unavailable")
		XCTAssertEqual(reason(askedByProxy: true, NSPOSIXErrorDomain, Int(ECONNRESET), proxy), "proxy")
		XCTAssertEqual(reason(askedByProxy: true, NSURLErrorDomain, Int(ECONNREFUSED), proxy), "proxy")
	}

	// =============================
	// ===== 1.4) What is said =====
	// =============================

	func testARefusedCertificateIsExplainedInTheErrors() throws {
		let said = try standardError {
			XCTAssertEqual(reason { $0.fail(NSURLErrorDomain, NSURLErrorServerCertificateUntrusted) }, "certificate")
		}
		let line = try XCTUnwrap(said.split(separator: "\n").first { $0.hasPrefix("# native_http_tls_failure ") })
		XCTAssertTrue(line.contains("certificate_untrusted"), String(line))
		XCTAssertTrue(line.contains("native_default"), String(line))
	}

	func testAnotherFailureSaysNothingOfCertificates() throws {
		let said = try standardError { XCTAssertEqual(reason { $0.fail(NSURLErrorDomain, NSURLErrorTimedOut) }, "deadline") }
		XCTAssertFalse(said.contains("native_http_tls_failure"), said)
	}

	func testTheTrustOfAServerIsSaidToBeTheSystems() throws {
		func said(_ method: String) throws -> String {
			try standardError { _ = reason { $0.ask(method); $0.answer(); $0.finish() } }
		}
		XCTAssertTrue(try said(NSURLAuthenticationMethodServerTrust).contains("# native_http_trust_challenge mode=system\n"))
		XCTAssertFalse(try said(NSURLAuthenticationMethodHTTPBasic).contains("native_http_trust_challenge"))
	}

	// ===============================
	// ===== 1.5) Before sending =====
	// ===============================

	/// A lookup whose time is over to the very instant is not begun.
	func testALookupHasNoTimeLeftAtTheInstantOfItsEnd() {
		let request = ManagedHTTPRequest(url: URL(string: "http://origin.example/a")!, method: "GET", headers: [],
			timeout: 5, idleTimeout: 5, direct: false)
		for (hour, stage) in [(1_004.0, "native_lookup_deadline"), (1_003.75, "native_proxy_lookup")] {
			frames = Frames()
			let sent = SystemAnswer.during({ $0.pass { _ in hour } }) { _ in
				ManagedHTTPWorker.execute(request, maximumSelections: 3, started: 1_000, settingsProvider: { nil }, environment: [:],
					directFallback: false, output: frames.receive)
			}
			XCTAssertNotEqual(sent, 0)
			let words = frames.all.last.flatMap { try? JSONSerialization.jsonObject(with: $0.bytes) as? [String: Any] }
			XCTAssertEqual(words?["native_refusal_stage"] as? String, stage)
		}
	}

	func testARefusalTheReceiverDoesNotTakeEndsAsALostAnswer() {
		let request = ManagedHTTPRequest(url: URL(string: "http://origin.example/a")!, method: "GET", headers: [],
			timeout: 5, idleTimeout: 5, direct: true)
		func status(takes: Bool) -> Int32 {
			ManagedHTTPWorker.execute(request, maximumSelections: 0, settingsProvider: { nil }, environment: [:]) { _ in takes }
		}
		XCTAssertEqual(status(takes: true), 78)
		XCTAssertEqual(status(takes: false), 74)
	}

	/// A number that no computer holds is refused, as text or as the infinity some readers make of it.
	func testATimeWithoutEndIsNoTime() {
		func parsed(idle: String, total: String) -> ManagedHTTPRequest? {
			ManagedHTTPRequest.parse(Data(("{\"version\":1,\"url\":\"http://a.example/\",\"method\":\"GET\",\"headers\":[],"
				+ "\"timeout\":\(total),\"idle_timeout\":\(idle),\"direct\":true}").utf8))
		}
		XCTAssertNotNil(parsed(idle: "5", total: "9"))
		XCTAssertNil(parsed(idle: "1e999", total: "9"))
		XCTAssertNil(parsed(idle: "5", total: "1e999"))
	}

	func testACountOfAuthoritiesUnderZeroStopsTheProgram() {
		let failure = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
		XCTAssertFalse(SystemAnswer.stopsTheProgram { _ = managedHTTPTLSDiagnostic(failure, additionalAnchorCount: 0) })
		XCTAssertTrue(SystemAnswer.stopsTheProgram { _ = managedHTTPTLSDiagnostic(failure, additionalAnchorCount: -1) })
	}
}
#endif
