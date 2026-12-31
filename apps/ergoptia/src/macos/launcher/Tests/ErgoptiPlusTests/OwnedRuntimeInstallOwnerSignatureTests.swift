// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallOwnerSignatureTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Owner Signature Tests
// DESCRIPTION:
// What the real system answers about a signature, asked as the build asks it:
// one of the system's own tools has its name and no other, and a file signed by
// nobody has none. Only a Mac can check a real signature.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallOwnerSignatureTests: XCTestCase {
	private let system = OwnedRuntimeInstallOwner.Signatures()

	func testAToolOfTheSystemHasItsOwnNameAlone() {
		let tool = URL(fileURLWithPath: "/bin/ls")
		XCTAssertTrue(system.strictlyNamed(tool, "com.apple.ls"))
		XCTAssertFalse(system.strictlyNamed(tool, "com.apple.cat"))
		XCTAssertNil(system.leaf(tool, Identifiers.SigningIds.remapCore), "Apple's tool is not this product's")
	}

	func testAFileSignedByNobodyHasNoName() throws {
		let folder = try OwnedRuntimeFixtureDirectory.create()
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: folder)) }
		let file = folder.appendingPathComponent("unsigned")
		try Data("#!/bin/sh\n".utf8).write(to: file)
		XCTAssertFalse(system.strictlyNamed(file, "com.apple.ls"))
		XCTAssertNil(system.leaf(file, Identifiers.SigningIds.remapCore))
	}
}
