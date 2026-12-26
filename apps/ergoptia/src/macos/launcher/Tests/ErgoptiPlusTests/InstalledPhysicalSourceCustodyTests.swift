// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InstalledPhysicalSourceCustodyTests.swift

// ==============================================================================
// MODULE: Installed Physical Source Custody Tests
// DESCRIPTION:
// What the bridge answers when something it holds cannot be given back, and
// when the system has no room for the pipes it needs. A clean refusal (77, 74)
// is only said when everything was given back; otherwise it is a failure (70).
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

extension InstalledPhysicalSourceBoundaryTests {
	private func role() throws -> Int32 {
		try fixture.write(.cli, "#!/bin/sh\ntrue\n")
		try fixture.recognize(.cli)
		let ended = inProcessRole { Bridge.run(self.system) }
		XCTAssertEqual(ended.said, [])
		return ended.exit
	}

	/// The files a peer holds, closed behind its back: it can then never be retired cleanly.
	private func breakPeer(_ held: Set<Int32>) {
		XCTAssertFalse(held.isEmpty)
		for descriptor in held { XCTAssertEqual(Darwin.close(descriptor), 0) }
	}

	func testAPeerThatCannotBeGivenBackIsNotACleanRefusal() throws {
		let before = openDescriptors()
		system.peer = {
			let inner = openDescriptors()
			let peer = self.fixture.acquire()
			self.breakPeer(openDescriptors().subtracting(inner))
			return peer
		}
		XCTAssertEqual(unlink(program), 0)
		XCTAssertEqual(try role(), 70)
		_ = closeKept(since: before)
	}

	func testAPeerLostAfterTheProgramWasPinnedIsNotACleanRefusal() throws {
		let before = openDescriptors()
		var held: Set<Int32> = []
		system.peer = {
			let inner = openDescriptors()
			let peer = self.fixture.acquire()
			held = openDescriptors().subtracting(inner)
			return peer
		}
		system.privateSession = { self.breakPeer(held); return 1 }
		XCTAssertEqual(try role(), 70)
		_ = closeKept(since: before)
	}

	/// The pinned program's file, found as the one file opened after the peer and before the session.
	private func imageDescriptor(_ found: @escaping (Int32) -> Int32) {
		var held: Set<Int32> = []
		system.peer = {
			let peer = self.fixture.acquire()
			held = openDescriptors()
			return peer
		}
		system.privateSession = {
			let pinned = openDescriptors().subtracting(held)
			XCTAssertEqual(pinned.count, 1)
			return found(pinned.first ?? -1)
		}
	}

	func testAProgramThatCannotBeGivenBackIsNotACleanRefusal() throws {
		let before = openDescriptors()
		imageDescriptor { XCTAssertEqual(Darwin.close($0), 0); return 1 }
		XCTAssertEqual(try role(), 70)
		_ = closeKept(since: before)
	}

	func testAProgramThatCannotBeGivenBackAfterTheConsoleIsNotACleanRefusal() throws {
		let before = openDescriptors()
		var pinned: Int32 = -1
		imageDescriptor { pinned = $0; return 0 }
		consoleStarts = false
		onStart = { XCTAssertEqual(Darwin.close(pinned), 0) }
		XCTAssertEqual(try role(), 70)
		_ = closeKept(since: before)
	}

	func testAProgramChangedBeforeTheConsoleIsAskedStartsNothing() throws {
		var consoles = 0
		let console = system.console
		system.console = { peer in consoles += 1; return console(peer) }
		system.privateSession = { XCTAssertEqual(chmod(self.program, 0o700), 0); return 0 }
		XCTAssertEqual(try role(), 77)
		XCTAssertEqual(consoles, 0)
	}

	func testAProgramChangedWhileTheConsoleWasBuiltIsNeverStarted() throws {
		for (ends, status) in [(true, Int32(77)), (false, Int32(70))] {
			let before = openDescriptors()
			let console = system.console
			system.console = { peer in
				XCTAssertEqual(chmod(self.program, 0o700), 0)
				self.consoleEnds = ends
				self.consoleFailed = !ends
				return console(peer)
			}
			XCTAssertEqual(try role(), status)
			XCTAssertEqual(asked, ["session", "stop"])
			XCTAssertEqual(closeKept(since: before) == 0, ends)
			try renew()
		}
	}

	/// Leaves the process room for exactly this many more files.
	private final class Squeeze {
		private var former = rlimit()
		private var fillers: [Int32] = []
		init(room: Int) {
			XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
			var small = former
			small.rlim_cur = 256
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &small), 0)
			while true {
				let descriptor = open("/dev/null", O_RDONLY | O_CLOEXEC)
				if descriptor < 0 { break }
				fillers.append(descriptor)
			}
			for _ in 0..<min(room, fillers.count) { Darwin.close(fillers.removeLast()) }
		}
		func release() {
			for descriptor in fillers { Darwin.close(descriptor) }
			fillers = []
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
		}
	}

	/// Room for none, one and two pipes of the three the bridge needs.
	func testNoRoomForAPipeIsSaidAndLeavesNothingOpen() throws {
		for room in [1, 3, 5] {
			for consoleFails in [false, true] {
				let before = openDescriptors()
				var squeeze: Squeeze?
				let console = system.console
				system.console = { peer in
					let built = console(peer)
					squeeze = Squeeze(room: room)
					return built
				}
				onStop = {
					squeeze?.release()
					squeeze = nil
					if consoleFails { self.consoleEnds = false; self.consoleFailed = true }
				}
				XCTAssertEqual(try role(), consoleFails ? 70 : 74, "room for \(room)")
				squeeze?.release()
				XCTAssertEqual(asked, ["session", "stop"], "room for \(room)")
				// A console that failed keeps what was held before the pipes; the pipes are closed either way.
				let pipes = openDescriptors().subtracting(before).filter { descriptor in
					var file = stat()
					return fstat(descriptor, &file) == 0 && file.st_mode & mode_t(S_IFMT) == mode_t(S_IFIFO)
				}
				XCTAssertEqual(pipes, [], "room for \(room)")
				_ = closeKept(since: before)
				try renew()
			}
		}
	}
}
#endif
