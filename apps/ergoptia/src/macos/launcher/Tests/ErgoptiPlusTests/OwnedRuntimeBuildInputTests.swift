// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBuildInputTests.swift

// ==============================================================================
// MODULE: Owned Runtime Build Input Tests
// DESCRIPTION:
// What the last check of a release looks at: the artifact of the option that was
// asked, found by its whole path, alone, and the same from the first look to the
// last.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeBuildInputTests: XCTestCase {
	private let certificate = Data("certificate".utf8)
	private var folder: URL!
	private var signatures = OwnedRuntimeInstallOwner.Signatures()

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create()
		try certificate.write(to: folder.appendingPathComponent("leaf.cer"))
		signatures.leaf = { [certificate] _, _ in certificate }
		signatures.strictlyNamed = { _, _ in true }
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func write(_ relative: String, _ type: UInt32 = 2) throws -> URL {
		var image = OwnedRuntimeImageFixture()
		for index in 0..<2 { image.slices[index].type = type }
		let url = folder.appendingPathComponent(relative)
		try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
		try image.data().write(to: url)
		return url
	}
	private func products() throws -> URL {
		let name = Identifiers.App.name
		for program in ["Core", "Console"] { _ = try write("products/\(name)-Remap-\(program).app/Contents/MacOS/\(name)-Remap-\(program)") }
		_ = try write("products/bin/\(name.lowercased())_remap_cli")
		return folder.appendingPathComponent("products")
	}
	private func validates(_ option: String, _ artifact: String, leaf: String? = nil) -> Bool {
		OwnedRuntimeBuildValidationEntry.validate(arguments: ["validator", option, artifact, leaf ?? folder.appendingPathComponent("leaf.cer").path],
			admitsCertificate: { _ in true }, signatures: signatures)
	}

	/// The answer is for the files that ship: one that changes while its signature is read is refused.
	func testAnArtifactThatChangesWhileItIsCheckedIsRefused() throws {
		let products = try products(), leaf = signatures.leaf
		XCTAssertTrue(validates("--products", products.path))
		signatures.leaf = { code, role in
			XCTAssertEqual(chmod(products.path + "/bin", 0o700), 0)
			try? Data("more".utf8).write(to: products.appendingPathComponent("bin/added"))
			return leaf(code, role)
		}
		XCTAssertFalse(validates("--products", products.path))
	}

	func testAnUnknownOptionChecksNothing() throws {
		let module = try write("module/installed_physical_source.so", 8)
		XCTAssertTrue(validates("--installed-source", module.path))
		for option in ["--other", "", "--installed-source "] { XCTAssertFalse(validates(option, module.path), option) }
	}

	/// The build names whole paths; one that depends on where it runs is a mistake, even when it leads to a file.
	func testAPathThatDependsOnTheCurrentFolderIsRefused() throws {
		let products = try products(), here = FileManager.default.currentDirectoryPath
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(folder.path))
		defer { XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(here)) }
		XCTAssertTrue(validates("--products", products.path))
		XCTAssertFalse(validates("--products", "products"))
		XCTAssertFalse(validates("--products", products.path, leaf: "leaf.cer"))
	}

	/// What lies beside the products is not shipped with them.
	func testANeighbourOfTheProductsIsNotLookedAt() throws {
		let products = try products()
		XCTAssertEqual(symlink("/nowhere", folder.appendingPathComponent("link").path), 0)
		XCTAssertTrue(validates("--products", products.path))
	}
}
