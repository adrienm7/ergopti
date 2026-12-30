// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeProductInventoryTests.swift

// ==============================================================================
// MODULE: Owned Runtime Product Inventory Tests
// DESCRIPTION:
// The folder of programs an install publishes, and the helper that carries it:
// exactly the expected files, each signed for its own role by the one signer.
// The system's answer about a signature is the test's.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeProductInventoryTests: XCTestCase {
	private let leaf = Data("one signer".utf8)
	private var folder: URL!
	private var signatures = OwnedRuntimeInstallOwner.Signatures()
	private var asked: [String: String] = [:]
	private static let core = Identifiers.App.name + "-Remap-Core", console = Identifiers.App.name + "-Remap-Console"
	private static let cli = Identifiers.App.name.lowercased() + "_remap_cli"
	private let helperProgram = "MacOS/\(Identifiers.App.name)-Runtime-Installer"
	private let executables = ["\(core).app/Contents/MacOS/\(core)", "\(console).app/Contents/MacOS/\(console)", "bin/\(cli)"]
	private let signed = [core + ".app", console + ".app", "bin/" + cli]

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("inventory " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		signatures.leaf = { [leaf] in self.asked[$0.lastPathComponent] = $1; return leaf }
		signatures.strictlyNamed = { self.asked[$0.lastPathComponent] == $1 }
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func write(_ relative: String, in root: URL, _ data: Data = OwnedRuntimeImageFixture().data()) throws {
		let url = root.appendingPathComponent(relative)
		try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
		try data.write(to: url)
	}
	private func products(at root: URL) throws { for relative in executables { try write(relative, in: root) } }
	private func helper() throws -> URL {
		let app = folder.appendingPathComponent("Installer \(UUID().uuidString).app"), contents = app.appendingPathComponent("Contents")
		try write(helperProgram, in: contents)
		try write("Info.plist", in: contents, Data())
		try write("_CodeSignature/CodeResources", in: contents, Data())
		try products(at: contents.appendingPathComponent("Resources/OwnedRuntime"))
		signatures.strictlyNamed = { _, _ in true }
		return app
	}
	private func assertRefused(_ name: String, line: UInt = #line, _ body: () throws -> Void) {
		XCTAssertThrowsError(try body(), name, line: line) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .signature, name, line: line) }
	}
	private func check(_ root: URL) throws {
		try OwnedRuntimeInstallOwner.validateSignedProductsForBuild(at: root, leaf: leaf, signatures: signatures)
	}

	func testEachProductIsCheckedUnderItsOwnRole() throws {
		try products(at: folder)
		XCTAssertNoThrow(try check(folder))
		XCTAssertEqual(asked, [Self.core + ".app": Identifiers.SigningIds.remapCore,
							   Self.console + ".app": Identifiers.SigningIds.remapConsole,
							   Self.cli: Identifiers.SigningIds.remapCli])
		for name in signed {
			let good = signatures
			signatures.leaf = { [leaf] url, role in url.path.hasSuffix(name) ? Data("another signer".utf8) : good.leaf(url, role) ?? leaf }
			assertRefused("\(name) by another signer") { try check(folder) }
			signatures = good
			signatures.leaf = { url, role in url.path.hasSuffix(name) ? nil : good.leaf(url, role) }
			assertRefused("\(name) unsigned") { try check(folder) }
			signatures = good
			signatures.strictlyNamed = { url, role in !url.path.hasSuffix(name) && good.strictlyNamed(url, role) }
			assertRefused("\(name) changed after its signature") { try check(folder) }
			signatures = good
		}
		XCTAssertNoThrow(try check(folder))
	}

	func testOneFileMoreOrLessOrOfAnotherShapeIsRefused() throws {
		try products(at: folder)
		for extra in ["notes.txt", "bin/other"] {
			try write(extra, in: folder, Data())
			assertRefused(extra) { try check(folder) }
			try FileManager.default.removeItem(at: folder.appendingPathComponent(extra))
		}
		for relative in executables {
			try write(relative, in: folder, Data("#!/bin/sh\n".utf8))
			assertRefused(relative) { try check(folder) }
			try write(relative, in: folder)
		}
		XCTAssertNoThrow(try check(folder))
		try FileManager.default.removeItem(at: folder.appendingPathComponent(signed[1]))
		assertRefused("a missing product") { try check(folder) }
	}

	func testTheHelperCarriesOnlyItselfAndTheProducts() throws {
		func check(_ app: URL) throws {
			try OwnedRuntimeInstallOwner.validateSignedInstallerForBuild(at: app, leaf: leaf, signatures: signatures)
		}
		let good = try helper()
		XCTAssertNoThrow(try check(good))
		XCTAssertEqual(asked[good.lastPathComponent], Identifiers.SigningIds.runtimeInstaller)
		try write("Contents/PkgInfo", in: good, Data("APPL????".utf8))
		XCTAssertNoThrow(try check(good))
		try write("Contents/PkgInfo", in: good, Data("APPLxxxx".utf8))
		assertRefused("another package type") { try check(good) }

		for extra in ["extra", "Contents/extra", "Contents/MacOS/extra", "Contents/Resources/extra", "Contents/Resources/OwnedRuntime/extra"] {
			let app = try helper()
			try write(extra, in: app, Data())
			assertRefused(extra) { try check(app) }
		}
		for missing in ["Info.plist", "_CodeSignature"] {
			let app = try helper()
			try FileManager.default.removeItem(at: app.appendingPathComponent("Contents/" + missing))
			assertRefused("without " + missing) { try check(app) }
		}
		let script = try helper()
		try write("Contents/" + helperProgram, in: script, Data("#!/bin/sh\n".utf8))
		assertRefused("a script") { try check(script) }
		let folderOnly = folder.appendingPathComponent("Installer")
		try FileManager.default.moveItem(at: try helper(), to: folderOnly)
		assertRefused("not an app") { try check(folderOnly) }

		let app = try helper()
		signatures.strictlyNamed = { url, _ in url.pathExtension != "app" || !url.lastPathComponent.hasPrefix("Installer") }
		assertRefused("changed after its signature") { try check(app) }
		signatures.strictlyNamed = { _, _ in true }
		signatures.leaf = { [leaf] url, _ in url.lastPathComponent.hasPrefix("Installer") ? nil : leaf }
		assertRefused("unsigned") { try check(app) }
	}

	func testTheKeyboardModuleHasItsNameItsRoleAndItsShape() throws {
		var image = OwnedRuntimeImageFixture()
		for index in 0..<2 { image.slices[index].type = 8 }
		let bundle = image.data(), module = folder.appendingPathComponent("installed_physical_source.so")
		func check(_ url: URL) throws {
			try OwnedRuntimeInstallOwner.validateSignedInstalledSourceForBuild(at: url, leaf: leaf, signatures: signatures)
		}
		try bundle.write(to: module)
		signatures.strictlyNamed = { $0 == module && $1 == Identifiers.SigningIds.installedPhysicalSource }
		let filesBefore = openFileCount()
		XCTAssertNoThrow(try check(module))
		XCTAssertEqual(openFileCount(), filesBefore)
		XCTAssertEqual(asked, ["installed_physical_source.so": Identifiers.SigningIds.installedPhysicalSource])
		signatures.strictlyNamed = { _, _ in false }
		assertRefused("changed after its signature") { try check(module) }
		signatures.strictlyNamed = { _, _ in true }
		let other = folder.appendingPathComponent("other.so")
		try bundle.write(to: other)
		assertRefused("another name") { try check(other) }
		try OwnedRuntimeImageFixture().data().write(to: module)
		assertRefused("a program") { try check(module) }
		try bundle.write(to: module)
		XCTAssertNoThrow(try check(module))
		signatures.leaf = { _, _ in Data("another signer".utf8) }
		assertRefused("another signer") { try check(module) }
	}
}
