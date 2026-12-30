// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportStageDebtTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Stage Debt Tests
// DESCRIPTION:
// A removal stopped between a file and its number goes on later. When that number
// has come to name another file in the meantime, it is not closed, and the stage
// is neither over nor held any more.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportStageDebtTests: XCTestCase {
	func testARemovedFileWhoseNumberNamesAnotherOneIsStillOwed() throws {
		try VHIDReportStageSystem.run { room, system in
			try VHIDReportStageBench.with { bench in
				let (stage, retirement) = try bench.held(), name = "Info.plist", numbers = bench.holders(bench.file(name))
				let place = VHIDReportStageBench.state(bench.support).st_ino
				system.removed = { gone in
					if gone == name { system.look = { _, value in if value.st_ino == place { value.st_ino += 1 } } }
				}
				room.check(!stage.retire(after: retirement), "its place was lost for one moment")
				system.usual()
				room.check(!bench.exists(bench.file(name)), "the file went")
				room.check(stage.captured(), "the removal can go on")
				let other = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
				room.check(!numbers.isEmpty && other >= 0, "it was held")
				for number in numbers { room.equal(dup2(other, number), number, "another file under its number") }
				room.check(!stage.retire(after: retirement), "a number that names another file is not closed")
				room.check(numbers.allSatisfy { fcntl($0, F_GETFD) >= 0 }, "the other file is still open")
				room.check(!stage.captured(), "nothing goes on with it")
				room.check(!stage.retired(), "it is still owed")
				Darwin.close(other)
			}
		}
	}
}
#endif
