// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreLaunchctlTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Launchctl Tests
// DESCRIPTION:
// The launchctl runner while the rest of the process lives: other threads open
// files, signals arrive, a descriptor is lost. Its answer stays the program's
// own, a program it cannot listen to is ended, and it takes nothing from others.
// A script of the test stands for launchctl.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreLaunchctlTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Answer = (status: Int32, bytes: Data, timedOut: Bool)
	private var folder: URL!

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { if let folder { try FileManager.default.removeItem(at: folder) } }

	private func program(_ script: String) throws -> String {
		let path = folder.appendingPathComponent("program").path
		try ("#!/bin/sh\n" + script + "\n").write(toFile: path, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(path, 0o755), 0)
		return path
	}
	/// Runs the program; `started` gets the two ends of its pipe right before it starts.
	private func run(_ path: String, _ arguments: [String] = [], timeout: TimeInterval = 20,
					 started: @escaping (_ reading: Int32, _ writing: Int32) -> Void = { _, _ in }) throws -> Answer {
		var asked = 0
		let before = Self.pipes()
		return try OwnedRuntimeCoreLaunchctl.fixtureChild(path: path, arguments: arguments, timeout: timeout) { _, _ in
			asked += 1
			guard asked == 2 else { return }
			let ends = Self.pipes().filter { end in !before.contains { $0.number == end.number } }
			XCTAssertEqual(ends.count, 2)
			guard let reading = ends.first(where: { !$0.writes }), let writing = ends.first(where: { $0.writes }) else { return XCTFail("no pipe") }
			started(reading.number, writing.number)
		}
	}
	private static func pipes() -> [(number: Int32, writes: Bool)] {
		possibleDescriptors().compactMap { number in
			var value = stat()
			guard fstat(number, &value) == 0, value.st_mode & mode_t(S_IFMT) == mode_t(S_IFIFO) else { return nil }
			return (number, fcntl(number, F_GETFL) & O_ACCMODE == O_WRONLY)
		}
	}
	/// Whether this is still the writing end of a pipe: another file may take the number as soon as it is free.
	private static func isWriting(_ number: Int32) -> Bool { pipes().contains { $0.number == number && $0.writes } }
	private func text(_ answer: Answer) -> String { String(decoding: answer.bytes, as: UTF8.self) }

	// ====================================
	// ===== 1.1) Files of others =====
	// ====================================

	/// Its writing end is closed once, at the start: whoever gets that number next keeps it.
	func testAFileOpenedMeanwhileUnderItsFormerNumberStaysOpen() throws {
		let go = folder.appendingPathComponent("go").path
		let path = try program("while [ ! -e \"$1\" ]; do sleep 0.02; done; echo done")
		let opened = DispatchSemaphore(value: 0)
		var others: [Int32] = [], former: Int32 = -1
		let answer = try run(path, [go]) { _, writing in
			former = writing
			Thread.detachNewThread {
				while Self.isWriting(writing) { usleep(LauncherTimings.testFastPoll.microseconds) }
				while !others.contains(writing), others.count <= writing { others.append(Darwin.open("/dev/null", O_RDONLY)) }
				XCTAssertTrue(FileManager.default.createFile(atPath: go, contents: nil))
				opened.signal()
			}
		}
		// Without its pipe nothing was started: the test has failed already, and would wait for ever.
		guard former >= 0 else { return }
		opened.wait()
		defer { others.forEach { _ = Darwin.close($0) } }
		XCTAssertEqual(text(answer), "done\n")
		XCTAssertTrue(others.contains(former))
		for number in others { XCTAssertNotEqual(fcntl(number, F_GETFD), -1, "\(number)") }
	}

	/// The number 3 is the first one after the standard streams: it serves like any other.
	func testTheFirstNumberAfterTheStreamsServesToo() throws {
		openSystemQueues()
		let path = try program("echo done")
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		let third = STDERR_FILENO + 1
		// Earlier tests of this process may still hold files above 64: as many more numbers are tried.
		let others = Int32(openFileCount())
		// Every number up to 64 is taken; the program finds what it needs above, or the number 3 and one less.
		var taken: [Int32] = []
		while true { let next = Darwin.open("/dev/null", O_RDONLY); if next < 0 || next >= 64 { Darwin.close(next); break }; taken.append(next) }
		defer { taken.forEach { _ = Darwin.close($0) } }
		func works(limit: Int32, freeingTheThird: Bool = false) throws -> Bool {
			let saved = fcntl(third, F_DUPFD, 128 + others)
			XCTAssertGreaterThanOrEqual(saved, 0)
			var tight = former, asked = 0
			tight.rlim_cur = rlim_t(limit)
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &tight), 0)
			let answer = try? OwnedRuntimeCoreLaunchctl.fixtureChild(path: path, arguments: [], timeout: 20) { _, _ in
				asked += 1
				if asked == 1 && freeingTheThird { Darwin.close(third) }
			}
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
			XCTAssertEqual(Darwin.dup2(saved, third), third)
			Darwin.close(saved)
			return answer?.status == 0
		}
		let least = try XCTUnwrap(try (65...110 + others).first { try works(limit: $0) })
		XCTAssertTrue(try works(limit: least - 1, freeingTheThird: true))
	}

	// =======================================
	// ===== 1.2) An answer lost =====
	// =======================================

	/// What cannot be read is no answer: the program is ended at once instead of waited for.
	func testAProgramThatCannotBeListenedToIsEnded() throws {
		let directory = Darwin.open(folder.path, O_RDONLY)
		defer { Darwin.close(directory) }
		let path = try program("echo begun; exec sleep 3")
		let answer = try run(path) { reading, writing in
			Thread.detachNewThread {
				while Self.isWriting(writing) { usleep(LauncherTimings.testFastPoll.microseconds) }
				Darwin.dup2(directory, reading)
			}
		}
		XCTAssertTrue(answer.timedOut)
	}

	#if os(Linux)
	/// Only Linux refuses to wait on more numbers than a process may have: with none allowed, the wait itself fails.
	func testAProgramItCannotWaitForIsEnded() throws {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		let begun = folder.appendingPathComponent("begun").path
		let path = try program("echo > '\(begun)'; exec sleep 1")
		let answer = try run(path) { _, _ in
			Thread.detachNewThread {
				let deadline = ProcessInfo.processInfo.systemUptime + 10
				while access(begun, F_OK) != 0 && ProcessInfo.processInfo.systemUptime < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
				var none = former
				none.rlim_cur = 0
				setrlimit(RLIMIT_NOFILE, &none)
			}
		}
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
		XCTAssertTrue(answer.timedOut)
	}
	#endif

	// ====================================
	// ===== 1.3) Signals arriving =====
	// ====================================

	/// Sends this thread a harmless signal again and again while the body runs.
	private func signalled<T>(every pause: useconds_t, _ body: () throws -> T) rethrows -> T {
		let former = signal(SIGUSR1) { _ in }
		XCTAssertEqual(siginterrupt(SIGUSR1, 1), 0, "a call it interrupts is not begun again by the system")
		defer { siginterrupt(SIGUSR1, 0); signal(SIGUSR1, former) }
		let target = pthread_self(), over = NSLock(), done = DispatchSemaphore(value: 0)
		over.lock()
		Thread.detachNewThread {
			while !over.try() { pthread_kill(target, SIGUSR1); if pause > 0 { usleep(pause) } }
			over.unlock(); done.signal()
		}
		defer { over.unlock(); done.wait() }
		return try body()
	}

	func testSignalsWhileItWaitsDoNotChangeTheAnswer() throws {
		let path = try program("echo begun; sleep 0.3; echo done; exit 4")
		let answer = try signalled(every: 2000) { try run(path) }
		XCTAssertFalse(answer.timedOut)
		XCTAssertEqual(answer.status, 4)
		XCTAssertEqual(text(answer), "begun\ndone\n")
	}

	func testSignalsWhileAKilledProgramIsCollectedLeaveNoChild() throws {
		let path = try program("trap '' TERM; echo $$; while :; do sleep 0.05; done")
		for round in 0..<4 {
			let answer = try? signalled(every: 0) { try run(path, timeout: 0.1) }
			XCTAssertEqual(answer?.timedOut, true, "round \(round)")
			// Too slow to say its number, the program tells nothing more: the next round will.
			guard let answer, let child = Int32(text(answer).trimmingCharacters(in: .newlines)) else { continue }
			var status: Int32 = 0
			XCTAssertEqual(waitpid(child, &status, WNOHANG), -1, "the program was collected")
		}
	}

	// ======================================
	// ===== 1.4) The time it takes =====
	// ======================================

	/// The end of the program is taken by the system: that is told at once, not after the whole grace.
	func testAnEndTakenByTheSystemAfterTheRequestIsToldAtOnce() throws {
		let path = try program("exec sleep 30")
		let former = signal(SIGCHLD, SIG_DFL)
		defer { signal(SIGCHLD, former) }
		var quickest = TimeInterval.infinity
		// A busy computer may slow some of these down, never speed one up.
		for _ in 0..<20 where quickest >= 0.25 {
			var asked = 0
			let started = ProcessInfo.processInfo.systemUptime
			XCTAssertThrowsError(try OwnedRuntimeCoreLaunchctl.fixtureChild(path: path, arguments: [], timeout: 0.05) { _, _ in
				asked += 1
				if asked == 2 { signal(SIGCHLD, SIG_IGN) }
			}) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .cleanupPending) }
			quickest = min(quickest, ProcessInfo.processInfo.systemUptime - started)
			signal(SIGCHLD, SIG_DFL)
		}
		XCTAssertLessThan(quickest, 0.25)
	}

	/// Waiting is sleeping: a program that does not end takes no processor time from the user.
	func testWaitingForAProgramToEndCostsNothing() throws {
		func used() -> TimeInterval {
			var time = timespec()
			XCTAssertEqual(clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &time), 0)
			return TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000
		}
		let path = try program("trap '' TERM; echo begun; while :; do sleep 0.05; done")
		let before = used()
		XCTAssertTrue(try run(path, timeout: 0.3).timedOut)
		XCTAssertLessThan(used() - before, 0.15)
	}

	// ======================================
	// ===== 1.5) The system's program =====
	// ======================================

	/// A program whose access list cannot be read is not taken for one without a list.
	func testAProgramLostBeforeItsRightsAreReadIsRefused() throws {
		let path = try program(":")
		let descriptor = Darwin.open(path, O_RDONLY | O_CLOEXEC)
		XCTAssertThrowsError(try OwnedRuntimeCoreLaunchctl.systemCode(path: path, descriptor: descriptor, owner: getuid(), signed: { _ in
			Darwin.close(descriptor) == 0
		})) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .protection) }
	}
#endif
}
