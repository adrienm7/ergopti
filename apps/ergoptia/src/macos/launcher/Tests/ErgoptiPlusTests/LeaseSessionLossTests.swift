// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseSessionLossTests.swift

// ==============================================================================
// MODULE: Lease Session Loss Tests
// DESCRIPTION:
// A keyboard session whose two sides go wrong together: the engine leaves as the
// other process does, an order meets a process that is gone, the last words are
// broken, a revocation is proven too late. The keyboard is revoked once, and the
// status and the one line in the journal name what came first.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseSessionLossTests: XCTestCase {
	private var stage: LeaseSessionStage!
	private let success = LeaseWorkerExit.success.rawValue, failed = LeaseWorkerExit.innerFailed.rawValue
	private let hangUp = Int16(POLLHUP)

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		stage = try LeaseSessionStage()
	}
	override func tearDownWithError() throws { try stage.strike() }
	private func renew() throws { try stage.strike(); stage = try LeaseSessionStage() }

	/// Both sides are looked at only once each has something to say; `late` leaves it to the second look.
	private func together(late: Bool, _ isReady: @escaping ([pollfd]) -> Bool) -> LeasePolling {
		var met = false
		return { descriptors, timeout in
			if late && timeout != 0 { return 0 }
			var result = LeaseSessionStage.real(&descriptors, 0)
			let deadline = Date(timeIntervalSinceNow: 20)
			while !met && !isReady(descriptors) && Date() < deadline {
				usleep(LauncherTimings.testFastPoll.microseconds)
				result = LeaseSessionStage.real(&descriptors, 0)
			}
			met = true
			return result
		}
	}
	private func report(_ reason: String, _ last: String) -> String { "lease lost (exit \(failed)): \(reason); \(last)." }
	private let activated = "last private command ACTIVATE 1 sent 0.00 s earlier, unanswered"

	// ===== The two sides at once =====

	func testAnEngineAndAProcessGoneTogetherWithoutARevocationIsAFailure() throws {
		for late in [false, true] {
			try renew()
			let outer = try stage.supervisor(launcher: "read -r line <&3; echo x >> starts; exit 0", poller: together(late: late) {
				$0[0].revents & self.hangUp != 0 && $0[1].revents & self.hangUp != 0
			})
			stage.hangUp()
			XCTAssertEqual(stage.run(outer), failed, "late \(late)")
			XCTAssertEqual(try String(contentsOfFile: stage.path("starts"), encoding: .utf8), "x\nx\nx\nx\n", "the first and three that revoke")
			XCTAssertEqual(stage.guardian.retired, 0, "its record stays for the guardian")
		}
	}

	func testAnOrderToAProcessThatJustLeftNamesTheOrder() throws {
		stage.script["ACTIVATE 1"] = "echo READY 1 >&3; while [ ! -e go ]; do sleep 0.01; done; exit 0"
		let hold = ManagedLocked(false), holding = ManagedLocked(false)
		let outer = try stage.supervisor(poller: { descriptors, timeout in
			guard hold.value else { return LeaseSessionStage.real(&descriptors, timeout == 0 ? 0 : Int32(LauncherTimings.testPoll.milliseconds)) }
			// From here on it looks only once the order waits and the process has left.
			holding.change { $0 = true }
			LeaseSessionStage.waitForHangUp(descriptors[1].fd)
			return LeaseSessionStage.real(&descriptors, timeout)
		})
		XCTAssertEqual(stage.run(outer) {
			XCTAssertEqual(stage.next(), "READY")
			hold.change { $0 = true }
			LeaseGuardianFixture.until("it holds") { holding.value }
			stage.say("PAUSE")
			stage.make("go")
		}, failed)
		let answered = "last private command ACTIVATE 1 sent 0.00 s earlier"
		XCTAssertEqual(stage.diagnostics, [report("SET 2 could not be written to the inner", answered + ", unanswered")])
	}

	/// The engine left after its last order: nobody waits for that order any more.
	func testAnOrderOfAnEngineThatLeftIsNotObeyed() throws {
		let left = ManagedLocked(false)
		let outer = try stage.supervisor(poller: { descriptors, timeout in
			guard timeout == 0 else { usleep(LauncherTimings.testPoll.microseconds); return 0 }
			let result = LeaseSessionStage.real(&descriptors, 0)
			// A system that reports the order first and the hang-up later is made to report both.
			if descriptors[0].revents != 0 {
				LeaseGuardianFixture.until("it left") { left.value }
				descriptors[0].revents |= Int16(POLLHUP)
			}
			return result
		})
		XCTAssertEqual(stage.run(outer) {
			XCTAssertEqual(stage.next(), "READY")
			stage.say("PAUSE")
			stage.hangUp()
			left.change { $0 = true }
		}, success)
		XCTAssertEqual(stage.heard, ["ACTIVATE 1", "STOP"])
	}

	func testAWrongWordFoundAsAWaitEndsFails() throws {
		stage.script["ACTIVATE 1"] = "echo NONSENSE >&3; sleep 5"
		XCTAssertEqual(stage.run(try stage.supervisor(poller: LeaseSessionStage.late)), failed)
		XCTAssertEqual(stage.diagnostics.count, 1)
		XCTAssertTrue(stage.diagnostics.first?.hasPrefix("lease lost (exit \(failed)): the inner sent an unparsable") == true, "\(stage.diagnostics)")
	}

	// ===== The last words =====

	/// Whether a socket whose other end left with unread bytes answers with an error here, as Linux does, or with its end.
	private func unreadBytesBreakASocket() -> Bool {
		var pair: [Int32] = [-1, -1], byte: UInt8 = 0
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
		defer { Darwin.close(pair[0]) }
		XCTAssertEqual(Darwin.write(pair[0], &byte, 1), 1)
		Darwin.close(pair[1])
		return Darwin.read(pair[0], &byte, 1) == -1
	}

	func testAProcessThatLeftWithoutReadingItsOrderIsALoss() throws {
		let reason = unreadBytesBreakASocket() ? "the inner's closing private read was unreadable"
			: "the inner closed its socket without FENCED (inner silence budget 17.50 s)"
		for late in [false, true] {
			try renew()
			let launcher = "if [ -e first ]; then read -r line <&3; echo FENCED >&3; exit 0; fi; : > first; while [ ! -e go ]; do sleep 0.01; done; exit 0"
			let looks = together(late: late) { $0[1].revents & self.hangUp != 0 }
			let outer = try stage.supervisor(launcher: launcher, poller: { [stage] descriptors, timeout in
				if !stage!.has("go") { stage!.make("go") }
				return looks(&descriptors, timeout)
			})
			XCTAssertEqual(stage.run(outer), failed, "late \(late)")
			XCTAssertEqual(stage.diagnostics, [report(reason, activated)], "late \(late)")
		}
	}

	func testBrokenWordsBehindAnAnswerMakeItALoss() throws {
		stage.script["ACTIVATE 1"] = "echo READY 1 >&3; while [ ! -e go ]; do sleep 0.01; done; printf '\\n' >&3; exit 0"
		let outer = try stage.supervisor(boundary: { [stage] item, _ in
			stage!.make("go")
			LeaseSessionStage.waitForHangUp(item.fd)
			return Darwin.poll(&item, 1, 0)
		})
		XCTAssertEqual(stage.run(outer), failed)
		XCTAssertEqual(stage.diagnostics, [report("the inner's closing private read was unreadable", activated)])
		XCTAssertEqual(stage.heard, ["ACTIVATE 1", "STOP"])
	}

	/// A look that saw no hang-up may still be followed by a read that finds the end.
	func testAnEndFoundByTheReadAloneIsALoss() throws {
		stage.script["ACTIVATE 1"] = "exit 0"
		let outer = try stage.supervisor(poller: { descriptors, timeout in
			let result = LeaseSessionStage.real(&descriptors, timeout)
			descriptors[1].revents &= ~Int16(POLLHUP)
			return result
		})
		XCTAssertEqual(stage.run(outer), failed)
		XCTAssertEqual(stage.diagnostics, [report("the inner closed its socket without FENCED (inner silence budget 17.50 s)", activated)])
	}

	func testAFailureSaidAfterAStopStillRevokes() throws {
		stage.script["STOP"] = "if [ -e once ]; then echo FENCED >&3; else : > once; echo FAILED 73 >&3; fi; exit 0"
		let outer = try stage.supervisor(poller: { descriptors, timeout in
			let result = LeaseSessionStage.real(&descriptors, timeout)
			// Its failure and its end are found together.
			if descriptors[1].revents != 0 && result > 0 {
				var item = pollfd(fd: descriptors[1].fd, events: Int16(POLLIN), revents: 0)
				_ = Darwin.poll(&item, 1, 0)
				if self.stage.heard.contains("STOP") { LeaseSessionStage.waitForHangUp(item.fd); descriptors[1].revents |= Int16(POLLHUP) }
			}
			return result
		})
		XCTAssertEqual(stage.run(outer) {
			XCTAssertEqual(stage.next(), "READY")
			stage.say("STOP")
			XCTAssertEqual(stage.next(), "STOPPED")
		}, success)
		XCTAssertEqual(stage.heard, ["ACTIVATE 1", "STOP", "STOP"])
	}

	func testARevocationNobodyAskedForNeverLendsItsWordToAFailure() throws {
		stage.script["ACTIVATE 1"] = "printf 'FENCED\\nFAILED 9\\n' >&3; exit 0"
		let outer = try stage.supervisor(boundary: { item, _ in item.revents = Int16(POLLHUP); return 1 })
		XCTAssertEqual(stage.run(outer), failed)
		XCTAssertEqual(stage.diagnostics, [report("the inner closed its socket without FENCED (inner silence budget 17.50 s)", activated)])
	}

	// ===== Its answers =====

	/// Another answer than the awaited one leaves the time of the stop as it was.
	func testAStopAnsweredByAnotherWordKeepsItsTime() throws {
		stage.script["STOP"] = "if [ -e once ]; then echo FENCED >&3; exit 0; fi; : > once; echo TRANSPORTED 2 >&3; : > told"
		let ahead = ManagedLocked<TimeInterval>(0)
		let outer = try stage.supervisor(poller: { descriptors, timeout in
			LeaseSessionStage.real(&descriptors, timeout == 0 ? 0 : Int32(LauncherTimings.testPoll.milliseconds))
		}, uptime: { ProcessInfo.processInfo.systemUptime + ahead.value })
		XCTAssertEqual(stage.run(outer) {
			XCTAssertEqual(stage.next(), "READY")
			stage.say("STOP")
			LeaseGuardianFixture.until("told") { stage.has("told") }
			usleep(LauncherTimings.testGuardianSettle.microseconds)
			ahead.change { $0 = 60 }
			XCTAssertEqual(stage.next(), "STOPPED")
		}, success)
		XCTAssertEqual(stage.heard, ["ACTIVATE 1", "STOP", "STOP"])
	}

	func testAnAnswerNobodyHearsForAProcessThatLeftRevokesOnce() throws {
		stage.script["ACTIVATE 1"] = "echo READY 1 >&3; while [ ! -e go ]; do sleep 0.01; done; exit 0"
		stage.stopListening()
		let process = ManagedLocked<Int32>(-1)
		let outer = try stage.supervisor(boundary: { item, _ in item.revents = 0; return 0 }, before: { [stage] in
			stage!.make("go")
			LeaseSessionStage.waitForHangUp(process.value)
		}, spawned: { inner in if process.value < 0 { process.change { $0 = inner.descriptor } } })
		XCTAssertEqual(stage.run(outer), success)
		XCTAssertEqual(stage.heard, ["ACTIVATE 1", "STOP"])
		XCTAssertEqual(stage.guardian.retired, 1)
	}

	func testAnEndDuringAnOrderGivesItsTurnBack() throws {
		for leaves in [false, true] {
			try renew()
			stage.script["SET 2"] = ":"
			XCTAssertEqual(stage.run(try stage.supervisor()) {
				XCTAssertEqual(stage.next(), "READY")
				stage.say("PAUSE")
				LeaseGuardianFixture.until("asked") { stage.heard.contains("SET 2") }
				guard !leaves else { return stage.hangUp() }
				stage.say("STOP")
				XCTAssertEqual(stage.next(), "STOPPED")
			}, success)
			XCTAssertEqual(stage.guardian.open, 0, "leaves \(leaves)")
		}
	}

	// ===== The revocation =====

	func testARevocationThatFailedIsNotStartedAgain() throws {
		stage.script["ACTIVATE 1"] = "echo FAILED 70 >&3; sleep 5"
		stage.script["STOP"] = "exit 0"
		XCTAssertEqual(stage.run(try stage.supervisor()), failed)
		XCTAssertEqual(stage.heard, ["ACTIVATE 1", "STOP", "STOP", "STOP"])
	}

	func testAReplacementThatLeftBeforeItsOrderIsCollected() throws {
		let outer = try stage.supervisor(detached: true, launcher: "echo x >> starts; exit 0", spawned: { LeaseSessionStage.waitForHangUp($0.descriptor) })
		XCTAssertEqual(stage.run(outer), failed)
		XCTAssertEqual(try String(contentsOfFile: stage.path("starts"), encoding: .utf8), "x\nx\nx\n")
	}

	/// - Parameter over: What the clock says beyond its start, for each of its readings of one replacement.
	private func revoke(_ answer: String, clock: @escaping (Int) -> TimeInterval) throws -> Int32? {
		stage.script["STOP"] = answer
		var readings = 0
		return stage.run(try stage.supervisor(detached: true, uptime: { readings += 1; return 100 + clock(readings) }, spawned: { _ in readings = 0 }))
	}

	func testAProofThatComesAsTheTimeEndsIsTooLate() throws {
		XCTAssertEqual(try revoke("echo FENCED >&3; : > told; exit 0") { [stage] reading in
			guard reading > 1 else { try? FileManager.default.removeItem(atPath: stage!.path("told")); return 0 }
			LeaseGuardianFixture.until("told") { stage!.has("told") }
			return 3.75
		}, failed)
	}

	func testATimeThatEndsDuringTheLookIsNotWaitedFor() throws {
		XCTAssertEqual(try revoke("sleep 0.6; echo FENCED >&3; exit 0") { reading in reading < 3 ? 0 : 60 }, failed)
	}

	/// An order already late when the wait begins is given up at once.
	func testAnOrderAlreadyLateIsNotWaitedFor() throws {
		stage.script["ACTIVATE 1"] = ":"
		let waits = ManagedLocked<[Int32]>([]), readings = ManagedLocked(0)
		let outer = try stage.supervisor(poller: { descriptors, timeout in
			waits.change { $0.append(timeout) }
			return LeaseSessionStage.real(&descriptors, timeout)
		}, uptime: {
			readings.change { $0 += 1 }
			return readings.value == 1 ? 100 : ProcessInfo.processInfo.systemUptime + 1_000
		})
		XCTAssertEqual(stage.run(outer), failed)
		XCTAssertEqual(waits.value, [0, 0])
		XCTAssertEqual(stage.diagnostics, [report("the private command deadline expired", activated)])
	}
}
