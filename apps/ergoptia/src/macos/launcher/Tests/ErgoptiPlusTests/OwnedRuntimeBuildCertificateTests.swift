// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBuildCertificateTests.swift

// ==============================================================================
// MODULE: Owned Runtime Build Certificate Tests
// DESCRIPTION:
// The certificate file the last check of a release reads: its size at both
// edges even when the signature agrees with it, its file under descriptor 0,
// and the arguments that name it.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeBuildCertificateTests: XCTestCase {
	private var folder: URL!
	private var signatures = OwnedRuntimeInstallOwner.Signatures()
	private var leafFile: URL { folder.appendingPathComponent("leaf.cer") }
	private var products: URL { folder.appendingPathComponent("products") }

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create()
		let name = Identifiers.App.name
		for relative in ["\(name)-Remap-Core.app/Contents/MacOS/\(name)-Remap-Core",
						 "\(name)-Remap-Console.app/Contents/MacOS/\(name)-Remap-Console", "bin/\(name.lowercased())_remap_cli"] {
			let url = products.appendingPathComponent(relative)
			try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
			try OwnedRuntimeImageFixture().data().write(to: url)
		}
		signatures.strictlyNamed = { _, _ in true }
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	/// The answer when the file holds these bytes and every product is signed with exactly them.
	private func validates(_ bytes: Data, program: String = "validator") throws -> Bool {
		try bytes.write(to: leafFile)
		signatures.leaf = { _, _ in bytes }
		return OwnedRuntimeBuildValidationEntry.validate(arguments: [program, "--products", products.path, leafFile.path],
			admitsCertificate: { _ in true }, signatures: signatures)
	}

	func testTheCertificateHoldsFromOneByteToSixtyFourKilobytes() throws {
		for (size, accepted) in [(0, false), (1, true), (65_536, true), (65_537, false)] {
			XCTAssertEqual(try validates(Data(repeating: 7, count: size)), accepted, "\(size)")
		}
	}

	func testNoArgumentMayHoldACutText() throws {
		XCTAssertFalse(try validates(Data("certificate".utf8), program: "validator\0"))
	}

	func testTheCertificateIsReadEvenWhenItsFileGetsNumberZero() throws {
		let saved = dup(STDIN_FILENO)
		XCTAssertGreaterThan(saved, STDERR_FILENO)
		defer { dup2(saved, STDIN_FILENO); close(saved) }
		close(STDIN_FILENO)
		XCTAssertTrue(try validates(Data("certificate".utf8)))
	}
}
