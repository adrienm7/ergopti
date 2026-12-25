// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeDataFoldersTests.swift

// ==============================================================================
// MODULE: Owned Runtime Data Folders Tests
// DESCRIPTION:
// The folders the Core writes its configuration and its log in: made once with
// their modes whatever the process's file mask, kept when they exist, and
// refused when someone else could write there.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeDataFoldersTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private var parent: URL!
	private var data: URL { parent.appendingPathComponent("RemapRuntime") }
	override func setUpWithError() throws { parent = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: parent) }

	private func prepare() throws { try OwnedRuntimeCoreProvisionOwner.fixturePrepareDirectories(parent: parent) }
	private func mode(_ url: URL) -> mode_t? {
		var value = stat()
		return lstat(url.path, &value) == 0 ? value.st_mode & 0o7777 : nil
	}

	func testTheFoldersAreReadableByTheUserWhateverTheMask() throws {
		let filesBefore = openFileCount()
		let previous = umask(0o077)
		defer { umask(previous) }
		try prepare()
		for folder in [data] + ["config", "tmp", "log"].map(data.appendingPathComponent) { XCTAssertEqual(mode(folder), 0o755, folder.path) }
		try Data("kept".utf8).write(to: data.appendingPathComponent("log/core.log"))
		try prepare()
		XCTAssertEqual(try Data(contentsOf: data.appendingPathComponent("log/core.log")), Data("kept".utf8))
		XCTAssertEqual(openFileCount(), filesBefore)
	}

	func testAFolderOthersCanWriteOrThatIsNotOneIsRefusedAndKept() throws {
		let filesBefore = openFileCount()
		for name in ["config", "tmp", "log"] {
			try prepare()
			let folder = data.appendingPathComponent(name)
			for wrong: mode_t in [0o775, 0o757, 0o4755, 0o2755] {
				XCTAssertEqual(chmod(folder.path, wrong), 0)
				let written = mode(folder)
				XCTAssertThrowsError(try prepare(), "\(name) \(String(wrong, radix: 8))") {
					XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .protection)
				}
				XCTAssertEqual(mode(folder), written, "its mode is not repaired behind its owner's back")
			}
			XCTAssertEqual(rmdir(folder.path), 0)
			XCTAssertEqual(symlink("/tmp", folder.path), 0)
			XCTAssertThrowsError(try prepare(), name) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .protection) }
			XCTAssertEqual(unlink(folder.path), 0)
			try Data("mine".utf8).write(to: folder)
			XCTAssertThrowsError(try prepare(), name) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .protection) }
			XCTAssertEqual(unlink(folder.path), 0)
		}
		XCTAssertEqual(openFileCount(), filesBefore)
	}

	func testAFolderThatCannotBeMadeIsRefused() throws {
		XCTAssertEqual(chmod(parent.path, 0o555), 0)
		defer { XCTAssertEqual(chmod(parent.path, 0o755), 0) }
		XCTAssertThrowsError(try prepare()) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .copy) }
	}

	/// The Core first starts only when no configuration is there, and a broken link is one.
	func testAnythingNamedAsTheConfigurationIsOne() throws {
		let filesBefore = openFileCount(), file = parent.appendingPathComponent("core.json").path
		XCTAssertTrue(try OwnedRuntimeCoreProvisionOwner.fixtureConfigurationAbsent(parent: parent))
		XCTAssertEqual(symlink("absent", file), 0)
		XCTAssertFalse(try OwnedRuntimeCoreProvisionOwner.fixtureConfigurationAbsent(parent: parent))
		XCTAssertEqual(unlink(file), 0)
		XCTAssertEqual(openFileCount(), filesBefore)
		XCTAssertThrowsError(try OwnedRuntimeCoreProvisionOwner.fixtureConfigurationAbsent(parent: parent.appendingPathComponent("absent")))
	}
#endif
}
