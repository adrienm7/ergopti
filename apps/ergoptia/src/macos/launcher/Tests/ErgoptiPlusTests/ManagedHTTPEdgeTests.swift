// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedHTTPEdgeTests.swift

// ==============================================================================
// MODULE: Managed HTTP Edge Tests
// DESCRIPTION:
// What a transfer does while a configuration is still being read, how its own
// times and method reach the server, what it writes for the field report, and
// which facts of a refused connection are kept.
// ==============================================================================

import CFNetwork
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedHTTPEdgeTests: XCTestCase {
	private final class Frames: @unchecked Sendable {
		var all: [(tag: UInt8, bytes: Data)] = []
		func receive(_ frame: Data) -> Bool { all.append((frame[4], Data(frame.dropFirst(5)))); return true }
		func json(_ tag: UInt8) -> NSDictionary? {
			all.first { $0.tag == tag }.flatMap { try? JSONSerialization.jsonObject(with: $0.bytes) as? NSDictionary }
		}
	}
	private var frames = Frames()
	private var soon: TimeInterval { ProcessInfo.processInfo.systemUptime + 10 }
	private let target = URL(string: "http://origin.example/")!

	private func execute(_ url: URL, method: String = "GET", timeout: TimeInterval? = 20, idle: TimeInterval = 20,
						 direct: Bool = true, elapsed: TimeInterval = 0,
						 onFallback: (ManagedHTTPFailureStage) -> Void = { _ in }) -> Int32 {
		frames = Frames()
		let request = ManagedHTTPRequest(url: url, method: method, headers: [], timeout: timeout, idleTimeout: idle, direct: direct)
		return ManagedHTTPWorker.execute(request, maximumSelections: 3, started: ProcessInfo.processInfo.systemUptime - elapsed,
			settingsProvider: { nil }, environment: [:], onDirectFallback: onFallback, output: frames.receive)
	}

	private func capturedStandardError(_ body: () -> Void) throws -> String {
		let file = NSTemporaryDirectory() + "http-errors-" + UUID().uuidString
		let writing = Darwin.open(file, O_RDWR | O_CREAT | O_TRUNC, 0o600), saved = dup(STDERR_FILENO)
		defer { unlink(file) }
		dup2(writing, STDERR_FILENO)
		body()
		dup2(saved, STDERR_FILENO)
		Darwin.close(saved)
		Darwin.close(writing)
		return try String(contentsOfFile: file, encoding: .utf8)
	}

	private func reason(_ words: () -> Result<[[String: Any]], ManagedLookupFailure>) -> ManagedHTTPFailureStage? {
		if case .failure(let failure) = words() { return failure.stage }
		return nil
	}

	/// The shared table is the contract with the receiver of these words.
	func testEachStageAllowsTheReasonsTheSharedTableGivesIt() throws {
		var shared = URL(fileURLWithPath: #filePath)
		for _ in 0..<5 { shared.deleteLastPathComponent() }
		let data = try Data(contentsOf: shared.appendingPathComponent("_shared/core/network/data/native_http_failure_stages.json"))
		let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
		let stages = try XCTUnwrap(table["stages"] as? [[String: Any]])
		XCTAssertEqual(stages.count, ManagedHTTPFailureStage.allCases.count)
		for entry in stages {
			let stage = try XCTUnwrap(ManagedHTTPFailureStage(rawValue: XCTUnwrap(entry["code"] as? String)))
			let reasons = try XCTUnwrap(entry["reasons"] as? [String])
			for reason in reasons { XCTAssertTrue(stage.permits(reason: reason), "\(stage) \(reason)") }
			XCTAssertFalse(stage.permits(reason: "complete"), "\(stage)")
		}
	}

	func testARequestWithoutAServerOrWithAPasswordIsRefused() throws {
		for url in ["http://:80/a", "http://:secret@a.example/"] {
			let fields: [String: Any] = ["version": 1, "url": url, "method": "GET", "headers": [[String]](),
				"timeout": 1, "idle_timeout": 1, "direct": true]
			XCTAssertNil(ManagedHTTPRequest.parse(try JSONSerialization.data(withJSONObject: fields)), url)
		}
	}

	func testADiscoveredAddressIsCheckedInEveryPart() {
		func option(_ text: String) -> [URL]? {
			ManagedProxyLookup.discoveryURLs(dhcpOption: Data(text.utf8), searchDomains: [])
		}
		for text in ["http://:80/p", "http://:secret@a.example/"] { XCTAssertNil(option(text), text) }
		// The first character after the space is an ordinary one.
		XCTAssertEqual(option("http://a.example/a!b")?.count, 1)
	}

	/// A read that is still open owns the lookup: nothing else starts beside it.
	func testAnUnfinishedScriptReadStopsEveryNewLookup() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", body: Data("x".utf8)) }
		let held = ManagedPACSourceOwner(initial: try ManagedPACSource.Authority(server.url("/a")), deadline: soon, certificates: [])
		XCTAssertTrue(ManagedPACSource.retain(held))
		defer { ManagedPACSource.retire(held) }
		var asked = 0
		XCTAssertEqual(reason { ManagedProxyLookup.resolve(url: self.target, budget: 5, maximumSelections: 3,
			settingsProvider: { asked += 1; return nil }) }, .proxyBudget)
		XCTAssertEqual(reason { ManagedProxyLookup.discoverStaged(url: self.target, deadline: self.soon, maximumSelections: 3,
			metadataProvider: { asked += 1; return ManagedWPADMetadata(dhcpOption: nil, searchDomains: []) }) }, .proxyBudget)
		XCTAssertEqual(reason { ManagedProxyLookup.evaluateStaged(url: self.target, pacURL: server.url("/proxy.pac"),
			script: nil, deadline: self.soon) }, .proxyBudget)
		XCTAssertEqual(asked, 0)
		XCTAssertEqual(server.requests.count, 0)
	}

	/// The read may also start while the discovery is under way.
	func testAReadThatStartsDuringADiscoveryStopsItBeforeItsScript() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", body: Data("x".utf8)) }
		let held = ManagedPACSourceOwner(initial: try ManagedPACSource.Authority(server.url("/a")), deadline: soon, certificates: [])
		defer { ManagedPACSource.retire(held) }
		XCTAssertEqual(reason { ManagedProxyLookup.discoverStaged(url: self.target, deadline: self.soon, maximumSelections: 3,
			metadataProvider: {
				XCTAssertTrue(ManagedPACSource.retain(held))
				return ManagedWPADMetadata(dhcpOption: Data(server.url("/wpad.dat").absoluteString.utf8), searchDomains: [])
			}) }, .proxyBudget)
		XCTAssertEqual(server.requests.count, 0)
	}

	func testLessThanASecondIsStillTimeToLookForARoute() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK") }
		var stages: [ManagedHTTPFailureStage] = []
		_ = execute(server.url("/a"), direct: false, elapsed: 18.5, onFallback: { stages.append($0) })
		XCTAssertEqual(stages, [.proxyLookup], "the lookup itself was reached")
		XCTAssertEqual(execute(server.url("/a"), elapsed: 18.5), 0, "and so is a direct dispatch")
	}

	func testTheMethodAskedForIsTheMethodSent() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK") }
		XCTAssertEqual(execute(server.url("/a"), method: "HEAD"), 0)
		XCTAssertTrue(server.requests.first?.hasPrefix("HEAD /a ") == true, server.requests.first ?? "")
	}

	func testASilentServerIsGivenUpOnAfterTheWaitAsked() throws {
		let server = try ManagedHTTPLocalServer { _ in
			for _ in 0..<400 { usleep(LauncherTimings.testPoll.microseconds) }
			return Data()
		}
		let began = ProcessInfo.processInfo.systemUptime
		XCTAssertEqual(execute(server.url("/a"), idle: 1), 74)
		XCTAssertEqual(frames.json(67)?["reason"] as? String, "deadline")
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 3.5)
	}

	func testTheRouteAndTheFallbackAreSaidForTheFieldReport() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK") }
		let text = try capturedStandardError { _ = self.execute(server.url("/a"), direct: false) }
		XCTAssertTrue(text.contains("# native_http_proxy_fallback route=direct reason=native_proxy_lookup\n"), text)
		XCTAssertTrue(text.contains("# native_http_route kind=direct attempt=1/1\n"), text)
	}

