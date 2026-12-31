// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseInterruptionTests.swift

// ==============================================================================
// MODULE: Lease Interruption Tests
// DESCRIPTION:
// A signal may cut any call a keyboard session waits in: a read, a write already
// half done, the collection of a process, the wait for a revocation. None of them
// is a failure, and none may be repeated for ever where the session has a limit.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseInterruptionTests: XCTestCase {
	private var stage: LeaseSessionStage!

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		letSignalsInterrupt()
		stage = try LeaseSessionStage()
	}
	override func tearDownWithError() throws { try stage.strike() }

	func testAReadThatIsInterruptedIsNoBrokenLine() {
		let source = stage.orders[0]
		let reading = InterruptedThread { () -> String in
			var decoder = BoundedLeaseLineDecoder()
			return "\(readLeaseLines(from: source, decoder: &decoder))"
		}
		for _ in 0..<100 where !reading.ended { reading.interrupt(1) }
		XCTAssertEqual(reading.result(), "retry")
	}

	/// The line is one byte longer than the pipe: the first call writes all but that byte, the next ones nothing.
	func testALineCutBySignalsArrivesWholeAndOnce() {
		let target = stage.orders[1], source = stage.orders[0], length = 65_536
		let writing = InterruptedThread { writeLeaseLine(String(repeating: "x", count: length), to: target) }
		writing.interrupt(8)
		XCTAssertEqual(fcntl(source, F_SETFL, O_NONBLOCK), 0)
		var received: [UInt8] = [], bytes = [UInt8](repeating: 0, count: 8_192)
		let deadline = Date(timeIntervalSinceNow: 20)
		while Date() < deadline {
			let over = writing.ended, count = Darwin.read(source, &bytes, bytes.count)
			if count > 0 { received += bytes[0..<count] } else if over { break } else { usleep(LauncherTimings.testFastPoll.microseconds) }
		}
		XCTAssertEqual(writing.result(), true)
		XCTAssertEqual(received.count, length + 1)
		XCTAssertEqual(received.last, 10)
	}

	func testTheCollectionOfAProcessGoesOnUntilItLeft() throws {
		let inner = try stage.inner("while [ ! -e go ]; do sleep 0.01; done")
		defer { inner.closeSocket(); var status: Int32 = 0; _ = waitpid(inner.processID, &status, 0) }
		let collecting = InterruptedThread { inner.reapBlocking() }
		collecting.interrupt(5)
		XCTAssertFalse(collecting.ended, "it is still there")
		stage.make("go")
		_ = collecting.result()
		XCTAssertTrue(inner.reaped)
		XCTAssertEqual(waitpid(inner.processID, nil, WNOHANG), -1)
	}

	/// - Returns: What is read of a process that says its last word after so many interruptions.
	private func lastWords(after interruptions: Int) throws -> [String]? {
		try? FileManager.default.removeItem(atPath: stage.path("go"))
		let inner = try stage.inner("while [ ! -e go ]; do sleep 0.01; done; echo FENCED >&3")
		defer { inner.reapBlocking(); inner.closeSocket() }
		let reading = InterruptedThread { inner.readRemainingLinesAfterHangup() }
		reading.interrupt(interruptions)
		stage.make("go")
		return reading.result() ?? nil
	}

	func testTheLastWordsBearThreeInterruptionsAndNoMore() throws {
		XCTAssertEqual(try lastWords(after: 3), ["FENCED"])
		// A signal that falls between two reads interrupts neither: only then is another round needed.
		for _ in 0..<10 where try lastWords(after: 4) == nil { return }
		XCTFail("a fourth interruption is one too many")
	}

	func testTheWaitForARevocationGoesOnAfterAnInterruption() throws {
		stage.script["STOP"] = "while [ ! -e go ]; do sleep 0.01; done; echo FENCED >&3; exit 0"
		let outer = try stage.supervisor(detached: true)
		let session = InterruptedThread { outer.run() }
		LeaseGuardianFixture.until("asked") { stage.heard == ["STOP"] }
		session.interrupt(3)
		stage.make("go")
		XCTAssertEqual(session.result(), LeaseWorkerExit.success.rawValue)
		XCTAssertEqual(stage.heard, ["STOP"], "the first one was enough")
	}

	/// The time left is kept too: a silent process is given up although a signal cut the wait.
	func testAnInterruptedWaitForARevocationStillEnds() throws {
		stage.script["STOP"] = ":"
		// Each replacement has a second left of its time once it is asked.
		let calls = ManagedLocked(0)
		let outer = try stage.supervisor(detached: true, uptime: {
			let now = ProcessInfo.processInfo.systemUptime
			calls.change { $0 += 1 }
			return calls.value == 1 ? now : now + 2.75
		}, spawned: { _ in calls.change { $0 = 0 } })
		let session = InterruptedThread { outer.run() }
		// Once each: a second signal would free a session that waits without a limit.
		for round in 1...3 {
			LeaseGuardianFixture.until("asked") { stage.heard.count >= round }
			session.interrupt(1)
		}
		XCTAssertEqual(session.result(), LeaseWorkerExit.innerFailed.rawValue)
		XCTAssertEqual(stage.heard, ["STOP", "STOP", "STOP"])
	}
}
