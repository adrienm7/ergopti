// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeConsoleSystemTests.swift

// ==============================================================================
// MODULE: Owned Runtime Console System Tests
// DESCRIPTION:
// What the Console asks of the system: its pipes when a call of theirs fails, what
// it reads from them, and a real child of the native owner, started from the
// installed program with the streams, the words and the lock it is meant to hold.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeConsoleSystemTests: XCTestCase {
	private typealias Console = OwnedRuntimeUserConsoleOwner
	private static let program = OwnedRuntimeInstalledPeerOwner.Image.console

	// ============================
	// ============================
	// ======= 1/ The Pipes =======
	// ============================
	// ============================

	/// A pipe is only used once each of its four settings is known to hold; otherwise both of its ends are closed.
	func testAPipeWithARefusedSettingIsClosed() throws {
		for failing in 0...4 {
			try AdministratorRoom.run(as: .sameUser) { room in
				var asked: [[Int]] = []
				let before = openDescriptors()
				room.answers([.fcntl]) { _, arguments in
					// The test's own looks at the numbers are none of the pipe's settings.
					if Int32(truncatingIfNeeded: arguments[1]) == F_GETFD { return .usual }
					asked.append([arguments[0], arguments[1]])
					return asked.count == failing + 1 ? .fails(EBADF) : .usual
				}
				var refused = false
				let pair = Console.fixturePipe(closeRefused: &refused)
				room.check(!refused, "both ends could be closed")
				room.equal(pair == nil, failing < 4, "setting \(failing)")
				room.equal(openDescriptors().subtracting(before), Set(pair ?? []), "what stays open")
				guard let pair else { return }
				let expected = [[Int(pair[0]), Int(F_GETFL)], [Int(pair[0]), Int(F_SETFD)], [Int(pair[1]), Int(F_SETFD)], [Int(pair[0]), Int(F_SETFL)]]
				room.equal(asked, expected, "the settings")
			}
		}
	}

	/// Nothing to read yet, or a signal, is no failure; anything else is.
	func testOnlyAReadThatMayBeAskedAgainIsNoFailure() throws {
		let answers: [(Int32, Bool)] = [(EINTR, true), (EAGAIN, true), (EIO, false)]
		for (error, goesOn) in answers {
			try AdministratorRoom.run(as: .sameUser) { room in
				room.answers([.read]) { _, _ in .fails(error) }
				var ended = false
				room.equal(Console.fixtureDrain(0, eof: &ended), goesOn, "error \(error)")
				room.check(!ended, "an error is no end")
			}
		}
	}

	/// An output that has ended is read no more, and the others one block at a time.
	func testAnOutputIsReadByBlocksUntilItsEnd() throws {
		var ended = true
		XCTAssertTrue(Console.fixtureDrain(-1, eof: &ended), "nothing is asked of a closed number")
		XCTAssertTrue(ended)
		var ends: [Int32] = [-1, -1], refused = false
		ends = try XCTUnwrap(Console.fixturePipe(closeRefused: &refused))
		defer { ends.forEach { Darwin.close($0) } }
		let bytes = [UInt8](repeating: 1, count: 5000)
		XCTAssertEqual(Darwin.write(ends[1], bytes, bytes.count), bytes.count)
		ended = false
		XCTAssertTrue(Console.fixtureDrain(ends[0], eof: &ended))
		XCTAssertFalse(ended)
		var rest = [UInt8](repeating: 0, count: 5000)
		XCTAssertEqual(Darwin.read(ends[0], &rest, rest.count), 5000 - 4096)
	}

	// ============================
	// ============================
	// ======= 2/ The Child =======
	// ============================
	// ============================

	/// The runtime with a shell under the Console's name, whose publisher's name is asked for through `name`.
	private static func installedShell(_ name: ((OwnedRuntimeInstalledPeerFixture) -> () -> String?)? = nil) throws
		-> (fixture: OwnedRuntimeInstalledPeerFixture, lease: OwnedRuntimeInstalledPeerOwner.ConsoleImageLease) {
		let fixture = try OwnedRuntimeInstalledPeerFixture(), place = program.program(in: fixture.runtime)
		try FileManager.default.removeItem(at: place)
		try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/sh").resolvingSymlinksInPath(), to: place)
		if let name { fixture.installation.surroundings.identifier = name(fixture) }
		return (fixture, try XCTUnwrap(fixture.acquire()?.acquireConsoleImage()))
	}
	private static func pipes() throws -> [[Int32]] {
		try (0..<3).map { _ in
			var refused = false
			return try XCTUnwrap(Console.fixturePipe(closeRefused: &refused))
		}
	}

	func testTheNativeOwnerStartsTheInstalledProgramWithItsStreamsAndTheLock() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			// The launcher leads its own session, which the native owner asks for.
			room.check(setsid() == getpid(), "a session of its own")
			let (_, lease) = try Self.installedShell(), program = Console.Program(), pipes = try Self.pipes()
			let (status, prepared) = program.prepare(lease, ["WORD=given"], [pipes[0][0], pipes[1][1], pipes[2][1]])
			room.equal(status, 0, "prepared")
			guard let child = prepared else { return room.check(false, "no child") }
			let birth = program.identity(child)
			room.check(birth.error_code == 0 && birth.process_id > 1, "\(birth)")
			let started = program.activate(child)
			room.check(started.active && started.error_code == 0, "\(started)")
			[pipes[0][0], pipes[1][1], pipes[2][1]].forEach { Darwin.close($0) }
			let script = "echo out $WORD $0; echo err >&2; /bin/ls -l /proc/$$/fd; exit\n"
			room.equal(Darwin.write(pipes[0][1], script, script.utf8.count), script.utf8.count, "the shell's orders")
			Darwin.close(pipes[0][1])
			func all(_ descriptor: Int32) -> String {
				var text = "", block = [UInt8](repeating: 0, count: 4096)
				let end = Date(timeIntervalSinceNow: 20)
				while Date() < end {
					let count = Darwin.read(descriptor, &block, block.count)
					if count == 0 { return text }
					if count > 0 { text += String(decoding: block.prefix(count), as: UTF8.self) } else { usleep(LauncherTimings.testFastPoll.microseconds) }
				}
				return text + " (never ended)"
			}
			let output = all(pipes[1][0]), errors = all(pipes[2][0])
			room.check(output.hasPrefix("out given \(lease.executablePath)\n"), output)
			room.check(output.contains(".runtime-service-lifecycle-lock"), "the child holds the lock: \(output)")
			room.equal(errors, "err\n", "its errors")
			let end = Date(timeIntervalSinceNow: 20)
			while !program.poll(child).retired && Date() < end { usleep(LauncherTimings.testFastPoll.microseconds) }
			room.check(program.destroy(child), "given back")
		}
	}

	/// The program is looked at before the lock is lent and after it: a change in between starts nothing.
	func testAProgramThatChangesWhileItIsPreparedIsNotStarted() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			room.check(setsid() == getpid(), "a session of its own")
			var asked = 0, wrong = 0
			let (_, lease) = try Self.installedShell { fixture in
				let name = fixture.installation.surroundings.identifier
				return { asked += 1; return asked == wrong ? "another" : name() }
			}
			let program = Console.Program(), pipes = try Self.pipes(), streams = [pipes[0][0], pipes[1][1], pipes[2][1]]
			func prepare(wrong call: Int) -> Int32 {
				asked = 0; wrong = call
				let (status, prepared) = program.prepare(lease, [], streams)
				guard let child = prepared else { return status }
				program.cancel(child)
				let end = Date(timeIntervalSinceNow: 20)
				while !program.poll(child).retired && Date() < end { usleep(LauncherTimings.testFastPoll.microseconds) }
				room.check(program.destroy(child), "given back")
				return status
			}
			asked = 0
			room.check(lease.current(), "leased")
			let look = asked
			room.equal(prepare(wrong: 0), 0, "nothing changed")
			let all = asked
			room.check(look > 0 && all > 2 * look, "\(all) questions, \(look) for one look")
			room.equal(prepare(wrong: 1), ESTALE, "changed at the first look")
			room.equal(asked, 1, "nothing else is asked")
			room.equal(prepare(wrong: look + 1), EACCES, "changed as the lock is lent")
			room.equal(prepare(wrong: all), ESTALE, "changed at the last look")
			room.equal(prepare(wrong: all - look + 1), ESTALE, "changed at the start of the last look")
		}
	}

	/// The words given to a child are given back, whether it started or not.
	func testTheWordsOfAChildAreGivenBack() throws {
		#if os(Linux)
		try AdministratorRoom.run(as: .sameUser) { room in
			let (_, lease) = try Self.installedShell()
			lease.requestRetirement()
			let program = Console.Program(), pipes = try Self.pipes(), times = 5_000
			func memory() -> Int {
				let pages = (try? String(contentsOfFile: "/proc/self/statm", encoding: .utf8))?.split(separator: " ")[5]
				return (pages.flatMap { Int($0) } ?? 0) * Int(getpagesize())
			}
			// The program's own path is one word, the environment another: neither may stay.
			func grown(_ words: [String]) -> Int {
				let before = memory()
				for _ in 0..<times { _ = program.prepare(lease, words, [pipes[0][0], pipes[1][1], pipes[2][1]]) }
				return memory() - before
			}
			let word = "WORD=" + String(repeating: "x", count: lease.executablePath.utf8.count)
			_ = grown([word])
			let path = grown([]), environment = grown([word]), limit = times * lease.executablePath.utf8.count / 2
			room.check(path < limit, "the path stayed: \(path) of \(limit)")
			room.check(environment < limit, "the environment stayed: \(environment) of \(limit)")
		}
		#else
		throw XCTSkip("the memory of a process is counted as Linux shows it")
		#endif
	}
}
#endif
