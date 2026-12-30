// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverWaitTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Wait Tests
// DESCRIPTION:
// The daemon is busy, slow, or gone in the middle of a word. The helper waits only
// for the socket it holds, looks at everything again around each wait, and never
// takes an end or an error for an answer.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverWaitTests: XCTestCase {
	private typealias Scene = VHIDReportObserverScene
	/// The looks of a report that is there at once, and of one wait: twice before, twice after, twice before the next try.
	private static let looksOfOneReport = 57, looksOfOneWait = 8
	/// The looks that end the first try to read, the wait after it, and the one before the answer is written.
	private static let beforeReading = 42, beforeWaiting = 46, beforeAnswering = 52
	private let good = VHIDReportFixture.status([1, 1, 0, 1, 1])

	// ===========================
	// ===== A silent daemon =====
	// ===========================

	func testADaemonThatSpeaksLaterIsWaitedForOnce() throws {
		try Scene.play { scene in
			scene.words = Data()
			scene.atLook = { if $0 == Self.beforeWaiting { scene.end?.send(self.good) } }
			XCTAssertEqual(try scene.look(), "report")
			XCTAssertEqual(scene.looks, Self.looksOfOneReport + Self.looksOfOneWait)
			XCTAssertEqual(scene.now().answered, 13)
		}
	}

	/// The first byte comes alone: only the rest of its word is read after it.
	func testAWordMayBeCutAnywhere() throws {
		for length in [1, 2, 3, 4, 5, 13, 22] {
			try Scene.play { scene in
				scene.words = good.prefix(length)
				var rest: Data? = good.dropFirst(length)
				var seen = 0
				scene.atLook = { now in
					// Everything was read, and the helper asks for more.
					guard now > Self.beforeReading, scene.now().unread == 0, let more = rest else { return }
					seen += 1
					if seen == 6 { rest = nil; scene.end?.send(more + self.good) }
				}
				XCTAssertEqual(try scene.look(), "report", "\(length)")
				XCTAssertEqual(scene.end?.receive(14, within: 0), VHIDReportFixture.acknowledgment, "\(length)")
			}
		}
	}

	func testRightsLostWhileItWaitsAreMissedAtOnce() throws {
		for number in 43...50 {
			try Scene.play { scene in
				scene.words = Data()
				scene.atLook = { if $0 == number { scene.fixture.users = (501, 501); scene.end?.send(self.good) } }
				XCTAssertEqual(try scene.look(), "unavailable authority", "\(number)")
				XCTAssertEqual(scene.looks, number, "\(number)")
				XCTAssertEqual(scene.now().answered, 0, "\(number)")
			}
		}
	}

	/// A signal that wakes the wait is neither an answer nor an error.
	func testASignalDuringTheWaitChangesNothing() throws {
		var action = sigaction(), usual = sigaction()
		action.__sigaction_u.__sa_handler = { _ in }
		XCTAssertEqual(sigaction(SIGUSR2, &action, &usual), 0)
		defer { XCTAssertEqual(sigaction(SIGUSR2, &usual, nil), 0) }
		try Scene.play { scene in
			scene.fixture.system.clock = { 1 } // Time stands still: only the daemon ends the wait.
			scene.words = Data()
			let over = DispatchSemaphore(value: 0), ended = DispatchGroup()
			var signals = 0
			scene.atLook = { now in
				guard now == Self.beforeReading else { return }
				let helper = pthread_self()
				DispatchQueue.global().async(group: ended) {
					// Fifty of them, one every millisecond, against waits of twenty.
					while signals < 50 { pthread_kill(helper, SIGUSR2); signals += 1; usleep(LauncherTimings.testFastPoll.microseconds) }
					scene.end?.send(self.good)
					over.signal()
				}
			}
			XCTAssertEqual(try scene.look(), "report")
			ended.wait()
			XCTAssertEqual(over.wait(timeout: .now()), .success, "it waited for the daemon, whatever woke it")
		}
	}

	/// The system refuses to wait at all. Some systems never do, and the daemon is then heard.
	func testAWaitTheSystemRefusesIsAnError() throws {
		var usual = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &usual), 0)
		var none = usual, item = pollfd(fd: 0, events: Int16(POLLIN), revents: 0)
		none.rlim_cur = 0
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &none), 0)
		let refused = Darwin.poll(&item, 1, 0) < 0
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &usual), 0)
		try Scene.play { scene in
			scene.words = Data()
			scene.atLook = { now in
				guard now == Self.beforeWaiting else { return }
				XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &none), 0)
				scene.afterwards = { XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &usual), 0); scene.end?.send(self.good) }
			}
			let answer = try scene.look()
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &usual), 0)
			XCTAssertEqual(answer, refused ? "unavailable transport" : "report")
			if refused { XCTAssertEqual(scene.looks, Self.beforeWaiting + 2, "the looks after the wait, and no more") }
		}
	}

	// ==============================
	// ===== A daemon that ends =====
	// ==============================

	/// It speaks and hangs up while the helper waits: what it said is not read any more.
	func testADaemonThatHangsUpDuringTheWaitIsLeft() throws {
		try Scene.play { scene in
			scene.words = Data()
			scene.atLook = { if $0 == Self.beforeWaiting { scene.end?.send(self.good); scene.end?.close() } }
			XCTAssertEqual(try scene.look(), "unavailable transport")
			XCTAssertEqual(scene.looks, Self.beforeWaiting + 2)
			XCTAssertEqual(scene.sights.last?.unread, good.count)
		}
	}

	/// The end of the connection is no word, whatever number the last error had.
	func testAnEndOrAnErrorIsNeverWaitedFor() throws {
		for last in [0, EAGAIN, EINTR] {
			for unread in [false, true] {
				try Scene.play { scene in
					scene.words = Data()
					scene.atLook = { now in
						guard now == Self.beforeReading else { return }
						// A daemon that leaves without having read everything breaks the connection instead of ending it.
						if unread, let first = scene.sockets.first { XCTAssertEqual(Darwin.write(first, "a", 1), 1) }
						scene.end?.close()
						errno = last
					}
					XCTAssertEqual(try scene.look(), "unavailable transport", "\(last) \(unread)")
					XCTAssertEqual(scene.looks, Self.beforeReading + 2, "\(last) \(unread)")
				}
			}
		}
	}

	// ======================
	// ===== The answer =====
	// ======================

	private func fill(_ descriptor: Int32) -> Int {
		var count = 0
		for size in [4096, 1] {
			let bytes = [UInt8](repeating: 0, count: size)
			while true { let written = Darwin.write(descriptor, bytes, size); guard written > 0 else { break }; count += written }
		}
		XCTAssertTrue(errno == EAGAIN || errno == EWOULDBLOCK)
		return count
	}

	/// The connection is full: the helper waits for room, and its answer then comes whole.
	func testAnAnswerWaitsForRoom() throws {
		try Scene.play { scene in
			var filled = 0, taken = Data()
			scene.atLook = { now in
				if now == Self.beforeAnswering, let first = scene.sockets.first { filled = self.fill(first) }
				// The wait before the second try.
				if now == Self.beforeAnswering + 4, let end = scene.end { taken = end.receive(filled) }
			}
			XCTAssertEqual(try scene.look(), "report")
			XCTAssertEqual(scene.looks, Self.looksOfOneReport + Self.looksOfOneWait)
			XCTAssertGreaterThan(filled, 0)
			XCTAssertEqual(taken.count, filled)
			XCTAssertEqual(scene.end?.receive(14, within: 0), VHIDReportFixture.acknowledgment)
		}
	}

	/// Where the system takes a part of the answer, the rest follows and nothing is said twice.
	func testAnAnswerMayLeaveInPieces() throws {
		try Scene.play { scene in
			var filled = 0, taken = Data()
			scene.atLook = { now in
				guard now >= Self.beforeAnswering, let first = scene.sockets.first, let end = scene.end else { return }
				if now == Self.beforeAnswering { filled = self.fill(first) } else if now % 4 == 0 { taken += end.receive(5, within: 0) }
			}
			scene.fixture.system.clock = { 1 }
			// A few bytes of room at a time may never be enough for some systems: then there is room for all.
			let small = scene.atLook
			scene.atLook = { now in
				if now < 200 { small?(now) } else if now == 200, let end = scene.end { taken += end.receive(filled + 13, within: 0) }
			}
			XCTAssertEqual(try scene.look(), "report")
			taken += scene.end?.receive(filled + 14, within: 0) ?? Data()
			XCTAssertEqual(taken.count, filled + 13)
			XCTAssertEqual(taken.suffix(13), VHIDReportFixture.acknowledgment)
		}
	}

	func testAnAnswerThatCannotLeaveIsNoReport() throws {
		let usual = signal(SIGPIPE, SIG_DFL)
		defer { signal(SIGPIPE, usual) }
		for last in [0, EAGAIN, EINTR] {
			try Scene.play { scene in
				// The daemon's end has gone: without the helper's care, the system would end the whole program.
				signal(SIGPIPE, SIG_DFL)
				scene.atLook = { now in
					guard now == Self.beforeAnswering, let first = scene.sockets.first else { return }
					XCTAssertEqual(Darwin.shutdown(first, SHUT_WR), 0)
					errno = last
				}
				XCTAssertEqual(try scene.look(), "unavailable transport", "\(last)")
				XCTAssertEqual(scene.looks, Self.beforeAnswering + 2, "\(last)")
			}
		}
	}
}
#endif