#if DEBUG
	func testARefusedCertificateSaysItsCodeAndItsChain() throws {
		var word = ""
		let text = try capturedStandardError {
			word = managedHTTPFailure(NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted))
		}
		XCTAssertEqual(word, "certificate")
		let code = NSURLErrorServerCertificateUntrusted
		XCTAssertTrue(text.contains("# native_http_error_chain node=0 domain=url code=\(code) stream_domain=none stream_code=none\n"), text)
		XCTAssertTrue(text.contains("# native_http_certificate_code domain=NSURLErrorDomain code=\(code)\n"), text)
	}

	func testAStreamCodeOfAnyWholeNumberKindIsKept() {
		let values: [NSNumber] = [NSNumber(value: Int8(1)), NSNumber(value: UInt8(1)), NSNumber(value: Int16(1)),
			NSNumber(value: UInt16(1)), NSNumber(value: Int32(1)), NSNumber(value: UInt32(1)), NSNumber(value: Int(1)),
			NSNumber(value: UInt(1)), NSNumber(value: Int64(1)), NSNumber(value: UInt64(1))]
		for value in values {
			let error = NSError(domain: NSURLErrorDomain, code: -1,
				userInfo: ["_kCFStreamErrorDomainKey": value, "_kCFStreamErrorCodeKey": value])
			XCTAssertEqual(managedHTTPNativeErrorFacts(error).first?.hasSuffix("stream_domain=1 stream_code=1"), true,
				String(cString: value.objCType))
		}
	}
#endif

	func testStreamCodesAreReadFromNetworkErrorsAlone() throws {
		let keys: [String: Any] = ["_kCFStreamErrorDomainKey": 1, "_kCFStreamErrorCodeKey": 2]
		let posix = NSError(domain: NSPOSIXErrorDomain, code: 61, userInfo: keys)
		#if DEBUG
		XCTAssertEqual(managedHTTPNativeErrorFacts(posix).first?.hasSuffix("stream_domain=none stream_code=none"), true)
		#endif
		let network = NSError(domain: kCFErrorDomainCFNetwork as String, code: 310, userInfo: keys)
		let causes = try XCTUnwrap(managedHTTPTLSDiagnostic(network, additionalAnchorCount: 0)["causes"] as? [[String: Any]])
		XCTAssertEqual(causes.first?["domain"] as? String, "cfnetwork")
		XCTAssertEqual(causes.first?["stream_domain"] as? Int, 1)
		XCTAssertEqual(causes.first?["stream_code"] as? Int, 2)
	}
}
