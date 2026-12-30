// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeLifecycleLockCrowdTests.swift

// ==============================================================================
// MODULE: Owned Runtime Lifecycle Lock Crowd Tests
// DESCRIPTION:
// Many lifecycle locks taken and given back by several threads in the same
// instant: the list that keeps each owner alive is one for the whole launcher.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeLifecycleLockCrowdTests: XCTestCase {
	private typealias Lock = OwnedRuntimeServiceLifecycleLock
	private final class Weak { weak var lock: Lock?; init(_ lock: Lock) { self.lock = lock } }

	/// Four threads start each round together, so that they reach the list of owners at the same time.
	func testOwnersTakenAndGivenBackTogetherAreAllKeptThenAllReleased() throws {
		let parent = try OwnedRuntimeFixtureDirectory.create(), crowd = 4, rounds = 300
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: parent)) }
		let places = (0..<crowd).map { parent.appendingPathComponent("\($0)") }
		for place in places {
			try FileManager.default.createDirectory(at: place, withIntermediateDirectories: false)
			XCTAssertTrue(try Lock.fixtureAcquire(parent: place, exclusive: true, create: true).retire())
		}
		let turn = NSLock()
		var arrived = 0, refused = 0, seen: [Weak] = []
		/// Waits, without sleeping, until every thread is here.
		func meet() {
			turn.lock(); arrived += 1; let goal = (arrived + crowd - 1) / crowd * crowd; turn.unlock()
			while true { turn.lock(); let now = arrived; turn.unlock(); if now >= goal { return } }
		}
		let over = DispatchSemaphore(value: 0)
		// Threads of their own: a pool may run fewer at once than must meet.
		for place in places {
			Thread.detachNewThread {
				for _ in 0..<rounds {
					meet()
					let held = try? Lock.fixtureAcquire(parent: place, exclusive: true)
					turn.lock()
					if let held { seen.append(Weak(held)) } else { refused += 1 }
					turn.unlock()
					meet()
					if let held, !held.retire() { turn.lock(); refused += 1; turn.unlock() }
				}
				over.signal()
			}
		}
		for _ in places { over.wait() }
		XCTAssertEqual(refused, 0)
		XCTAssertEqual(seen.count, crowd * rounds)
		XCTAssertEqual(seen.filter { $0.lock != nil }.count, 0, "an owner given back is kept by nobody")
	}
}
#endif
