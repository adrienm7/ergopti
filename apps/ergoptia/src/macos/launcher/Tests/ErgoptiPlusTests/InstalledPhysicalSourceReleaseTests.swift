// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InstalledPhysicalSourceReleaseTests.swift

// ==============================================================================
// MODULE: Installed Physical Source Release Tests
// DESCRIPTION:
// What the capture bridge gives back and when: its pipes before the console is
// asked to stop, each number once, and nothing at all when the program's record
// cannot be released. And what it never lets through: a stranger, a program that
// gained a second name, a word that waited when the console failed.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

extension InstalledPhysicalSourceBoundaryTests {
	/// The pipes opened since the bridge took hold of the runtime.
	private func pipes(since before: Set<Int32>) -> [Int32] {
		openDescriptors().subtracting(before).sorted().filter { descriptor in
			var file = stat()
			return fstat(descriptor, &file) == 0 && file.st_mode & mode_t(S_IFMT) == mode_t(S_IFIFO)
		}
	}

	/// What the process had open when the bridge first asked for the runtime.
	private func noteStart(_ note: @escaping (Set<Int32>) -> Void) {
		let peer = system.peer
		system.peer = {
			note(openDescriptors())
			return peer()
		}
	}

	/// A second name for the program: its own look alone sees that, the look at its folders does not.
	private func nameTwice() {
		XCTAssertEqual(link(program, folder.appendingPathComponent("second").path), 0)
	}

	func testAPipeThatDoesNotCloseIsNotACleanRefusal() throws {
		let before = openDescriptors()
		var start: Set<Int32> = []
		noteStart { start = $0 }
		consoleStarts = false
		onStart = {
			guard let one = self.pipes(since: start).first else { return XCTFail("no pipe is open") }
			XCTAssertEqual(Darwin.close(one), 0)
		}
		XCTAssertEqual(try run("true").exit, 70)
		XCTAssertGreaterThan(closeKept(since: before), 0, "the runtime is kept")
	}

	/// The console opens files of its own while it stops: they take the numbers the bridge has just freed.
	private func endsBesideTheConsolesFiles(_ script: String, shebang: String = "#!/bin/sh", status: Int32) throws {
		var start: Set<Int32> = [], taken: [Int32] = [], leftOpen: [Int32] = [-1]
		noteStart { start = $0 }
		onStop = {
			leftOpen = self.pipes(since: start)
			for _ in 0..<8 { taken.append(open("/dev/null", O_RDONLY | O_CLOEXEC)) }
		}
		try fixture.write(.cli, "\(shebang)\n" + script + "\n")
		try fixture.recognize(.cli)
		var outputStillOpen = false
		let ended = inProcessRole {
			let exit = Bridge.run(self.system)
			outputStillOpen = fcntl(STDOUT_FILENO, F_GETFD) >= 0
			return exit
		}
		XCTAssertEqual(ended.exit, status)
		XCTAssertEqual(leftOpen, [], "every pipe is closed before the console is asked to stop")
		XCTAssertTrue(outputStillOpen)
		XCTAssertEqual(taken.count, 8)
		for descriptor in taken { XCTAssertEqual(Darwin.close(descriptor), 0, "the bridge closed a number twice") }
	}

	func testTheConsolesFilesOutliveAProgramThatEnded() throws {
		try endsBesideTheConsolesFiles(say(prepared, retired), status: 0)
	}

	func testTheConsolesFilesOutliveAProgramThatNeverWas() throws {
		try endsBesideTheConsolesFiles("true", shebang: "#!/nonexistent/shell", status: 77)
	}

