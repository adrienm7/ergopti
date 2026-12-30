// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ReleaseSwapShellTests.swift

// ==============================================================================
// MODULE: Release Swap Shell Tests
// DESCRIPTION:
// What the swap's shell is given once the real launcher holds the lease, and
// what the log keeps when a folder of a committed move does not close.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ReleaseSwapShellTests: XCTestCase {
	private var folder: URL!

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("swap-shell-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	func testTheShellIsNamedAndReceivesTheSwapInOrder() throws {
		let app = folder.path + "/App.app", staged = folder.path + "/Staged.app", previous = app + ".previous"
		let role = try LauncherRoleProcess([kReleaseRenameFlag, "lock", app, "printf '%s\\n' \"$0\" \"$1\" \"$2\" \"$3\" \"$4\"",
			"4242", staged, previous])
		XCTAssertEqual(role.rest(), ["swap", "4242", app, staged, previous])
		XCTAssertEqual(role.exit(), 0)
	}

	func testAFolderThatDoesNotCloseIsWrittenDownAndTheMoveStands() throws {
		LauncherLog.write("test: release swap")
		for (failing, said) in [(1, true), (2, true), (0, false)] {
			let source = folder.path + "/source\(failing)", destination = folder.path + "/destination\(failing)"
			try FileManager.default.createDirectory(atPath: source, withIntermediateDirectories: false)
			let mark = (try FileManager.default.attributesOfItem(atPath: LauncherLog.filePath)[.size] as? NSNumber)?.uint64Value ?? 0
			var closes = 0
			XCTAssertEqual(ReleaseRenameWorker.move(source: source, destination: destination) {
				closes += 1
				let result = Darwin.close($0)
				return closes == failing ? -1 : result
			}, 0)
			let file = try XCTUnwrap(FileHandle(forReadingAtPath: LauncherLog.filePath))
			defer { file.closeFile() }
			file.seek(toFileOffset: mark)
			let written = String(decoding: file.readDataToEndOfFile(), as: UTF8.self)
			XCTAssertEqual(written.contains("Release rename descriptor close failed after the rename attempt"), said, "\(failing)")
			XCTAssertEqual(closes, 2)
		}
	}
}
