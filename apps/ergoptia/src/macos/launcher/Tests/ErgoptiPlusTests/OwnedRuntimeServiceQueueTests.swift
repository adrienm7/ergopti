// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeServiceQueueTests.swift

// ==============================================================================
// MODULE: Owned Runtime Service Queue Tests
// DESCRIPTION:
// The administrator's work runs apart from the main thread, on a queue that a crash
// report or a sample of the helper names after the work it does.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeServiceQueueTests: XCTestCase {
	private var fixture: OwnedRuntimeHelperFixture!
	/// The names of the queues that asked launchd for something.
	private var queues: Set<String> = []

	override func setUpWithError() throws {
		fixture = try OwnedRuntimeHelperFixture()
		// Swift gives the name of a queue one holds, never of the one that runs: the C library of the queues does.
		typealias Name = @convention(c) (UnsafeRawPointer?) -> UnsafePointer<CChar>
		let name = unsafeBitCast(try XCTUnwrap(dlsym(dlopen(nil, RTLD_NOW), "dispatch_queue_get_label")), to: Name.self)
		fixture.instead = { _ in self.queues.insert(String(cString: name(nil))); return nil }
	}
	override func tearDownWithError() throws { try fixture?.remove() }

	func testTheFirstInstallWorksOnItsOwnQueue() throws {
		XCTAssertEqual(OwnedRuntimeIdleServiceEntry.runFirstInstallation(fixture.site, place: fixture.place()), .servicesObservedStagingRetired)
		XCTAssertEqual(queues, [Identifiers.ServiceLabels.macosCore + ".idle-service-install"])
	}

	func testARepairWorksOnItsOwnQueue() throws {
		try fixture.writeInstalled()
		XCTAssertEqual(OwnedRuntimeServiceRepairEntry.run(fixture.site), .servicesObserved)
		XCTAssertEqual(queues, [Identifiers.ServiceLabels.macosCore + ".service-repair"])
	}
}
#endif
