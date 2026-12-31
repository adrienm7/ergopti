// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InstalledPhysicalSourcePaceTests.swift

// ==============================================================================
// MODULE: Installed Physical Source Pace Tests
// DESCRIPTION:
// How the capture bridge spends its time: a word passes at once and not at the
// next turn of a clock, a quiet or a leaving program costs no processor, and an
// interface that writes without end is stopped while the program still runs.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

extension InstalledPhysicalSourceBoundaryTests {
	/// The processor time of the bridge between the start of its console and its end; its clock is the thread's own.
	private func work(_ script: String, react: @escaping (String) -> String? = { _ in nil }) throws -> (exit: Int32, seconds: Double) {
		func now() -> Double {
			var time = timespec()
			XCTAssertEqual(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time), 0)
			return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
		}
		var began = 0.0, ended = 0.0
		onStart = { began = now() }
		onStop = { ended = now() }
		let exit = try run(script, react: react).exit
		return (exit, ended - began)
	}

	func testAWordPassesAtOnceInBothDirections() throws {
		// The program thinks for a moment: its answer never falls in the turn that handed it the word. It counts
		// instead of sleeping: to start another program each time would cost a busy Mac more than the wait looked for.
		var times: [Double] = [], asked = 0.0, answers = 0
		let rounds = 40
		let script = """
		\(say(prepared))
		while read -r word; do [ "$word" = end ] && break; i=0; while [ $i -lt 1000 ]; do i=$((i + 1)); done; echo '{"kind":"answer"}'; done
		\(say(retired))
		"""
		let (_, exit) = try run(script, react: { said in
			let now = ProcessInfo.processInfo.systemUptime, seen = said.components(separatedBy: "answer").count - 1
			if seen == answers && asked > 0 { return nil }
			if asked > 0 { times.append(now - asked) }
			answers = seen
			asked = ProcessInfo.processInfo.systemUptime
			return times.count < rounds ? "word\n" : "end\n"
		})
		XCTAssertEqual(exit, 0)
		XCTAssertEqual(times.count, rounds)
		// The bridge looks up every 25 ms by itself: a word that waited for that would take as long each time, the
		// fastest one too.
		XCTAssertLessThan(times.min() ?? .infinity, 0.015, "\(times.sorted())")
	}

	func testAQuietProgramCostsNoProcessor() throws {
		let (exit, seconds) = try work("\(say(prepared)); sleep 1; \(say(retired))")
		XCTAssertEqual(exit, 0)
		XCTAssertLessThan(seconds, 0.3)
	}

	func testAProgramThatClosedItsOutputCostsNoProcessor() throws {
		for closed in ["1>&-", "2>&-"] {
			let script = closed == "1>&-" ? "\(say(prepared, retired)); exec 1>&-; sleep 1" : "exec 2>&-; \(say(prepared)); sleep 1; \(say(retired))"
			let (exit, seconds) = try work(script)
			XCTAssertEqual(exit, 0, closed)
			XCTAssertLessThan(seconds, 0.3, closed)
			try renew()
		}
	}

	func testAProgramSlowToStopCostsNoProcessor() throws {
		let script = "trap 'sleep 1; \(say(retired).replacingOccurrences(of: "'", with: "'\"'\"'")); exit 0' TERM\n\(say(prepared))\nwhile :; do sleep 0.02; done"
		let (exit, seconds) = try work(script, react: { $0.contains("\n") ? "" : nil })
		XCTAssertEqual(exit, 0)
		XCTAssertLessThan(seconds, 0.3)
	}

	func testAConsoleThatIsEndingIsLookedAtAtAPace() throws {
		var looks: [TimeInterval] = []
		onEnded = { looks.append(ProcessInfo.processInfo.systemUptime); return looks.count > 4 }
		XCTAssertEqual(try run(say(prepared, retired)).exit, 0)
		XCTAssertGreaterThanOrEqual((looks.last ?? 0) - (looks.first ?? 0), 0.08, "four waits of 25 ms")
	}

	func testWordsWithoutEndStopTheProgramWhileItStillRuns() throws {
		var sent = false
		let (_, exit) = try run("trap '' TERM\n\(say(prepared)); sleep 3; : > lived; \(say(retired))", react: { _ in
			if sent { return nil }
			sent = true
			return String(repeating: "word\n", count: 60_000)
		})
		XCTAssertEqual(exit, 70)
		XCTAssertNil(text("lived"), "it was left to run to its end")
	}

	func testASingleLetterIsPassedOn() throws {
		let (_, exit) = try run("head -c 1 > heard; \(say(prepared, retired))", "x")
		XCTAssertEqual(exit, 0)
		XCTAssertEqual(text("heard"), "x")
	}

	func testAProgramThatNoLongerListensIsARefusal() throws {
		var sent = false
		let (_, exit) = try run("trap '' TERM\nexec 0<&-\n\(say(prepared)); sleep 0.3; \(say(retired))", react: { _ in
			if sent { return nil }
			sent = true
			return "word\n"
		})
		XCTAssertEqual(exit, 70)
	}

	/// The console starts programs of its own meanwhile: none may inherit an end of these pipes and hold it open.
	func testThePipesAreInheritedByNoOtherProgram() throws {
		let before = openDescriptors()
		var pipes = 0
		onStart = {
			for descriptor in openDescriptors().subtracting(before) where descriptor > STDERR_FILENO {
				var file = stat()
				guard fstat(descriptor, &file) == 0, file.st_mode & mode_t(S_IFMT) == mode_t(S_IFIFO) else { continue }
				pipes += 1
				XCTAssertEqual(fcntl(descriptor, F_GETFD) & FD_CLOEXEC, FD_CLOEXEC)
			}
		}
		XCTAssertEqual(try run(say(prepared, retired)).exit, 0)
		XCTAssertGreaterThanOrEqual(pipes, 6)
	}

	/// The program is no longer the one that was pinned when its process is about to be made: no process is.
	func testAProgramChangedAsTheConsoleStartedIsNeverMadeAProcess() throws {
		onStart = { XCTAssertEqual(chmod(self.program, 0o700), 0) }
		let (said, exit) = try run(say(prepared, retired))
		XCTAssertEqual(said, [])
		XCTAssertEqual(exit, 77)
	}
}
#endif
