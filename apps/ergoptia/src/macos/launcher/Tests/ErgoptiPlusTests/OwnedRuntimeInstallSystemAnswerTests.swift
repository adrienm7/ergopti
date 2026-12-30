// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallSystemAnswerTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install System Answer Tests
// DESCRIPTION:
// Needs a Mac: what AppleScript and the Security framework really answer to an
// install and to the last check of a release, where the other tests answer for
// them.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallSystemAnswerTests: XCTestCase {
	/// A script that answers no text answers an empty one. This one asks for no rights.
	func testAScriptWithoutATextAnswersAnEmptyOne() throws {
		let script = try XCTUnwrap(OwnedRuntimeInstallMainOperation.System().prompt("{1, {2}}"))
		let (output, error) = script()
		XCTAssertEqual(output, "")
		XCTAssertNil(error)
	}

	/// The system itself says whether bytes are a certificate.
	func testBytesThatAreNoCertificateAreRefusedByTheSystem() throws {
		let folder = try OwnedRuntimeFixtureDirectory.create()
		defer { try? FileManager.default.removeItem(at: folder) }
		var signatures = OwnedRuntimeInstallOwner.Signatures(), image = OwnedRuntimeImageFixture()
		for index in 0..<2 { image.slices[index].type = 8 }
		let module = folder.appendingPathComponent("module/installed_physical_source.so"), bytes = Data(repeating: 7, count: 4096)
		try FileManager.default.createDirectory(at: module.deletingLastPathComponent(), withIntermediateDirectories: false)
		try image.data().write(to: module)
		signatures.leaf = { _, _ in bytes }
		signatures.strictlyNamed = { _, _ in true }
		let leaf = folder.appendingPathComponent("leaf.cer")
		try bytes.write(to: leaf)
		let arguments = ["validator", "--installed-source", module.path, leaf.path]
		XCTAssertTrue(OwnedRuntimeBuildValidationEntry.validate(arguments: arguments, admitsCertificate: { _ in true }, signatures: signatures))
		XCTAssertFalse(OwnedRuntimeBuildValidationEntry.validate(arguments: arguments, signatures: signatures))
	}
}
