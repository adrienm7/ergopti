// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPACReadEdgeTests.swift

// ==============================================================================
// MODULE: Managed PAC Read Edge Tests
// DESCRIPTION:
// One script is read at a time, whoever asks at once, and a session that ends
// badly gives no script, even one that had begun to arrive.
// ==============================================================================

import CFNetwork
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPACReadEdgeTests: XCTestCase {
	/// Kept until the test ends: a closed server's number could name the next one while its thread still listens.
	private var servers: [ManagedHTTPLocalServer] = []
	private var soon: TimeInterval { ProcessInfo.processInfo.systemUptime + 20 }

	/// The test's own object lives as long as the whole run, and so would its servers.
	override func tearDown() {
		for server in servers { XCTAssertTrue(server.stop()) }
		servers = []
	}

	private func owner(_ url: URL) throws -> ManagedPACSourceOwner {
		ManagedPACSourceOwner(initial: try ManagedPACSource.Authority(url), deadline: soon, certificates: [])
	}

	func testAReadHoldsThePlaceWhileItsServerAnswers() throws {
		let held = ManagedLocked<[Bool]>([])
		let server = try ManagedHTTPLocalServer { _ in
			held.change { $0.append(ManagedPACSource.hasDebt) }
			return ManagedHTTPLocalServer.response("200 OK", body: Data("script".utf8))
		}
		XCTAssertEqual(ManagedPACSource.load(server.url("/a"), deadline: soon, certificates: []), "script")
		XCTAssertEqual(held.value, [true])
		XCTAssertFalse(ManagedPACSource.hasDebt)
	}

	/// The place belongs to one owner, whatever number of threads ask for it together.
	func testThePlaceIsNeverGivenTwiceAtOnce() throws {
		let address = try XCTUnwrap(URL(string: "http://pac.example/a")), rounds = 20_000, askers = 8
		let owners = try (0..<askers).map { _ in try owner(address) }
		let holders = ManagedLocked<Int>(0), most = ManagedLocked<Int>(0), given = ManagedLocked<Int>(0)
		DispatchQueue.concurrentPerform(iterations: askers) { index in
			for _ in 0..<rounds {
				_ = ManagedPACSource.hasDebt
				guard ManagedPACSource.retain(owners[index]) else { continue }
				holders.change { now in now += 1; let seen = now; most.change { $0 = max($0, seen) } }
				given.change { $0 += 1 }
				holders.change { $0 -= 1 }
				ManagedPACSource.retire(owners[index])
			}
		}
		XCTAssertGreaterThan(given.value, 0)
		XCTAssertEqual(most.value, 1)
		XCTAssertFalse(ManagedPACSource.hasDebt)
	}

	/// A read whose server stays silent, ended by the words `end` says to it in its session's place.
	private func hop(_ end: (ManagedPACSourceOwner, URL, URLSession, URLSessionDataTask) throws -> Void) throws -> ManagedPACSource.Hop? {
		let release = DispatchSemaphore(value: 0)
		// A Mac may open a second connection for the same read: once released, each is answered.
		let server = try ManagedHTTPLocalServer { _ in release.wait(); release.signal(); return Data() }
		servers.append(server)
		let address = server.url("/a"), reading = try owner(address), ended = DispatchSemaphore(value: 0)
		let answer = ManagedLocked<ManagedPACSource.Hop?>(nil)
		Thread.detachNewThread {
			let hop = reading.execute(address)
			answer.change { $0 = hop }
			ended.signal()
		}
		while server.requests.isEmpty { usleep(LauncherTimings.testFastPoll.microseconds) }
		let session = URLSession(configuration: .ephemeral)
		defer { session.invalidateAndCancel(); release.signal() }
		try end(reading, address, session, session.dataTask(with: address))
		XCTAssertEqual(ended.wait(timeout: .now() + 10), .success)
		return answer.value
	}

	private func accept(_ reading: ManagedPACSourceOwner, _ address: URL, _ session: URLSession, _ task: URLSessionDataTask) throws {
		let response = try XCTUnwrap(HTTPURLResponse(url: address, statusCode: 200, httpVersion: nil, headerFields: nil))
		reading.urlSession(session, dataTask: task, didReceive: response) { XCTAssertEqual($0, .allow) }
	}

	func testASessionThatEndsBadlyGivesNoScript() throws {
		let whole = try hop { reading, address, session, task in
			try self.accept(reading, address, session, task)
			reading.urlSession(session, dataTask: task, didReceive: Data("half".utf8))
			reading.urlSession(session, didBecomeInvalidWithError: nil)
		}
		guard case .source(let bytes)? = whole else { return XCTFail("a clean end gives what arrived") }
		XCTAssertEqual(bytes, Data("half".utf8))
		XCTAssertNil(try hop { reading, address, session, task in
			try self.accept(reading, address, session, task)
			reading.urlSession(session, dataTask: task, didReceive: Data("half".utf8))
			reading.urlSession(session, didBecomeInvalidWithError: URLError(.networkConnectionLost))
		})
	}

	func testASessionThatEndsBeforeAnyAnswerGivesNoScript() throws {
		XCTAssertNil(try hop { reading, _, session, _ in reading.urlSession(session, didBecomeInvalidWithError: nil) })
	}

	/// A read that is over still answers what its session may say late.
	func testAReadThatIsOverRefusesWhatComesLate() throws {
		var late: ManagedPACSourceOwner?
		_ = try hop { reading, address, session, task in
			late = reading
			try self.accept(reading, address, session, task)
			reading.urlSession(session, didBecomeInvalidWithError: nil)
		}
		let session = URLSession(configuration: .ephemeral), address = try XCTUnwrap(URL(string: "http://pac.example/a"))
		defer { session.invalidateAndCancel() }
		let response = try XCTUnwrap(HTTPURLResponse(url: address, statusCode: 200, httpVersion: nil, headerFields: nil))
		var answers: [URLSession.ResponseDisposition] = []
		try XCTUnwrap(late).urlSession(session, dataTask: session.dataTask(with: address), didReceive: response) { answers.append($0) }
		XCTAssertEqual(answers, [.cancel])
	}

	/// A server that always has one more line to say never fills the wait of its reader.
	func testAReadEndsAtItsTimeWhateverItsServerStillSays() throws {
		// Never put back: the server's thread may still write after the test.
		_ = signal(SIGPIPE, SIG_IGN)
		// Foundation for Linux keeps only the whole seconds: under one, it would refuse at once.
		let time: TimeInterval = 2.5
		let server = try RawAnswerServer(Data("HTTP/1.1 200 OK\r\n".utf8), trickles: true), began = ProcessInfo.processInfo.systemUptime
		withExtendedLifetime(server) {
			XCTAssertNil(ManagedPACSource.load(server.url("http"), deadline: began + time, certificates: []))
		}
		let lasted = ProcessInfo.processInfo.systemUptime - began
		XCTAssertGreaterThanOrEqual(lasted, time, "the server was still talking")
		XCTAssertLessThan(lasted, 3 * time)
		// The session it left is told to end; the next read waits for that.
		let limit = began + 10 * time
		while ManagedPACSource.hasDebt && ProcessInfo.processInfo.systemUptime < limit { usleep(LauncherTimings.testPoll.microseconds) }
		XCTAssertFalse(ManagedPACSource.hasDebt)
	}

	/// The bound of a route list is the one of the policy every other reader of a PAC follows.
	func testTheRouteBoundIsThePolicysOwn() throws {
		var shared = URL(fileURLWithPath: #filePath)
		for _ in 0..<5 { shared.deleteLastPathComponent() }
		let policy = try JSONSerialization.jsonObject(with: Data(contentsOf:
			shared.appendingPathComponent("common/core/network/data/proxy_policy.json"))) as? [String: Any]
		XCTAssertEqual(ManagedProxyRouteWorker.maximumSelections, policy?["max_selections"] as? Int)
	}

	func testAnOriginWithoutAServerIsRefused() {
		XCTAssertNil(ManagedProxyRouteWorker.origin("https://:443/a"))
		XCTAssertNotNil(ManagedProxyRouteWorker.origin("https://a:443/a"))
	}
}
