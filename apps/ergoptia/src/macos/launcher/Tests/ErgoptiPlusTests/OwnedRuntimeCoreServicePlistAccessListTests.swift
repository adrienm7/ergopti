// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreServicePlistAccessListTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Service Plist Access List Tests
// DESCRIPTION:
// The service file the product installs: the administrator's own file is held,
// and one whose macOS access list lets someone in is not. Only a Mac has these
// lists, and the closed place other systems run these tests in has no root.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreServicePlistAccessListTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	/// A file every system has, that belongs to the administrator in the administrator's folders.
	func testAFileOfTheAdministratorIsHeld() throws {
		let resolved = try XCTUnwrap(realpath("/etc/passwd", nil))
		defer { free(resolved) }
		let place = URL(fileURLWithPath: String(cString: resolved))
		XCTAssertEqual(try OwnedRuntimeCoreServicePlist(file: place).bytes, try Data(contentsOf: place))
	}

	func testAnAccessListThatLetsOthersInIsRefused() throws {
		let folder = try OwnedRuntimeFixtureDirectory.create()
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: folder)) }
		let file = folder.appendingPathComponent("service.plist")
		try Data("service".utf8).write(to: file)
		XCTAssertEqual(chmod(file.path, 0o644), 0)
		func change(_ arguments: [String]) throws {
			let program = Process()
			program.executableURL = URL(fileURLWithPath: "/bin/chmod")
			program.arguments = arguments + [file.path]
			try program.run(); program.waitUntilExit()
			XCTAssertEqual(program.terminationStatus, 0)
		}
		try change(["+a", "everyone allow write"])
		XCTAssertThrowsError(try OwnedRuntimeCoreServicePlist.fixture(file: file)) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .protection)
		}
		try change(["-N"])
		XCTAssertNoThrow(try OwnedRuntimeCoreServicePlist.fixture(file: file))
	}
#endif
}
