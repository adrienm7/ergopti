// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportChildSignalTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Child Signal Tests
// DESCRIPTION:
// A caller that ignores the end of its children hands that on. The report takes it
// back before it asks its helper what it is for: the system would otherwise collect
// the helper by itself, and its answer would be refused.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportChildSignalTests: XCTestCase {
	private typealias Fixture = VHIDReportLauncherFixture
	private var before: Set<Int32> = []

	override func setUp() { before = openDescriptors() }
	override func tearDown() { VHIDReportFixture.close(since: before) }

	func testTheHelpersAnswerCountsThoughTheCallerIgnoresItsChildren() throws {
		let fixture = try Fixture(root: VHIDReportFixture.folder())
		defer { XCTAssertNoThrow(try fixture.remove()) }
		try fixture.writeHelper("echo '\(Fixture.reply)'")
		try XCTSkipUnless(fixture.system.isolate(), "the test program must lead its own session")
		fixture.prompted = { try $0.answer([1, 1, 1, 0, 0, 0, 0, 0], 0); return nil }
		let former = Darwin.signal(SIGCHLD, SIG_IGN)
		defer { _ = Darwin.signal(SIGCHLD, former) }
		let status = try offMainThread { [system = fixture.system] in
			OwnedVirtualHIDDaemonReportMainOperation.run(arguments: ["launcher", Fixture.role], in: system)
		}
		XCTAssertEqual(status, 0)
		XCTAssertEqual(fixture.scripts.count, 1)
	}
}
#endif