	/// Runs the bridge and closes the program's pinned file behind its back, before the console is built or while it is.
	private func losingThePinnedFile(whileTheConsoleIsBuilt late: Bool) throws {
		let before = openDescriptors()
		var pinned: Int32 = -1, runtime: Set<Int32> = [], start: Set<Int32> = []
		noteStart { start = $0 }
		let peer = system.peer, console = system.console
		system.peer = {
			let owner = peer()
			runtime = openDescriptors().subtracting(start)
			return owner
		}
		system.privateSession = {
			self.asked.append("session")
			let new = openDescriptors().subtracting(start).subtracting(runtime)
			XCTAssertEqual(new.count, 1)
			pinned = new.first ?? -1
			if !late { XCTAssertEqual(Darwin.close(pinned), 0) }
			return 0
		}
		system.console = { owner in
			self.asked.append("console")
			if late { XCTAssertEqual(Darwin.close(pinned), 0) }
			return console(owner)
		}
		XCTAssertEqual(try run(say(prepared, retired)).exit, 70)
		XCTAssertEqual(asked, late ? ["session", "console", "stop"] : ["session"])
		XCTAssertGreaterThan(runtime.count, 1)
		XCTAssertEqual(runtime.subtracting(openDescriptors()), [], "the runtime is not given back after a refusal")
		_ = closeKept(since: before)
	}

	func testAPinnedFileLostBeforeTheConsoleStartsNoConsole() throws {
		try losingThePinnedFile(whileTheConsoleIsBuilt: false)
	}

	func testAPinnedFileLostWhileTheConsoleWasBuiltStartsNoConsole() throws {
		try losingThePinnedFile(whileTheConsoleIsBuilt: true)
	}

	func testAProgramWithASecondNameStartsNoConsole() throws {
		var consoles = 0
		let console = system.console
		system.console = { peer in consoles += 1; return console(peer) }
		system.privateSession = { self.nameTwice(); return 0 }
		XCTAssertEqual(try run(say(prepared, retired)).exit, 77)
		XCTAssertEqual(consoles, 0)
	}

	func testAProgramNamedTwiceWhileTheConsoleWasBuiltIsNeverStarted() throws {
		let console = system.console
		system.console = { peer in self.nameTwice(); return console(peer) }
		XCTAssertEqual(try run(say(prepared, retired)).exit, 77)
		XCTAssertEqual(asked, ["session", "stop"])
	}

	func testAProgramNamedTwiceJustBeforeItLeftIsNotASuccess() throws {
		let second = folder.appendingPathComponent("second").path
		XCTAssertEqual(try run("\(say(prepared, retired)); sleep 0.3; exec ln '\(program)' '\(second)'").exit, 70)
	}

	/// The process is a stranger. Each look takes its time, so one that was let run would have the time to show it.
	func testAStrangerIsNotLetRunEvenForAMoment() throws {
		var slow = false
		let place = fixture.installation.surroundings.path
		fixture.installation.surroundings.path = { code in
			if slow { usleep(LauncherTimings.testPoll.microseconds) }
			return place(code)
		}
		onStart = {
			self.fixture.guestLeaf = Data("another".utf8)
			slow = true
		}
		let (said, exit) = try run("echo yes > ran\n\(say(prepared, retired))")
		XCTAssertEqual(said, [])
		XCTAssertEqual(exit, 70)
		XCTAssertNil(text("ran"))
	}

	/// The file by which the system tells the end of the program is gone: its record cannot be released.
	func testAProgramWhoseRecordCannotBeReleasedKeepsEverything() throws {
		let before = openDescriptors()
		var start: Set<Int32> = [], started: Set<Int32> = [], own: Set<Int32> = [], held: Set<Int32> = []
		noteStart { start = $0 }
		let console = system.console
		system.console = { peer in
			held = openDescriptors().subtracting(start)
			return console(peer)
		}
		// The file that watches a process has no type of its own on every system: any number in use counts.
		func numbers() -> Set<Int32> { Set((0..<min(getdtablesize(), 4096)).filter { fcntl($0, F_GETFD) >= 0 }) }
		onStart = { started = numbers() }
		let guest = fixture.installation.guest
		fixture.installation.guest = { process in
			if own.isEmpty {
				own = numbers().subtracting(started)
				for descriptor in own { XCTAssertEqual(Darwin.close(descriptor), 0) }
			}
			return guest(process)
		}
		var stopped = false
		onStop = { stopped = true }
		let (said, exit) = try run(say(prepared, retired))
		XCTAssertEqual(own.count, 1, "\(own)")
		XCTAssertEqual(said, [prepared, retired])
		XCTAssertEqual(exit, 70)
		XCTAssertFalse(stopped, "the console is kept with the rest")
		XCTAssertEqual(pipes(since: before).count, 2, "the two pipes it read")
		XCTAssertGreaterThan(held.count, 0)
		XCTAssertEqual(held.subtracting(openDescriptors()), [], "every file of the runtime and of the program is still held")
		_ = closeKept(since: before)
	}

