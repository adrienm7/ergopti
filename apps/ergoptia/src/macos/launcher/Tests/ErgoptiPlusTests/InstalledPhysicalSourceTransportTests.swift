// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InstalledPhysicalSourceTransportTests.swift

// ==============================================================================
// MODULE: Installed Physical Source Transport Tests
// DESCRIPTION:
// How often the bridge asks its program to stop, and what it answers when one of
// its own pipes, or the other side of them, is lost while the program runs.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

extension InstalledPhysicalSourceBoundaryTests {
	func testAnInterfaceThatLeftStopsTheProgramOnce() throws {
		// The program counts the requests to stop, and takes some time to obey the first.
		let script = """
		n=0; i=0
		trap 'n=$((n+1))' TERM
		\(say(prepared))
		while [ $n = 0 ]; do sleep 0.02; i=$((i+1)); [ $i -gt 250 ] && exit 3; done
		i=0; while [ $i -lt 25 ]; do sleep 0.02; i=$((i+1)); done
		echo $n > terms
		\(say(retired))
		exit 0
		"""
		let (said, exit) = try run(script, react: { $0.contains("\n") ? "" : nil })
		XCTAssertEqual(exit, 0)
		XCTAssertEqual(said, [prepared, retired])
		XCTAssertEqual(text("terms"), "1\n")
	}

	func testTheProgramInheritsTheRuntimeLock() throws {
		// The lock's place among the program's descriptors, as the runtime's contract numbers it.
		let inherited = ergoptiLifecycleChildDescriptor()
		let script = "[ -e /dev/fd/\(inherited) ] && echo yes > held\n\(say(prepared, retired))"
		XCTAssertEqual(try run(script).exit, 0)
		XCTAssertEqual(text("held"), "yes\n")
	}

	func testAProgramThatCannotBeSpawnedIsRefused() throws {
		let (said, exit) = try run("true", shebang: "#!/nonexistent/shell")
		XCTAssertEqual(said, [])
		XCTAssertEqual(exit, 77)
		XCTAssertEqual(asked, ["session", "start", "stop"])
	}

	func testAProgramThatCannotBeSpawnedUnderAFailedConsoleIsNotACleanRefusal() throws {
		let before = openDescriptors()
		onStop = { self.consoleEnds = false; self.consoleFailed = true }
		XCTAssertEqual(try run("true", shebang: "#!/nonexistent/shell").exit, 70)
		XCTAssertGreaterThan(closeKept(since: before), 0, "what could not be given back is kept")
	}

	func testAConsoleThatFailsAtTheEndSpoilsASuccess() throws {
		let before = openDescriptors()
		onStop = { self.consoleEnds = false; self.consoleFailed = true }
		XCTAssertEqual(try run(say(prepared, retired)).exit, 70)
		XCTAssertGreaterThan(closeKept(since: before), 0)
	}

	func testAConsoleThatTakesItsTimeToEndIsWaitedFor() throws {
		var looks = 0
		onEnded = { looks += 1; return looks > 3 }
		XCTAssertEqual(try run(say(prepared, retired)).exit, 0)
		XCTAssertEqual(looks, 4)
	}

	/// The program is still the signed one for the console, and no longer for the process it became.
	func testAProcessThatIsNotTheSignedProgramIsNeverLetRun() throws {
		onStart = { self.fixture.guestLeaf = Data("another".utf8) }
		let (said, exit) = try run("echo yes > ran\n\(say(prepared, retired))")
		XCTAssertEqual(said, [])
		XCTAssertEqual(exit, 70)
		XCTAssertNil(text("ran"))
	}

	func testAProgramChangedJustBeforeItLeftIsNotASuccess() throws {
		let script = "\(say(prepared, retired)); sleep 0.3; exec chmod 700 '\(program)'"
		XCTAssertEqual(try run(script).exit, 70)
	}

	func testAnInterfaceThatCannotBeReadIsNotASuccess() throws {
		onStart = {
			let unreadable = open("/dev/null", O_WRONLY)
			XCTAssertEqual(dup2(unreadable, STDIN_FILENO), STDIN_FILENO)
			Darwin.close(unreadable)
		}
		XCTAssertEqual(try run("trap '' TERM\nsleep 0.3; \(say(prepared, retired))").exit, 70)
	}

	func testAnInterfaceThatStoppedListeningIsARefusalAndNotACrash() throws {
		onStart = {
			var deaf: [Int32] = [-1, -1]
			XCTAssertEqual(pipe(&deaf), 0)
			Darwin.close(deaf[0])
			XCTAssertEqual(dup2(deaf[1], STDOUT_FILENO), STDOUT_FILENO)
			Darwin.close(deaf[1])
			// As a launched program has it: a write to nobody would end the process.
			_ = Darwin.signal(SIGPIPE, SIG_DFL)
		}
		XCTAssertEqual(try run(say(prepared, retired)).exit, 70)
	}

	func testAProgramThatNeverReadsIsNotGivenWordsWithoutEnd() throws {
		var sent = false
		let (_, exit) = try run("trap '' TERM\n\(say(prepared)); sleep 1; \(say(retired))", react: { _ in
			if sent { return nil }
			sent = true
			return String(repeating: "word\n", count: 60_000)
		})
		XCTAssertEqual(exit, 70)
	}

	func testALotOfLastWordsAreAllForwarded() throws {
		let filler = #"{"kind":"key","pad":""# + String(repeating: "a", count: 900) + #""}"#
		try Data((0..<40).map { _ in filler + "\n" }.joined().utf8).write(to: folder.appendingPathComponent("flood"))
		let (said, exit) = try run("\(say(prepared)); cat flood; \(say(retired))")
		XCTAssertEqual(exit, 0)
		XCTAssertEqual(said.count, 42)
	}
}

@_silgen_name("ergopti_owned_runtime_lifecycle_child_descriptor")
private func ergoptiLifecycleChildDescriptor() -> Int32
#endif
