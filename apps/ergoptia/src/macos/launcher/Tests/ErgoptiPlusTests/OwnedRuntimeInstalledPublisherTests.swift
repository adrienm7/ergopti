// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstalledPublisherTests.swift

// ==============================================================================
// MODULE: Owned Runtime Installed Publisher Tests
// DESCRIPTION:
// Who signed the runtime already installed: read from its own Core program, only
// while the folder is the one that was opened and its signature has not changed.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstalledPublisherTests: XCTestCase {
	private let leaf = Data("one signer".utf8)
	private var parent: URL!, runtime: URL!
	private var installation = OwnedRuntimeInstalledPublisher.Installation()
	private var asked: [String] = []

	override func setUpWithError() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		runtime = parent.appendingPathComponent("Runtime")
		try FileManager.default.createDirectory(at: runtime, withIntermediateDirectories: false)
		try Data("core".utf8).write(to: runtime.appendingPathComponent("core"))
		installation.runtime = runtime
		installation.protected = false
		installation.code = { self.asked.append($0.path); return Self.anyCode() }
		installation.leaf = { [leaf] _ in leaf }
		installation.validate = { self.asked.append("\($0.path) \(String(decoding: $1, as: UTF8.self))") }
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: parent) }

	private static func anyCode() -> SecStaticCode? {
		var running: SecCode?, code: SecStaticCode?
		guard SecCodeCopySelf([], &running) == errSecSuccess, let running,
			SecCodeCopyStaticCode(running, [], &code) == errSecSuccess else { return nil }
		return code
	}
	private func assertRefused(_ name: String, line: UInt = #line) {
		let filesBefore = openFileCount()
		XCTAssertNil(OwnedRuntimeInstalledPublisher.acquire(installation), name, line: line)
		XCTAssertEqual(openFileCount(), filesBefore, name, line: line)
	}

	func testTheSignerIsReadFromTheCoreProgramOfTheOpenedFolder() throws {
		let filesBefore = openFileCount()
		let owner = try XCTUnwrap(OwnedRuntimeInstalledPublisher.acquire(installation))
		XCTAssertEqual(asked, [runtime.path + "/\(Identifiers.App.name)-Remap-Core.app", runtime.path + " one signer"])
		XCTAssertEqual(owner.leaf, leaf)
		XCTAssertTrue(owner.current())
		XCTAssertTrue(owner.retire())
		XCTAssertFalse(owner.current())
		XCTAssertTrue(owner.retire(), "a second end closes nothing again")
		XCTAssertEqual(openFileCount(), filesBefore)
	}

	func testAnUnreadableUnsignedOrIncompleteRuntimeHasNoSigner() {
		let good = installation
		installation.runtime = parent.appendingPathComponent("absent")
		assertRefused("no runtime")
		installation = good
		installation.code = { _ in nil }
		assertRefused("no Core program")
		installation = good
		installation.leaf = { _ in nil }
		assertRefused("unsigned")
		installation = good
		installation.validate = { _, _ in throw OwnedRuntimeInstallFailure.signature }
		assertRefused("a product by another signer")
		installation = good
		var readings = 0
		installation.leaf = { [leaf] _ in readings += 1; return readings == 1 ? leaf : Data("another signer".utf8) }
		assertRefused("signed again meanwhile")
		installation = good
		installation.validate = { root, _ in try Data().write(to: root.appendingPathComponent("extra")) }
		assertRefused("changed while it was checked")
	}

	func testAFolderOrASignatureThatChangesLaterEndsTheProof() throws {
		var observed: Data? = leaf, change: (() throws -> Void)?
		installation.leaf = { _ in try? change?(); return observed }
		let owner = try XCTUnwrap(OwnedRuntimeInstalledPublisher.acquire(installation))
		observed = nil
		XCTAssertFalse(owner.current())
		observed = leaf
		XCTAssertTrue(owner.current())
		let extra = runtime.appendingPathComponent("extra")
		// The folder is read again after the signature: a change made while Security looked is seen.
		change = { try Data().write(to: extra) }
		XCTAssertFalse(owner.current())
		change = nil
		XCTAssertFalse(owner.current())
	}
}
