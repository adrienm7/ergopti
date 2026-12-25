// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseOuterProtocolTests.swift

// ==============================================================================
// MODULE: Lease Outer Protocol Tests
// DESCRIPTION:
// What a keyboard session answers the engine, one word after the other: only the
// exact answer to the order in progress counts, the last wished mode wins, and
// whatever ends the session is decided once. No process is involved here.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseOuterProtocolTests: XCTestCase {
	private let active = kLeaseModeActive, paused = kLeaseModePaused
	private let failed = LeaseWorkerExit.innerFailed.rawValue, malformed = LeaseWorkerExit.malformedProtocol.rawValue
	private let success = LeaseWorkerExit.success.rawValue

	/// A session that has started in this mode.
	private func started(_ mode: Int = kLeaseModeActive) -> LeaseOuterStateMachine {
		var machine = LeaseOuterStateMachine(initialMode: mode)
		XCTAssertEqual(machine.start(), [.send(.activate(mode))])
		XCTAssertEqual(machine.receiveInner(.ready(mode)), [.publish("READY")])
		return machine
	}

	func testAModeIsAskedOnceAndAnsweredByItsName() {
		var machine = started()
		XCTAssertEqual(machine.receiveParent(line: "PAUSE"), [.send(.setMode(paused))])
		XCTAssertEqual(machine.receiveInner(.transported(paused)), [.publish("PAUSED")])
		XCTAssertEqual(machine.transportedMode, paused)
		XCTAssertNil(machine.inFlight)
		XCTAssertEqual(machine.receiveParent(line: "PAUSE"), [.publishLive("PAUSED")], "already there")
		XCTAssertEqual(machine.receiveParent(line: "RESUME"), [.send(.setMode(active))])
		XCTAssertEqual(machine.receiveInner(.transported(active)), [.publish("RESUMED")])
		XCTAssertEqual(machine.receiveParent(line: "RESUME"), [.publishLive("RESUMED")])
	}

	func testAModeWishedMeanwhileFollowsTheAnswerInProgress() {
		var machine = LeaseOuterStateMachine(initialMode: active)
		_ = machine.start()
		XCTAssertEqual(machine.receiveParent(line: "PAUSE"), [])
		XCTAssertEqual(machine.receiveInner(.ready(active)), [.publish("READY"), .send(.setMode(paused))])
		XCTAssertEqual(machine.receiveParent(line: "RESUME"), [])
		XCTAssertEqual(machine.receiveInner(.transported(paused)), [.publish("PAUSED"), .send(.setMode(active))])
		XCTAssertEqual(machine.receiveParent(line: "PAUSE"), [])
		XCTAssertEqual(machine.receiveParent(line: "RESUME"), [])
		XCTAssertEqual(machine.receiveInner(.transported(active)), [.publish("RESUMED")], "the wish in between is dropped")
	}

	func testAHeartbeatCarriesTheModeInPlaceAndItsNumber() {
		var machine = started(paused)
		XCTAssertEqual(machine.receiveParent(line: "PING 7"), [.send(.heartbeat(paused, 7))])
		XCTAssertEqual(machine.receiveParent(line: "RESUME"), [])
		XCTAssertEqual(machine.receiveInner(.heartbeat(paused, 7)), [.publish("PONG 7"), .send(.setMode(active))])
		XCTAssertEqual(machine.receiveInner(.transported(active)), [.publish("RESUMED")])
		XCTAssertEqual(machine.receiveParent(line: "PING 8"), [.send(.heartbeat(active, 8))])
		XCTAssertEqual(machine.receiveParent(line: "PAUSE"), [])
		XCTAssertEqual(machine.receiveInner(.heartbeatFailed(8)), [.publish("PING_FAILED 8"), .send(.setMode(paused))])
	}

	func testAnyOtherAnswerEndsTheSession() {
		let wrong: [(String?, [LeaseInnerAcknowledgement])] = [
			(nil, [.ready(active), .transported(active), .heartbeat(active, 7), .heartbeatFailed(7), .fenced]),
			("PAUSE", [.ready(paused), .transported(active), .heartbeat(paused, 7), .heartbeatFailed(7), .fenced]),
			("PING 7", [.ready(active), .transported(active), .heartbeat(paused, 7), .heartbeat(active, 8), .heartbeatFailed(8), .fenced]),
		]
		for (order, answers) in wrong {
			for answer in answers {
				var machine = started()
				if let order { _ = machine.receiveParent(line: order) }
				XCTAssertEqual(machine.receiveInner(answer), [.fenceAndFinish(failed, false)], "\(order ?? "nothing") then \(answer)")
				XCTAssertTrue(machine.stopping)
				XCTAssertEqual(machine.innerLost(), [.fenceAndFinish(failed, false)], "the first reason stays")
			}
		}
		var early = LeaseOuterStateMachine(initialMode: active)
		_ = early.start()
		XCTAssertEqual(early.receiveInner(.ready(paused)), [.fenceAndFinish(failed, false)], "ready in another mode")
		var refused = started()
		XCTAssertEqual(refused.receiveInner(.failed(9)), [.fenceAndFinish(9, false)])
		XCTAssertEqual(refused.innerLost(), [.fenceAndFinish(9, false)], "its own number is kept")
	}

	func testAStopEndsOnceAndIsAnsweredOnlyWhenAsked() {
		var asked = started()
		_ = asked.receiveParent(line: "PAUSE")
		XCTAssertEqual(asked.receiveParent(line: "STOP"), [.send(.stop)], "before the order in progress")
		XCTAssertEqual(asked.inFlight, .stop)
		for line in ["STOP", "PAUSE", "RESUME", "PING 1", "?"] { XCTAssertEqual(asked.receiveParent(line: line), [], line) }
		XCTAssertEqual(asked.receiveInner(.transported(paused)), [], "a late answer")
		XCTAssertEqual(asked.receiveInner(.failed(9)), [])
		XCTAssertEqual(asked.receiveInner(.fenced), [.publish("STOPPED"), .finish(success)])

		var closed = started()
		XCTAssertEqual(closed.receiveParentEOF(), [.send(.stop)])
		XCTAssertEqual(closed.receiveInner(.fenced), [.finish(success)], "nobody is left to answer")
		var both = started()
		_ = both.receiveParent(line: "STOP")
		XCTAssertEqual(both.receiveParentEOF(), [])
		XCTAssertEqual(both.receiveInner(.fenced), [.finish(success)])
	}

	func testAWordItDoesNotKnowEndsTheSessionWithItsOwnNumber() {
		for line in ["", "pause", "PAUSE ", "PING", "PING ", "PING x", "PING 1 2", "PING  1", "PONG 1", "MALFORMED"] {
			var machine = started()
			XCTAssertEqual(machine.receiveParent(line: line), [.send(.stop)], line)
			XCTAssertEqual(machine.receiveInner(.fenced), [.finish(malformed)], line)
		}
		var early = LeaseOuterStateMachine(initialMode: active)
		_ = early.start()
		XCTAssertEqual(early.receiveParent(line: "PING 1"), [.send(.stop)], "a heartbeat before the session is ready")
		XCTAssertEqual(early.innerLost(), [.fenceAndFinish(malformed, false)])
		var busy = started()
		_ = busy.receiveParent(line: "PAUSE")
		XCTAssertEqual(busy.receiveParent(line: "PING 1"), [.send(.stop)], "a heartbeat during an order")
	}

	func testALostSessionKeepsWhatWasAsked() {
		var alone = started()
		XCTAssertEqual(alone.innerLost(), [.fenceAndFinish(failed, false)])
		var asked = started()
		_ = asked.receiveParent(line: "STOP")
		XCTAssertEqual(asked.innerLost(), [.fenceAndFinish(success, true)], "the stop is still answered")
		_ = asked.receiveParentEOF()
		XCTAssertEqual(asked.innerLost(), [.fenceAndFinish(success, false)])
		var closed = started()
		_ = closed.receiveParentEOF()
		XCTAssertEqual(closed.innerLost(), [.fenceAndFinish(success, false)])
	}

	func testAnOrderHasItsOwnTime() {
		var deadline = LeasePrivateCommandDeadline()
		XCTAssertFalse(deadline.isExpired(at: .greatestFiniteMagnitude), "no order, no limit")
		deadline.arm(for: .setMode(active), now: 100)
		XCTAssertEqual(deadline.deadline, 102.5)
		XCTAssertFalse(deadline.isExpired(at: 102.4))
		XCTAssertTrue(deadline.isExpired(at: 102.5))
		deadline.arm(for: .stop, now: 100)
		XCTAssertEqual(deadline.deadline, 103.75)
		deadline.clear()
		XCTAssertFalse(deadline.isExpired(at: 1000))
	}
}
