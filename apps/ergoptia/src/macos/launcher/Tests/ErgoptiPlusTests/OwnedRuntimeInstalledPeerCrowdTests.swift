// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstalledPeerCrowdTests.swift

// ==============================================================================
// MODULE: Owned Runtime Installed Peer Crowd Tests
// DESCRIPTION:
// Installed runtimes and Consoles taken and given back by several threads in the
// same instant: each kind keeps its owners alive in one list for the launcher.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstalledPeerCrowdTests: XCTestCase {
	private typealias Console = OwnedRuntimeUserConsoleOwner
	private static let crowd = 4
	private final class Weak { weak var owner: AnyObject?; init(_ owner: AnyObject) { self.owner = owner } }
	private var fixtures: [OwnedRuntimeInstalledPeerFixture] = []

	override func setUpWithError() throws {
		fixtures = try (0..<Self.crowd).map { _ in try OwnedRuntimeInstalledPeerFixture() }
	}
	override func tearDownWithError() throws { try fixtures.forEach { try $0.remove() }; fixtures = [] }

	/// Each thread takes its owners, waits for the others, then gives them back, all together each time.
	/// - Parameters:
	///   - rounds: How often.
	///   - several: How many owners each thread takes and gives back in a round.
	///   - take: Takes an owner in this thread's own place.
	///   - giveBack: Gives one back, and says whether nothing is left of it.
	/// - Returns: The owners taken, those refused or not given back, and those somebody still keeps.
	private func together<Owner: AnyObject>(rounds: Int, several: Int = 1, take: @escaping (Int) -> Owner?, giveBack: @escaping (Owner) -> Bool)
		-> (taken: Int, refused: Int, kept: Int) {
		let turn = NSLock(), over = DispatchSemaphore(value: 0), crowd = Self.crowd
		var arrived = 0, refused = 0, seen: [Weak] = []
		/// Waits, without falling asleep, until every thread is here.
		func meet() {
			turn.lock(); arrived += 1; let goal = (arrived + crowd - 1) / crowd * crowd; turn.unlock()
			while true { turn.lock(); let now = arrived; turn.unlock(); if now >= goal { return }; sched_yield() }
		}
		for index in 0..<crowd {
			Thread.detachNewThread {
				for _ in 0..<rounds {
					meet()
					let held = (0..<several).compactMap { _ in take(index) }
					turn.lock(); seen += held.map { Weak($0) }; refused += several - held.count; turn.unlock()
					meet()
					let left = held.filter { !giveBack($0) }.count
					turn.lock(); refused += left; turn.unlock()
				}
				over.signal()
			}
		}
		for _ in 0..<crowd { over.wait() }
		return (seen.count, refused, seen.filter { $0.owner != nil }.count)
	}

	func testRuntimesHeldTogetherAreAllKeptThenAllReleased() {
		let rounds = 80, several = 12
		let seen = together(rounds: rounds, several: several, take: { self.fixtures[$0].acquire() }, giveBack: { $0.requestRetirement(); return $0.retired() })
		XCTAssertTrue(seen == (Self.crowd * rounds * several, 0, 0), "\(seen)")
	}

	func testConsolesHeldTogetherAreAllKeptThenAllReleased() throws {
		let peers = try fixtures.map { try XCTUnwrap($0.acquire()) }
		defer { peers.forEach { $0.requestRetirement() } }
		var configuration = Console.Configuration(), session = Console.Session()
		configuration.acquire = { OpaquePointer(bitPattern: 0x10) }
		configuration.route = { _ in (getpid(), 501, "/Configuration") }
		configuration.capture = { _ in true }
		configuration.current = { _ in true }
		configuration.release = { _ in true }
		session.users = { (501, 501) }
		let seen = together(rounds: 250, take: { Console.acquire(peer: peers[$0], configuration: configuration, session: session) },
			giveBack: { $0.requestRetirement(); return $0.retired() })
		XCTAssertTrue(seen == (Self.crowd * 250, 0, 0), "\(seen)")
	}
}
#endif
