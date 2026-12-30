// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportChannelListTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Channel List Tests
// DESCRIPTION:
// The helper keeps a list of the meetings and of the stages it still owes something
// to. One thread is stopped again and again until it is caught in the middle of its
// change of a list: nobody else may come in or leave before that change is made.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// Read and written by a signal's handler, which may not ask for memory or for a lock.
private var isStopped: Int32 = 0
private var mayGoOn: Int32 = 0

final class VHIDReportChannelListTests: XCTestCase {
	private typealias Bench = VHIDReportStageBench
	private typealias Root = OwnedVirtualHIDDaemonReportRequestChannel.Root
	private typealias Stage = OwnedVirtualHIDDaemonReportStageOwner

	/// Does a small work on a thread of its own, each time it is asked.
	private final class Worker {
		private let ask = DispatchSemaphore(value: 0), answered = DispatchSemaphore(value: 0)
		private var over = false
		init(_ work: @escaping () -> Void) {
			Thread.detachNewThread { [self] in
				while true { ask.wait(); if over { answered.signal(); return }; work(); answered.signal() }
			}
		}
		func start() { ask.signal() }
		func answers(within seconds: Double) -> Bool { answered.wait(timeout: .now() + seconds) == .success }
		func end() { over = true; start(); XCTAssertTrue(answers(within: 20)) }
	}
	/// A system that refuses at once: nothing is opened, and what was made is still owed its end.
	private func refusing() -> OwnedVHDReportSystem {
		var system = OwnedVHDReportSystem()
		system.surroundings.users = { (501, 501) }
		system.arguments = { ["helper", VHIDReportFixture.role] }
		return system
	}

	/// - Parameters:
	///   - come: Adds one to the list, again and again, on the thread that is stopped.
	///   - other: The same for the other list: it must answer, or the thread was stopped somewhere else.
	///   - leave: Takes one from the list: it must wait.
	private func assertTheListIsWhole(_ name: String, come: @escaping () -> Void, other: @escaping () -> Void, leave: @escaping () -> Void) {
		let previous = Darwin.signal(SIGUSR2) { _ in
			isStopped = 1
			while mayGoOn == 0 { usleep(1) }
			isStopped = 0
		}
		let started = DispatchSemaphore(value: 0), ended = DispatchSemaphore(value: 0), stop = NSLock()
		var thread = pthread_self()
		stop.lock()
		Thread.detachNewThread {
			thread = pthread_self()
			started.signal()
			while !stop.try() { come() }
			ended.signal()
		}
		started.wait()
		let next = Worker(come), aside = Worker(other), last = Worker(leave)
		var caught = false, leaves = false
		for _ in 0..<20_000 where !caught {
			mayGoOn = 0
			XCTAssertEqual(pthread_kill(thread, SIGUSR2), 0)
			while isStopped == 0 { usleep(1) }
			next.start()
			var waits = !next.answers(within: 0.01)
			if waits {
				aside.start()
				let elsewhere = !aside.answers(within: 1)
				// A busy computer is slow too: the next one had all the time to come in.
				waits = !next.answers(within: 0.3)
				if waits && !elsewhere {
					caught = true
					last.start()
					leaves = last.answers(within: 0.3)
					XCTAssertFalse(leaves, "\(name) waits")
				}
				mayGoOn = 1
				if elsewhere { XCTAssertTrue(aside.answers(within: 20)) }
				if waits { XCTAssertTrue(next.answers(within: 20), "\(name): the next one then comes in") }
			}
			mayGoOn = 1
			while isStopped != 0 { usleep(1) }
		}
		if caught && !leaves { XCTAssertTrue(last.answers(within: 20), "\(name): it then leaves") }
		XCTAssertTrue(caught, "\(name): the next one waits while the list changes")
		stop.unlock()
		ended.wait()
		_ = Darwin.signal(SIGUSR2, previous)
		[next, aside, last].forEach { $0.end() }
	}

	func testAStageComesAndGoesWhenTheListIsWhole() throws {
		try Bench.with { bench in
			let (root, request, _) = try bench.fixture.meet(), stage = try bench.capture(request), system = refusing()
			XCTAssertTrue(stage.captured())
			let retirement = try XCTUnwrap(root.retire())
			assertTheListIsWhole("a stage that ends", come: { _ = Stage.capture(from: request, in: system) }, other: { _ = Root.acquire(in: system) },
								 leave: { _ = stage.retire(after: retirement) })
			XCTAssertTrue(stage.retired())
		}
	}

	func testAMeetingComesAndGoesWhenTheListIsWhole() throws {
		try Bench.with { bench in
			let (root, request, _) = try bench.fixture.meet(), system = refusing()
			assertTheListIsWhole("a meeting that ends", come: { _ = Root.acquire(in: system) }, other: { _ = Stage.capture(from: request, in: system) },
								 leave: { _ = root.retire() })
			XCTAssertTrue(root.retired())
		}
	}
}
#endif