	/// The console fails in the very turn in which a word waits: the program is ended, and the word stays outside.
	func testAWordThatWaitsWhenTheConsoleFailsIsNotPassedOn() throws {
		var interface: [Int32] = [-1, -1]
		let ready = ManagedLocked(false)
		var told = false
		onStart = {
			XCTAssertEqual(pipe(&interface), 0)
			for descriptor in interface { XCTAssertEqual(fcntl(descriptor, F_SETFD, FD_CLOEXEC), 0) }
			XCTAssertEqual(dup2(interface[0], STDIN_FILENO), STDIN_FILENO)
			Darwin.close(interface[0])
		}
		let console = system.console
		system.console = { peer in
			console(peer).map { usual in
				.init(owner: usual.owner, start: usual.start, stop: usual.stop, ended: usual.ended, failed: {
					guard ready.value, !told else { return false }
					told = true
					XCTAssertEqual(Darwin.write(interface[1], "late\n", 5), 5)
					return true
				})
			}
		}
		let script = "trap '' TERM\n\(say(prepared)); read -r word; echo \"$word\" > heard; \(say(retired))"
		let (said, exit) = try run(script, react: { _ in
			ready.change { $0 = true }
			return nil
		})
		XCTAssertEqual(Darwin.close(interface[1]), 0)
		XCTAssertTrue(told)
		XCTAssertEqual(exit, 70)
		XCTAssertEqual(said, [prepared])
		XCTAssertNil(text("heard"))
	}

	/// The listeners of the stop signals keep files of the system for good: a first run has them made.
	func testNoRoomForTheThirdPipeIsSaidAndLeavesNothingOpen() throws {
		XCTAssertEqual(try run(say(prepared, retired)).exit, 0)
		var refused: [Int] = []
		let rooms = 16
		for room in 0..<rooms {
			for consoleFails in [false, true] {
				try renew()
				let before = openDescriptors()
				var former = rlimit(), fillers: [Int32] = [], start: Set<Int32> = []
				noteStart { start = $0 }
				func release() {
					guard !fillers.isEmpty else { return }
					for descriptor in fillers { Darwin.close(descriptor) }
					fillers = []
					XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
				}
				let console = system.console
				system.console = { peer in
					let built = console(peer)
					XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
					var small = former
					small.rlim_cur = 256
					XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &small), 0)
					while case let descriptor = open("/dev/null", O_RDONLY | O_CLOEXEC), descriptor >= 0 { fillers.append(descriptor) }
					for _ in 0..<min(room, fillers.count) { Darwin.close(fillers.removeLast()) }
					return built
				}
				consoleStarts = false
				onStart = { release() }
				var left: [Int32] = []
				onStop = {
					left = self.pipes(since: start)
					release()
					if consoleFails { self.consoleEnds = false; self.consoleFailed = true }
				}
				let exit = try run("true").exit
				release()
				XCTAssertEqual(left, [], "room for \(room)")
				if !asked.contains("start") {
					XCTAssertEqual(exit, consoleFails ? 70 : 74, "room for \(room)")
					if !consoleFails { refused.append(room) }
				}
				_ = closeKept(since: before)
			}
		}
		XCTAssertGreaterThanOrEqual(refused.count, 6, "none, one and two pipes of the three were tried")
		XCTAssertLessThan(refused.count, rooms, "with room enough the console is started")
	}
}
#endif
