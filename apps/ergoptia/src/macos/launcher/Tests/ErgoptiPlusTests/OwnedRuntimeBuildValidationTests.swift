// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBuildValidationTests.swift

// ==============================================================================
// MODULE: Owned Runtime Build Validation Tests
// DESCRIPTION:
// The last check a release passes before it is shipped: its arguments, the
// certificate it reads and the artifact each option points to. The system's
// answers about certificates and signatures are the test's.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeBuildValidationTests: XCTestCase {
	private let certificate = Data("certificate".utf8)
	private var folder: URL!, leafFile: URL!
	private var signatures = OwnedRuntimeInstallOwner.Signatures()

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create()
		leafFile = folder.appendingPathComponent("leaf.cer")
		try certificate.write(to: leafFile)
		signatures.leaf = { [certificate] _, _ in certificate }
		signatures.strictlyNamed = { _, _ in true }
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func validates(_ option: String, _ artifact: URL, leaf: String? = nil, extra: [String] = [], admits: Bool = true) -> Bool {
		OwnedRuntimeBuildValidationEntry.validate(arguments: ["validator", option, artifact.path, leaf ?? leafFile.path] + extra,
			admitsCertificate: { admits && $0 == self.certificate || $0.count == 65_536 }, signatures: signatures)
	}
	private func write(_ relative: String, _ type: UInt32 = 2) throws -> URL {
		var image = OwnedRuntimeImageFixture()
		for index in 0..<2 { image.slices[index].type = type }
		let url = folder.appendingPathComponent(relative)
		try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
		try image.data().write(to: url)
		return url
	}
	private func products(_ relative: String = "products") throws -> URL {
		let name = Identifiers.App.name
		for program in ["Core", "Console"] { _ = try write("\(relative)/\(name)-Remap-\(program).app/Contents/MacOS/\(name)-Remap-\(program)") }
		_ = try write("\(relative)/bin/\(name.lowercased())_remap_cli")
		return folder.appendingPathComponent(relative)
	}

	func testEachOptionChecksItsOwnKindOfArtifact() throws {
		let products = try products(), module = try write("module/installed_physical_source.so", 8)
		_ = try self.products("Helper.app/Contents/Resources/OwnedRuntime")
		_ = try write("Helper.app/Contents/MacOS/\(Identifiers.App.name)-Runtime-Installer")
		for name in ["Info.plist", "_CodeSignature/x"] { _ = try write("Helper.app/Contents/" + name) }
		let helper = folder.appendingPathComponent("Helper.app")
		let artifacts = ["--products": products, "--installer": helper, "--installed-source": module]
		let files = openFileCount()
		for option in artifacts.keys {
			for (kind, artifact) in artifacts { XCTAssertEqual(validates(option, artifact), option == kind, "\(option) \(kind)") }
			XCTAssertFalse(validates(option, folder.appendingPathComponent("absent")))
		}
		XCTAssertFalse(validates("--other", products))
		XCTAssertEqual(openFileCount(), files)
		signatures.leaf = { _, _ in Data("another signer".utf8) }
		for (option, artifact) in artifacts { XCTAssertFalse(validates(option, artifact), option) }
	}

	func testTheArgumentsAreWholePathsAndNothingMore() throws {
		let products = try products()
		XCTAssertTrue(validates("--products", products))
		XCTAssertFalse(validates("--products", products, extra: ["more"]))
		for arguments in [[], ["validator"], ["validator", "--products", products.path], ["validator", "--products", "products", leafFile.path],
						  ["validator", "--products", products.path, "leaf.cer"], ["validator", "--products", products.path + "\0", leafFile.path]] {
			XCTAssertFalse(OwnedRuntimeBuildValidationEntry.validate(arguments: arguments, admitsCertificate: { _ in true }, signatures: signatures))
		}
	}

	func testTheCertificateIsAPlainFileTheSystemAccepts() throws {
		let products = try products(), files = openFileCount()
		XCTAssertFalse(validates("--products", products, admits: false))
		XCTAssertFalse(validates("--products", products, leaf: folder.path + "/absent"))
		XCTAssertFalse(validates("--products", products, leaf: folder.path), "a folder")
		let largest = Data(count: 65_536)
		signatures.leaf = { _, _ in largest }
		for (size, accepted) in [(0, false), (65_536, true), (65_537, false)] {
			try Data(count: size).write(to: leafFile)
			XCTAssertEqual(OwnedRuntimeBuildValidationEntry.validate(arguments: ["validator", "--products", products.path, leafFile.path],
				admitsCertificate: { _ in true }, signatures: signatures), accepted, "\(size)")
		}
		XCTAssertEqual(openFileCount(), files)
	}
}
