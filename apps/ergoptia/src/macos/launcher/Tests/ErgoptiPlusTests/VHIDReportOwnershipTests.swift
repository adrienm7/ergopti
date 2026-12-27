// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportOwnershipTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Ownership Tests
// DESCRIPTION:
// Whoever holds files for a report stays alive, with its debt, until it has ended:
// losing the last reference to it forgets nothing, and ending one leaves the others.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportOwnershipTests: XCTestCase {
	private var fixture: VHIDReportFixture!
	private var before: Set<Int32> = []
	override func setUpWithError() throws { before = openDescriptors(); fixture = try VHIDReportFixture() }
	override func tearDownWithError() throws { try fixture.remove(); fixture = nil; VHIDReportFixture.close(since: before) }

	/// Two that were never ended are both kept; the one that ends is let go, alone.
	private func assertKeptUntilItEnds<Owner: AnyObject>(_ make: () -> Owner, end: (Owner) -> Bool, line: UInt = #line) {
		weak var first: Owner?
		weak var second: Owner?
		do { first = make(); second = make() }
		XCTAssertNotNil(first, "kept before it ends", line: line)
		XCTAssertNotNil(second, "kept before it ends", line: line)
		do { guard let owner = second else { return }; XCTAssertTrue(end(owner), line: line) }
		XCTAssertNil(second, "let go once it has ended", line: line)
		XCTAssertNotNil(first, "the other one is still owed", line: line)
		do { guard let owner = first else { return }; XCTAssertTrue(end(owner), line: line) }
		XCTAssertNil(first, line: line)
	}

	// Made on the main thread, each is refused at once: nothing is opened, and it still has to be ended.

	func testARequestOfTheHelperIsKeptUntilItEnds() {
		assertKeptUntilItEnds({ OwnedVirtualHIDDaemonReportRequestChannel.Root.acquire(in: fixture.system) }, end: { $0.retire() != nil })
	}

	func testALookAtTheDaemonIsKeptUntilItEnds() {
		assertKeptUntilItEnds({ OwnedVirtualHIDDaemonReportObserver.acquire(in: fixture.system) }, end: { $0.retire() })
	}

	func testARequestOfTheLauncherIsKeptUntilItEnds() {
		var system = OwnedVirtualHIDDaemonReportMainOperation.System()
		system.report = fixture.system
		assertKeptUntilItEnds({ OwnedVirtualHIDDaemonReportMainOperation.acquire(in: system) }, end: { $0.retire() })
	}

	func testAHeldStageIsKeptUntilItIsRemoved() throws {
		let (root, request, _) = try fixture.meet()
		weak var removed: OwnedVirtualHIDDaemonReportStageOwner?
		weak var refused: OwnedVirtualHIDDaemonReportStageOwner?
		refused = OwnedVirtualHIDDaemonReportStageOwner.capture(from: request, in: fixture.system)
		do {
			let system = fixture.system
			removed = try offMainThread { OwnedVirtualHIDDaemonReportStageOwner.capture(from: request, in: system) }
		}
		XCTAssertNotNil(removed)
		XCTAssertNotNil(refused)
		do {
			let stage = try XCTUnwrap(removed)
			XCTAssertTrue(stage.retire(after: try XCTUnwrap(root.retire())))
		}
		XCTAssertNil(removed, "nothing is owed any more")
		XCTAssertNotNil(refused, "a stage that was not held is never claimed removed")
	}
}
#endif
