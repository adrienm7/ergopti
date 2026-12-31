// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedLogDirectoryRaceTests.swift

// ==============================================================================
// MODULE: Owned Log Directory Race Tests
// DESCRIPTION:
// Another process may create the log folder just after it was found missing. The
// folder it made is used; it is not reported to the user as a dangling link. One
// that may not be created is refused with its reason.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedLogDirectoryRaceTests: XCTestCase {
	private var root: URL!

	override func setUpWithError() throws {
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent("log-race-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		root = URL(fileURLWithPath: try XCTUnwrap(real(folder.path)))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

	private func real(_ path: String) -> String? {
		guard let resolved = realpath(path, nil) else { return nil }
		defer { free(resolved) }
		return String(cString: resolved)
	}

	/// Opens `logs`, which `create` makes as soon as it was found missing.
	private func open(creating create: @escaping (String) throws -> Void) -> Result<String, LogDirectoryRefusal> {
		var found = false
		let opened = OwnedLogDirectoryResolver.open(root.appendingPathComponent("logs").path) { [unowned self] path in
			let resolved = real(path), error = errno
			if resolved == nil && !found {
				found = true
				do { try create(path) } catch { XCTFail("\(error)") }
			}
			errno = error
			return resolved
		}
		XCTAssertTrue(found)
		switch opened {
		case let .success(directory):
			Darwin.close(directory.descriptor)
			return .success(directory.resolvedPath)
		case let .failure(failure): return .failure(failure.refusal)
		}
	}

	func testAFolderAnotherProcessMadeMeanwhileIsUsed() {
		XCTAssertEqual(open { XCTAssertEqual(mkdir($0, 0o700), 0) }, .success(root.path + "/logs"))
	}

	func testALinkMadeMeanwhileIsFollowedOnlyWhenItLeadsSomewhere() throws {
		let target = root.appendingPathComponent("target").path
		XCTAssertEqual(mkdir(target, 0o700), 0)
		XCTAssertEqual(open { XCTAssertEqual(symlink(target, $0), 0) }, .success(target))
		XCTAssertEqual(unlink(root.path + "/logs"), 0)
		XCTAssertEqual(open { XCTAssertEqual(symlink("/nowhere/at/all", $0), 0) }, .failure(.danglingSymlink(link: root.path + "/logs")))
	}

	func testAFileMadeMeanwhileIsNotAFolder() {
		XCTAssertEqual(open { try Data().write(to: URL(fileURLWithPath: $0)) }, .failure(.notDirectory))
	}

	/// The folder above refuses a new one: the user is told access was refused, and nothing stays open.
	func testAFolderThatMayNotBeCreatedSaysSo() throws {
		let closed = root.appendingPathComponent("closed").path
		XCTAssertEqual(mkdir(closed, 0o500), 0)
		let files = openFileCount()
		for path in [closed + "/logs", closed + "/deeper/logs"] {
			guard case let .failure(failure) = OwnedLogDirectoryResolver.open(path) else { XCTFail(path); continue }
			XCTAssertEqual(failure, LogDirectoryFailure(path: path, refusal: .accessDenied(errorCode: EACCES)))
		}
		// A folder of somebody else was opened to be looked at.
		guard case let .failure(foreign) = OwnedLogDirectoryResolver.open("/usr") else { return XCTFail("/usr") }
		XCTAssertEqual(foreign.refusal, .notOwned(resolvedPath: "/usr"))
		XCTAssertEqual(openFileCount(), files)
	}

	func testALinkThatLeadsNowhereIsNamedAsTheUserWroteIt() throws {
		let folder = root.appendingPathComponent("folder").path, way = root.appendingPathComponent("way").path
		XCTAssertEqual(mkdir(folder, 0o700), 0)
		XCTAssertEqual(symlink(folder, way), 0)
		XCTAssertEqual(symlink(root.path + "/absent", folder + "/logs"), 0)
		guard case let .failure(failure) = OwnedLogDirectoryResolver.open(way + "/logs") else { return XCTFail("opened") }
		XCTAssertEqual(failure.refusal, .danglingSymlink(link: way + "/logs"))
		XCTAssertFalse(FileManager.default.fileExists(atPath: root.path + "/absent"))
	}
}
