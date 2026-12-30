// Tests/ErgoptiPlusTests/OwnedLogDirectoryRefusalTests.swift

// ==============================================================================
// MODULE: Owned Log Directory Refusal Tests
// DESCRIPTION:
// The causes named when the system answers something unusual while a log folder
// is resolved or created: each one must keep its own words.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedLogDirectoryRefusalTests: XCTestCase {
	private var folder: URL!

	override func setUpWithError() throws {
		folder = URL(fileURLWithPath: try OwnedRuntimeFixtureDirectory.create().path).resolvingSymlinksInPath()
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	/// A resolver that fails with these errors, in turn, for one path, and answers the system's for any other.
	private func failing(_ path: String, _ errors: [Int32]) -> (String) -> String? {
		var left = errors
		return { asked in
			if asked == path, !left.isEmpty { errno = left.removeFirst(); return nil }
			guard let resolved = Darwin.realpath(asked, nil) else { return nil }
			defer { free(resolved) }
			return String(cString: resolved)
		}
	}
	private func refusal(_ path: String, _ resolve: @escaping (String) -> String?) -> LogDirectoryRefusal? {
		switch OwnedLogDirectoryResolver.open(path, resolve: resolve) {
		case let .success(directory): close(directory.descriptor); return nil
		case let .failure(failure): return failure.refusal
		}
	}

	func testAnUnreadableAnswerCreatesNothing() {
		let path = folder.appendingPathComponent("logs").path
		XCTAssertEqual(refusal(path, failing(path, [EIO])), .unavailable(errorCode: EIO))
		XCTAssertFalse(FileManager.default.fileExists(atPath: path))
	}

	func testAFolderThatCannotBeCreatedIsNotADenial() {
		let path = folder.appendingPathComponent(String(repeating: "a", count: 300)).path
		XCTAssertEqual(refusal(path, failing(path, [ENOENT])), .cannotCreate(errorCode: ENAMETOOLONG))
	}

	func testALinkThatFailsForAnotherReasonIsNotDangling() throws {
		let link = folder.appendingPathComponent("logs").path
		XCTAssertEqual(symlink("absent", link), 0)
		XCTAssertEqual(refusal(link, failing(link, [ENOENT, EIO])), .unavailable(errorCode: EIO))
	}

	func testAFolderReportedMissingIsNotCalledADanglingLink() throws {
		let path = folder.appendingPathComponent("logs").path
		XCTAssertEqual(mkdir(path, 0o700), 0)
		XCTAssertEqual(refusal(path, failing(path, [ENOENT, ENOENT])), .unavailable(errorCode: ENOENT))
	}
}
