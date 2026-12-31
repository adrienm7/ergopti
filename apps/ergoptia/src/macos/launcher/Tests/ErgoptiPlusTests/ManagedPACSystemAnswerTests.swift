// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPACSystemAnswerTests.swift

// ==============================================================================
// MODULE: Managed PAC System Answer Tests
// DESCRIPTION:
// The reading of a company's proxy script when its time ends between two steps,
// and the session that reads it: direct, alone, with nothing kept. A certificate
// file that changes while it is read is refused too.
// ==============================================================================

#if os(Linux)
import CFNetwork
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPACSystemAnswerTests: XCTestCase {
	private let address = URL(string: "http://pac.example/a")!
	private func owner(deadline: TimeInterval) throws -> ManagedPACSourceOwner {
		ManagedPACSourceOwner(initial: try ManagedPACSource.Authority(address), deadline: deadline, certificates: [])
	}
	private func script(_ network: ChosenTransport) {
		network.answer()
		network.give(Data("script".utf8))
		network.finish()
	}
	private func waitForTheEnd() {
		let limit = ProcessInfo.processInfo.systemUptime + 10
		while ManagedPACSource.hasDebt && ProcessInfo.processInfo.systemUptime < limit { usleep(LauncherTimings.testPoll.microseconds) }
		XCTAssertFalse(ManagedPACSource.hasDebt, "its session told that it ended")
	}

	/// The script of a proxy is itself read without one, for the time that is left.
	func testTheSessionThatReadsAScript() {
		var session: URLSession?, wait: TimeInterval = 0
		let began = ProcessInfo.processInfo.systemUptime
		let read = ChosenTransport.during({ session = $0.session; wait = $0.request.timeoutInterval; self.script($0) }) {
			ManagedPACSource.load(address, deadline: began + 20, certificates: [])
		}
		XCTAssertEqual(read, "script")
		XCTAssertEqual(wait, 20, accuracy: 5)
		XCTAssertEqual(session?.configuration.timeoutIntervalForRequest ?? 0, 20, accuracy: 5)
		XCTAssertEqual(session?.configuration.timeoutIntervalForResource ?? 0, 20, accuracy: 5)
		XCTAssertEqual(session?.configuration.connectionProxyDictionary?[kCFNetworkProxiesHTTPEnable as String] as? Int, 0)
		let module = String(reflecting: ManagedPACSource.self).prefix { $0 != "." }
		XCTAssertEqual(session?.delegateQueue.name, module + ".PACSource")
	}

	/// Reads a script while the time ends at the look `last` of this thread; gives the read and how it judges a late answer.
	private func read(endingAt last: Int, deadline: TimeInterval = 1_020) throws -> (read: ManagedPACSource.Hop?, looks: Int, late: URLSession.ResponseDisposition?) {
		let reading = try owner(deadline: deadline), reader = pthread_self(), session = URLSession(configuration: .ephemeral)
		defer { session.invalidateAndCancel() }
		let response = try XCTUnwrap(HTTPURLResponse(url: address, statusCode: 200, httpVersion: nil, headerFields: nil))
		let task = session.dataTask(with: address)
		XCTAssertTrue(ManagedPACSource.retain(reading))
		var looks = 0, isRead = false, late: URLSession.ResponseDisposition?
		// A read that is given up as it starts must not hear its server any more: this one stays silent.
		let read = ChosenTransport.during(last == 5 ? { _ in } : script) {
			SystemAnswer.during({ answers in
				answers.watchEveryThread(for: .clock)
				answers.pass { _ in
					guard pthread_equal(reader, pthread_self()) != 0 else { return 1_000 }
					looks += 1
					return last > 0 && looks >= last && !isRead ? deadline : 1_000
				}
			}) { _ in
				let read = reading.execute(address), made = looks
				// The time comes back, so that only what the read decided is left to answer.
				isRead = true
				reading.urlSession(session, dataTask: task, didReceive: response) { late = $0 }
				looks = made
				return read
			}
		}
		waitForTheEnd()
		return (read, looks, late)
	}

	/// At whatever step its time ends, no script is given, its session ends and a late answer is refused.
	func testAReadWhoseTimeEndsGivesNothingAtAnyStep() throws {
		let whole = try read(endingAt: 0)
		guard case .source = whole.read else { return XCTFail("the control reads it") }
		XCTAssertEqual(whole.looks, 6)
		for step in 1...whole.looks {
			let ended = try read(endingAt: step)
			XCTAssertNil(ended.read, "step \(step)")
			if (2...4).contains(step) { XCTAssertEqual(ended.late, .cancel, "step \(step)") }
		}
	}

	func testLessThanASecondIsStillTimeToRead() throws {
		guard case .source = try read(endingAt: 0, deadline: 1_000.5).read else { return XCTFail("half a second was left") }
	}

	// ==========================
	// ===== 1.2) The locks =====
	// ==========================

	/// The locks that `body` takes on this thread, by their places.
	private func locks(_ body: () -> Void) -> [Int] {
		FoundationCalls.share()
		var places: [Int] = []
		SystemAnswer.during({ $0.give(.lock, .before { places.append($0.size) }) }) { _ in body() }
		return places
	}

	/// The network's thread and the reader's share the state: none of them touches it without its lock.
	func testTheStateIsReadAndWrittenUnderItsLock() throws {
		let reading = try owner(deadline: ProcessInfo.processInfo.systemUptime + 20)
		XCTAssertTrue(ManagedPACSource.retain(reading))
		let session = URLSession(configuration: .ephemeral)
		defer { session.invalidateAndCancel() }
		let execution = ChosenTransport.during(script) { locks { _ = reading.execute(self.address) } }
		let space = URLProtectionSpace(proxyHost: "proxy.example", port: 1, type: "http", realm: nil, authenticationMethod: nil)
		let challenge = URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: 0,
			failureResponse: nil, error: nil, sender: Sender())
		// Whether it is still active, then its refusal: the lock of the state twice.
		let refusal = locks { reading.answer(challenge) { _, _ in } }
		let state = try XCTUnwrap(refusal.first)
		XCTAssertEqual(refusal, [state, state])
		// Before the request, before its start, and to admit what came.
		XCTAssertEqual(execution.filter { $0 == state }.count, 3)
		XCTAssertEqual(locks { reading.urlSession(session, didBecomeInvalidWithError: nil) }.filter { $0 == state }.count, 1)
	}
	private final class Sender: NSObject, URLAuthenticationChallengeSender {
		func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
		func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
		func cancel(_ challenge: URLAuthenticationChallenge) {}
		func performDefaultHandling(for challenge: URLAuthenticationChallenge) {}
		func rejectProtectionSpaceAndContinue(with challenge: URLAuthenticationChallenge) {}
	}

	// ==================================
	// ===== 1.3) Certificate files =====
	// ==================================

	/// An authority is taken from a plain file that holds exactly what the system said of it.
	func testACertificateFileThatIsNotWhatItSaidIsRefused() throws {
		let path = NSTemporaryDirectory() + "authority-" + UUID().uuidString
		try Data("-----BEGIN CERTIFICATE-----\nYQ==\n-----END CERTIFICATE-----\n".utf8).write(to: URL(fileURLWithPath: path))
		defer { unlink(path) }
		func load(_ change: @escaping (inout stat) -> Void) throws -> [Data] {
			try SystemAnswer.during({ $0.give(.fstat, when: { $0.place == path }, .status(change)) }) { _ in
				try ManagedCertificateAuthorities.load(environment: ["SSL_CERT_FILE": path]) { $0 }
			}
		}
		XCTAssertEqual(try load { _ in }, [Data("a".utf8)])
		XCTAssertThrowsError(try load { $0.st_mode = S_IFBLK | 0o600 })
		XCTAssertThrowsError(try load { $0.st_size += 1 }, "it was cut meanwhile")
	}
}
#endif
