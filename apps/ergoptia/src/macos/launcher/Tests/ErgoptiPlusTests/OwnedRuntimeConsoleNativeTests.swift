// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeConsoleNativeTests.swift

// ==============================================================================
// MODULE: Owned Runtime Console Native Tests
// DESCRIPTION:
// The private configuration folder as the Console asks a Mac for it: a token that
// is not the launcher's own opens nothing, holds nothing and gives nothing back.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeConsoleNativeTests: XCTestCase {
	func testAForeignTokenOpensNoConfiguration() throws {
		let native = OwnedRuntimeUserConsoleOwner.Configuration(), foreign = try XCTUnwrap(OpaquePointer(bitPattern: 1))
		XCTAssertNil(native.route(foreign))
		XCTAssertFalse(native.capture(foreign))
		XCTAssertFalse(native.current(foreign))
		XCTAssertFalse(native.release(foreign))
	}
}
#endif
