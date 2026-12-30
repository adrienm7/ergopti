// Tests/ErgoptiPlusTests/UpdaterCommandAuthorityTests.swift

// ==============================================================================
// MODULE: Updater Command Authority Tests
// DESCRIPTION:
// Commands that are not written as the exact absolute address: a password
// alone, or a path still to be resolved against another one.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class UpdaterCommandAuthorityTests: XCTestCase {
	private func router() -> UpdaterCommandRouter {
		UpdaterCommandRouter(knownChannels: ["dev"], consentToken: nil, log: { _ in })
	}

	@MainActor func testAPasswordAloneIsRefused() throws {
		let url = try XCTUnwrap(URL(string: kUpdaterCommandScheme + "://:secret@updater/check"))
		XCTAssertFalse(router().route(url))
	}

	@MainActor func testARelativeCommandIsRefused() throws {
		let base = try XCTUnwrap(URL(string: kUpdaterCommandScheme + "://updater/"))
		let url = try XCTUnwrap(URL(string: "check", relativeTo: base))
		XCTAssertFalse(router().route(url))
		XCTAssertTrue(router().route(url.absoluteURL), "the same command written whole is accepted")
	}
}
