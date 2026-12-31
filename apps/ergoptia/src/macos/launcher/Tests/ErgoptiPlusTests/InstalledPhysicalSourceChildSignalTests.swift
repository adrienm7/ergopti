// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InstalledPhysicalSourceChildSignalTests.swift

// ==============================================================================
// MODULE: Installed Physical Source Child Signal Tests
// DESCRIPTION:
// A caller that ignores the end of its children hands that on. The capture bridge
// takes it back before it starts a program: the system would otherwise collect that
// program itself, and the bridge would wait for its end for ever.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import XCTest
@testable import ErgoptiPlus

extension InstalledPhysicalSourceBoundaryTests {
	func testTheProgramsEndIsReadThoughTheCallerIgnoresItsChildren() throws {
		onStart = {
			XCTAssertEqual(ergopti_owned_child_reaping_observe(), 1, "the program's end would be lost")
			// A bridge that forgot it would never end, and this test with it.
			XCTAssertEqual(ergopti_owned_child_reaping_restore(), 0)
		}
		let former = Darwin.signal(SIGCHLD, SIG_IGN)
		defer { _ = Darwin.signal(SIGCHLD, former) }
		XCTAssertEqual(try run(say(prepared, retired)).exit, 0)
		XCTAssertEqual(asked, ["session", "start", "stop"])
	}
}
#endif
