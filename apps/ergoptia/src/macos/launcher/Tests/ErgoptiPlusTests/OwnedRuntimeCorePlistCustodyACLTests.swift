// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCorePlistCustodyACLTests.swift

// ==============================================================================
// MODULE: Owned Runtime Plist Custody ACL Tests
// DESCRIPTION:
// The rights of a file on a Mac are its mode and its access list. A service file,
// its ledger or a data folder that a list opens to someone is refused, though its
// mode is exact. Only macOS keeps such lists: these tests run on a Mac.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCorePlistCustodyACLTests: XCTestCase {
	private typealias Custody = OwnedRuntimeCorePlistCustody
	private let bytes = Data("<plist>exact</plist>\n".utf8)
	private var parent: URL!
	private var plist: URL { parent.appendingPathComponent(Custody.Job.core.name) }
	private var ledger: URL { parent.appendingPathComponent(Custody.Job.core.ledgerName) }

	override func setUpWithError() throws { parent = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { if let parent { try FileManager.default.removeItem(at: parent) }; parent = nil }

	/// Applies `chmod <arguments> <path>` with the system's tool, which owns the words of an access list.
	private func change(_ arguments: [String], _ url: URL, line: UInt = #line) throws {
		let tool = Process()
		tool.executableURL = URL(fileURLWithPath: "/bin/chmod")
		tool.arguments = arguments + [url.path]
		try tool.run()
		tool.waitUntilExit()
		XCTAssertEqual(tool.terminationStatus, 0, line: line)
	}
	private func assertProtection(_ name: String, line: UInt = #line, _ body: () throws -> Void) {
		XCTAssertThrowsError(try body(), name, line: line) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .protection, name, line: line) }
	}

	func testAServiceFileOrALedgerOpenedByAnAccessListIsRefusedUntilItIsGone() throws {
		let custody = try Custody.fixtureOpen(parent: parent, bytes: bytes)
		try custody.prepare()
		for url in [plist, ledger] {
			XCTAssertTrue(custody.current())
			try change(["+a", "everyone allow write"], url)
			XCTAssertFalse(custody.current(), url.lastPathComponent)
			assertProtection(url.lastPathComponent) { try custody.prepare() }
			XCTAssertFalse(custody.rollbackUnregistered(), url.lastPathComponent)
			try change(["-N"], url)
		}
		XCTAssertTrue(custody.rollbackUnregistered())
	}

	func testAFileOpenedByAnAccessListIsNotAdopted() throws {
		try bytes.write(to: plist)
		XCTAssertEqual(chmod(plist.path, 0o644), 0)
		try change(["+a", "everyone allow write"], plist)
		assertProtection("adopted") { _ = try Custody.fixtureOpen(parent: parent, bytes: bytes, adoptExisting: true) }
		XCTAssertFalse(FileManager.default.fileExists(atPath: ledger.path))
	}

	func testADataFolderOpenedByAnAccessListIsRefused() throws {
		try OwnedRuntimeCoreProvisionOwner.fixturePrepareDirectories(parent: parent)
		for name in ["config", "tmp", "log"] {
			let folder = parent.appendingPathComponent("RemapRuntime/" + name)
			try change(["+a", "everyone allow add_file"], folder)
			assertProtection(name) { try OwnedRuntimeCoreProvisionOwner.fixturePrepareDirectories(parent: parent) }
			try change(["-N"], folder)
		}
		XCTAssertNoThrow(try OwnedRuntimeCoreProvisionOwner.fixturePrepareDirectories(parent: parent))
	}

	/// A list whose last entry was taken out opens the file to nobody, whether the disk still keeps it or not.
	func testAnEmptiedAccessListIsNone() throws {
		let custody = try Custody.fixtureOpen(parent: parent, bytes: bytes)
		try custody.prepare()
		for url in [plist, ledger] {
			try change(["+a", "everyone allow write"], url)
			try change(["-a#", "0"], url)
			XCTAssertTrue(custody.current(), url.lastPathComponent)
		}
		XCTAssertTrue(custody.rollbackUnregistered())
		let folder = parent.appendingPathComponent("RemapRuntime/config")
		try OwnedRuntimeCoreProvisionOwner.fixturePrepareDirectories(parent: parent)
		try change(["+a", "everyone allow add_file"], folder)
		try change(["-a#", "0"], folder)
		XCTAssertNoThrow(try OwnedRuntimeCoreProvisionOwner.fixturePrepareDirectories(parent: parent))
	}
}
#endif
