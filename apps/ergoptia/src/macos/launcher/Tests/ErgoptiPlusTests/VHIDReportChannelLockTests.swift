// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportChannelLockTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Lock Tests
// DESCRIPTION:
// The helper listens for a withdrawal while it works, so its meeting and its stage
// are asked from two threads. One question waits for the other to be over, none is
// left waiting for ever, and whoever is owed something is never forgotten.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportChannelLockTests: XCTestCase {
	private typealias Bench = VHIDReportStageBench
	private typealias Root = OwnedVirtualHIDDaemonReportRequestChannel.Root
	private typealias Stage = OwnedVirtualHIDDaemonReportStageOwner

	/// Stops the one thread that is made to wait in the middle of its question.
	private final class Gate {
		private let lock = NSLock(), inside = DispatchSemaphore(value: 0), open = DispatchSemaphore(value: 0)
		private var held: Thread?
		func pass() {
			lock.lock(); let stops = held === Thread.current; if stops { held = nil }; lock.unlock()
			if stops { inside.signal(); open.wait() }
		}
		/// This question stops in the middle; the other must not answer before it is let go.
		func assertWaits(_ name: String, _ first: @escaping () -> Void, _ second: @escaping () -> Void) {
			let ended = DispatchGroup(), answered = DispatchSemaphore(value: 0)
			ended.enter()
			Thread.detachNewThread { [self] in
				lock.lock(); held = Thread.current; lock.unlock()
				first(); ended.leave()
			}
			XCTAssertEqual(inside.wait(timeout: .now() + 20), .success, name)
			Thread.detachNewThread { second(); answered.signal() }
			XCTAssertEqual(answered.wait(timeout: .now() + 0.15), .timedOut, "\(name) waits")
			open.signal()
			XCTAssertEqual(answered.wait(timeout: .now() + 20), .success, "\(name) then answers")
			XCTAssertEqual(ended.wait(timeout: .now() + 20), .success, name)
		}
	}
	/// Each question is asked by another thread than the last one.
	private func assertLeavesNobodyWaiting(_ questions: [(String, () -> Void)]) {
		for (name, question) in questions {
			let answered = DispatchSemaphore(value: 0)
			Thread.detachNewThread { question(); answered.signal() }
			XCTAssertEqual(answered.wait(timeout: .now() + 20), .success, "before \(name) somebody kept the lock")
		}
	}

	func testTheStageAnswersOneQuestionAtATime() throws {
		let questions: [(String, (Stage, Root.Retirement) -> Void)] = [
			("captured", { stage, _ in _ = stage.captured() }), ("retired", { stage, _ in _ = stage.retired() }),
			("retire", { stage, retirement in XCTAssertTrue(stage.retire(after: retirement)) }),
		]
		for (name, question) in questions {
			try Bench.with { bench in
				let (stage, retirement) = try bench.held(), gate = Gate()
				bench.always { gate.pass() }
				gate.assertWaits(name, { _ = stage.captured() }, { question(stage, retirement) })
				bench.never()
				assertLeavesNobodyWaiting([("captured", { _ = stage.captured() }), ("retired", { _ = stage.retired() }), ("retire", { _ = stage.retire(after: retirement) }),
										   ("the end", { _ = stage.retired() })])
			}
		}
	}

	func testTheMeetingAnswersOneQuestionAtATime() throws {
		let questions: [(String, Bool, (Root, Root.Request?) -> Void)] = [
			("current", true, { root, _ in _ = root.current() }), ("withdrawn", true, { _, request in _ = request?.withdrawn() }),
			("retired", true, { root, _ in _ = root.retired() }), ("retire", true, { root, _ in XCTAssertNotNil(root.retire()) }),
			// Said once already: the second word is refused without any other question.
			("send", true, { root, _ in XCTAssertFalse(root.send(observation: .unavailable(.stopped))) }),
			// The request is late: it is refused without any other question.
			("receiveRequest", false, { root, _ in XCTAssertNil(root.receiveRequest()) }),
		]
		for (name, met, question) in questions {
			try Bench.with { bench in
				try bench.fixture.openMeeting()
				let root = try offMainThread { [system = bench.fixture.system] in Root.acquire(in: system) }
				let end = try XCTUnwrap(bench.fixture.meeting).accept(), gate = Gate()
				var request: Root.Request?
				if met {
					end.send(bench.fixture.word(1))
					request = try XCTUnwrap(root.receiveRequest())
					XCTAssertTrue(root.send(observation: .unavailable(.stopped)))
				}
				XCTAssertTrue(root.current())
				bench.fixture.peer = { gate.pass(); return $0 }
				bench.fixture.wait(seconds: 3)
				gate.assertWaits(name, { _ = root.current() }, { question(root, request) })
				bench.fixture.peer = { $0 }
				assertLeavesNobodyWaiting([
					("current", { _ = root.current() }), ("withdrawn", { _ = request?.withdrawn() }), ("receiveRequest", { _ = root.receiveRequest() }),
					("send", { _ = root.send(observation: .unavailable(.stopped)) }), ("retired", { _ = root.retired() }),
					("retire", { _ = root.retire() }), ("the end", { _ = root.retired() }),
				])
			}
		}
	}

	// ====================================
	// ===== Who is owed something =====
	// ====================================

	private struct Known<Owner: AnyObject> { weak var owner: Owner? }
	/// A system that refuses at once: nothing is opened, and what was made is still owed its end.
	private func refusing() -> OwnedVHDReportSystem {
		var system = OwnedVHDReportSystem()
		system.surroundings.users = { (501, 501) }
		system.arguments = { ["helper", VHIDReportFixture.role] }
		return system
	}
	/// Several threads do this at once, each this many times.
	private func together(_ times: Int, _ body: @escaping (Int) -> Void) {
		let ended = DispatchGroup(), ready = DispatchSemaphore(value: 0), threads = 4
		for thread in 0..<threads {
			ended.enter()
			Thread.detachNewThread { ready.wait(); for each in 0..<times { body(thread * times + each) }; ended.leave() }
		}
		for _ in 0..<threads { ready.signal() }
		ended.wait()
	}

	func testManyMeetingsAtOnceAreAllRememberedUntilTheirEnd() {
		let system = refusing(), lock = NSLock()
		var kept: [Known<Root>] = [], over: [Known<Root>] = []
		together(400) { each in
			let root = Root.acquire(in: system), known = Known(owner: root), ends = each % 4 != 0
			if ends { XCTAssertNotNil(root.retire()) }
			lock.lock(); if ends { over.append(known) } else { kept.append(known) }; lock.unlock()
		}
		XCTAssertEqual(kept.filter { $0.owner == nil }.count, 0, "forgotten while still owed")
		XCTAssertEqual(over.filter { $0.owner != nil }.count, 0, "kept after its end")
		kept.forEach { XCTAssertNotNil($0.owner?.retire()) }
	}

	func testManyStagesAtOnceAreAllRemembered() throws {
		try Bench.with { bench in
			let (root, request, _) = try bench.fixture.meet(), system = refusing(), lock = NSLock()
			var made: [Known<Stage>] = []
			let make = { (_: Int) in let known = Known(owner: Stage.capture(from: request, in: system)); lock.lock(); made.append(known); lock.unlock() }
			// The longer the list, the longer one of them takes to be looked for in it.
			together(8_000, make)
			weak var ended: Stage?
			do {
				let stage = try bench.capture(request)
				ended = stage
				let retirement = try XCTUnwrap(root.retire()), done = DispatchGroup()
				let start = DispatchSemaphore(value: 0), started = DispatchSemaphore(value: 0)
				var over = false
				for _ in 0..<3 {
					done.enter()
					Thread.detachNewThread {
						start.wait(); make(0); started.signal()
						while true { lock.lock(); let ends = over || made.count > 100_000; lock.unlock(); if ends { break }; make(0) }
						done.leave()
					}
				}
				// The others come at the very last question, once all is removed.
				bench.when({ !bench.exists(bench.stage) }, [{ for _ in 0..<3 { start.signal() }; for _ in 0..<3 { started.wait() } }])
				XCTAssertTrue(stage.retire(after: retirement))
				XCTAssertTrue(bench.done)
				lock.lock(); over = true; lock.unlock()
				done.wait()
			}
			XCTAssertNil(ended, "its end was heard among the others")
			XCTAssertEqual(made.filter { $0.owner == nil }.count, 0, "forgotten while still owed")
		}
	}
}
#endif
