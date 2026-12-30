// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportStageCopyTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Stage Copy Tests
// DESCRIPTION:
// A stage belongs to the living process that held it: a copy of that process holds
// nothing, and nobody holds it any more once that process has ended.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// A copy of this process. Swift hides the call because the copy keeps one thread only.
@_silgen_name("fork")
private func copyProcess() -> pid_t

final class VHIDReportStageCopyTests: XCTestCase {
	private typealias Bench = VHIDReportStageBench

	private func wait(for child: pid_t) -> Int32 {
		var status: Int32 = 0
		while waitpid(child, &status, 0) < 0 && errno == EINTR {}
		return status
	}

	func testACopyOfTheProcessHoldsNothing() throws {
		try Bench.with { bench in
			let (stage, _) = try bench.held(), child = copyProcess()
			if child == 0 { _exit(stage.captured() ? 8 : 7) }
			XCTAssertGreaterThan(child, 0)
			XCTAssertEqual(wait(for: child), 7 << 8)
			XCTAssertTrue(stage.captured())
		}
	}

	/// The holder ends in the middle of a question, and its copy hears the answer: the kernel still knows the number
	/// and the start of the one that ended, until somebody asks how it ended. The holder is itself a copy that works a lot, which Apple's system libraries refuse in a copy.
	func testAHolderThatEndedHoldsNothing() throws {
		#if !os(Linux)
		throw XCTSkip("a copy of a process may only end itself on this system")
		#else
		try Bench.with { bench in
			var ends: [Int32] = [-1, -1]
			XCTAssertEqual(Darwin.pipe(&ends), 0)
			let holder = copyProcess()
			if holder == 0 {
				guard let (stage, _) = try? bench.held(), stage.captured() else { _exit(9) }
				let own = getpid()
				// It ends at the last thing asked about its signature, so that only the kernel is left to answer.
				var asked = 0, last = 0
				bench.certificateMoment = { asked += 1 }
				guard stage.captured(), asked > 0 else { _exit(9) }
				(last, asked) = (asked, 0)
				bench.certificateMoment = {
					asked += 1
					if asked != last { return }
					if copyProcess() != 0 { _exit(0) }
					while getppid() == own { usleep(LauncherTimings.testFastPoll.microseconds) }
				}
				var answer: UInt8 = stage.captured() ? 8 : 7
				_ = Darwin.write(ends[1], &answer, 1)
				_exit(0)
			}
			Darwin.close(ends[1])
			var answer: UInt8 = 0
			XCTAssertGreaterThan(holder, 0)
			XCTAssertEqual(Darwin.read(ends[0], &answer, 1), 1, "the copy answered")
			Darwin.close(ends[0])
			XCTAssertEqual(answer, 7)
			XCTAssertEqual(wait(for: holder), 0, "the stage was held")
		}
		#endif
	}
}
#endif
