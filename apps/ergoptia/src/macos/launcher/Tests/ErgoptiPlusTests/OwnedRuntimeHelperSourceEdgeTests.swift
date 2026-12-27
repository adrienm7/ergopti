// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeHelperSourceEdgeTests.swift

// ==============================================================================
// MODULE: Owned Runtime Helper Source Edge Tests
// DESCRIPTION:
// The launcher's own program touched after it was admitted, the sentence the log
// gives for each refused download, the step read from a failed administrator
// shell and the thread the keyboard service is never provisioned on.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeHelperSourceEdgeTests: XCTestCase {
	/// Only the system's change stamp moves: same bytes, same rights, same dates.
	func testAProgramTouchedSinceItWasAdmittedIsAnotherImage() throws {
		let fixture = try OwnedRuntimePublisherFixture()
		defer { XCTAssertNoThrow(try fixture.remove()) }
		let identity = try OwnedRuntimePublisherIdentity.acquireLauncher(in: fixture.surroundings()).get()
		defer { XCTAssertTrue(identity.retire()) }
		XCTAssertNil(identity.currentRefusal())
		var attributes = stat()
		XCTAssertEqual(lstat(fixture.program.path, &attributes), 0)
		usleep(LauncherTimings.testPoll.microseconds)
		XCTAssertEqual(chmod(fixture.program.path, attributes.st_mode & 0o7777), 0)
		XCTAssertEqual(identity.currentRefusal(), .imageChanged)
	}

	func testEachRefusedDownloadIsSaidInItsOwnSentence() {
		let refusals: [OwnedRuntimeDownloadedHelper.Refusal] = [.manifestUnreadable, .unpinned, .accountUnavailable,
			.downloadAbsent, .receiptMismatch, .helperAbsent]
		let sentences = refusals.map(\.explanation)
		XCTAssertEqual(Set(sentences).count, refusals.count)
		for sentence in sentences { XCTAssertGreaterThan(sentence.split(separator: " ").count, 4, sentence) }
	}

	func testAStepNameEndsAtTheFirstCapital() {
		let marker = OwnedVirtualHIDDaemonReportMainOperation.failedStepMarker
		XCTAssertEqual(OwnedRuntimeInstallMainOperation.failedStep(marker + "copyFailed"), "copy")
		XCTAssertNil(OwnedRuntimeInstallMainOperation.failedStep(marker + "Copy"))
	}

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	func testTheKeyboardServiceIsNeverProvisionedOnTheMainThread() throws {
		let fixture = try OwnedRuntimeHelperFixture()
		defer { XCTAssertNoThrow(try fixture.remove()) }
		try fixture.writeInstalled()
		let provision = try XCTUnwrap(try offMainThread { OwnedRuntimeCoreProvisionOwner.acquire(fixture.site) })
		XCTAssertThrowsError(try OwnedRuntimeVirtualHIDProvisionOwner.provision(within: provision)) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .principal)
		}
		XCTAssertEqual(fixture.asked, [])
	}
#endif
}
