// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainWrongHelperTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Wrong Helper Tests
// DESCRIPTION:
// A helper that runs but is no longer recognized gets no password prompt, even
// when it then answers as the right one would. A meeting place that was asked
// whether it has ended can still be used by every thread.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainWrongHelperTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private var desk: VHIDReportMainDesk!
	private var before: Set<Int32> = []

	override func setUpWithError() throws { before = openDescriptors(); desk = try Desk() }
	override func tearDownWithError() throws { try desk?.remove(); desk = nil; VHIDReportFixture.close(since: before) }

	/// The helper is recognized before it runs, and not once it runs. It answers only after that second look, so
	/// it cannot have ended by itself in between.
	func testARunningHelperNoLongerRecognizedGetsNoPrompt() throws {
		let fixture = desk.fixture, mark = fixture.root.path + "/go", system = fixture.system
		try fixture.writeHelper("until [ -e '\(mark)' ]; do sleep 0.01; done; echo '\(VHIDReportLauncherFixture.reply)'")
		var guests = 0, prompts = 0
		fixture.system.report.guest = { identifier in
			guests += 1
			return guests == 2 ? nil : system.report.guest(identifier)
		}
		fixture.system.report.clock = {
			if guests >= 2, !FileManager.default.fileExists(atPath: mark) { XCTAssertTrue(FileManager.default.createFile(atPath: mark, contents: nil)) }
			return system.report.clock()
		}
		fixture.prompted = { _ in prompts += 1; return [NSAppleScript.errorNumber: -128] }
		try desk.begin()
		XCTAssertEqual(guests, 2)
		XCTAssertEqual(prompts, 0)
		XCTAssertEqual(try desk.poll(), "unavailable")
	}

	/// This thread asks whether the place has ended; another one then uses it.
	func testAskingWhetherThePlaceHasEndedKeepsNobodyOut() throws {
		desk.fixture.prompted = { _ in nil }
		try desk.meet()
		let channel = desk.channel!, answered = DispatchSemaphore(value: 0)
		XCTAssertFalse(channel.retired())
		Thread.detachNewThread { _ = channel.failed(); answered.signal() }
		XCTAssertEqual(answered.wait(timeout: .now() + 10), .success)
	}
}
#endif
