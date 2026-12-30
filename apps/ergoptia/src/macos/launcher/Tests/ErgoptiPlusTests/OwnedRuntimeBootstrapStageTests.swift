// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBootstrapStageTests.swift

// ==============================================================================
// MODULE: Owned Runtime Bootstrap Stage Tests
// DESCRIPTION:
// The installer removes the protected copy of itself it ran from. The folder is
// real: everything of that copy goes, and one file changed or added by someone
// else stops the removal where it is.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeBootstrapStageTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private var parent: URL!
	private var stage: URL { parent.appendingPathComponent(".runtime-installer-" + "stage") }
	private var program: URL { stage.appendingPathComponent("Helper.app/Contents/MacOS/program") }

	override func setUpWithError() throws { parent = try OwnedRuntimeFixtureDirectory.create(); try fill() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: parent) }

	private func fill() throws {
		let contents = stage.appendingPathComponent("Helper.app/Contents")
		try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
		try FileManager.default.createDirectory(at: contents.appendingPathComponent("Empty"), withIntermediateDirectories: true)
		try Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 / 7) }).write(to: program)
		try Data().write(to: contents.appendingPathComponent("Info.plist"))
		XCTAssertEqual(chmod(program.path, 0o755), 0)
	}
	private func refill() throws { try? FileManager.default.removeItem(at: stage); try fill() }
	private func everything() throws -> Set<String> { Set(try FileManager.default.subpathsOfDirectory(atPath: parent.path)) }

	func testTheWholeCopyIsRemovedAndNothingBeside() throws {
		let beside = parent.appendingPathComponent("beside")
		try Data("mine".utf8).write(to: beside)
		let files = openFileCount()
		XCTAssertTrue(try OwnedRuntimeBootstrapStageOwner.fixtureRetire(stage: stage))
		XCTAssertEqual(try everything(), ["beside"])
		XCTAssertEqual(openFileCount(), files)
	}

	func testAFolderThatHoldsMoreThanTheHelperIsNotItsCopy() throws {
		let files = openFileCount(), before = try everything()
		for (name, change, undo) in [
			("a second file", { try Data().write(to: self.stage.appendingPathComponent("notes")) },
			 { try FileManager.default.removeItem(at: self.stage.appendingPathComponent("notes")) }),
			("another name", { XCTAssertEqual(rename(self.stage.path + "/Helper.app", self.stage.path + "/Other.app"), 0) },
			 { XCTAssertEqual(rename(self.stage.path + "/Other.app", self.stage.path + "/Helper.app"), 0) }),
			("a link inside", { XCTAssertEqual(symlink("/tmp", self.program.path + "2"), 0) }, { XCTAssertEqual(unlink(self.program.path + "2"), 0) }),
			("a file with two names", { XCTAssertEqual(link(self.program.path, self.parent.path + "/other"), 0) },
			 { XCTAssertEqual(unlink(self.parent.path + "/other"), 0) }),
			("a file others can change", { XCTAssertEqual(chmod(self.program.path, 0o777), 0) }, { XCTAssertEqual(chmod(self.program.path, 0o755), 0) }),
		] as [(String, () throws -> Void, () throws -> Void)] {
			try change()
			let changed = try everything()
			XCTAssertThrowsError(try OwnedRuntimeBootstrapStageOwner.fixtureRetire(stage: stage), name)
			XCTAssertEqual(try everything(), changed, name)
			try undo()
		}
		XCTAssertEqual(try everything(), before)
		XCTAssertEqual(openFileCount(), files)
	}

	/// The removal goes from the last file back to the folder: what it meets first when changed is what stops it.
	func testACopyChangedSinceItWasReadIsKept() throws {
		let changes: [(String, (String) throws -> Void)] = [
			("another mode", { XCTAssertEqual(chmod($0, 0o700), 0) }),
			("a second name", { XCTAssertEqual(link($0, $0 + "2"), 0) }),
			("a byte", {
				var value = stat()
				XCTAssertEqual(lstat($0, &value), 0)
				let file = try XCTUnwrap(FileHandle(forWritingAtPath: $0))
				try file.write(contentsOf: Data([9]))
				try file.close()
				var times = [value.st_mtimespec, value.st_mtimespec]
				XCTAssertEqual(utimensat(AT_FDCWD, $0, &times, 0), 0, "its date is put back")
			}),
			("longer", { let file = try XCTUnwrap(FileHandle(forWritingAtPath: $0)); try file.seekToEnd(); try file.write(contentsOf: Data([9])); try file.close() }),
			("replaced", { let bytes = try Data(contentsOf: URL(fileURLWithPath: $0)); XCTAssertEqual(unlink($0), 0); try bytes.write(to: URL(fileURLWithPath: $0)); XCTAssertEqual(chmod($0, 0o755), 0) }),
			("removed", { XCTAssertEqual(unlink($0), 0) }),
			("a file added beside", { try Data().write(to: URL(fileURLWithPath: $0 + "2")) }),
		]
		let files = openFileCount()
		for (name, change) in changes {
			try refill()
			var changed: Set<String> = []
			XCTAssertFalse(try OwnedRuntimeBootstrapStageOwner.fixtureRetire(stage: stage) {
				try change(self.program.path)
				changed = try self.everything()
			}, name)
			XCTAssertEqual(try everything(), changed, "\(name): nothing was removed")
		}
		XCTAssertEqual(openFileCount(), files)
	}

	func testAFolderReplacedOrOpenedToOthersStopsTheRemoval() throws {
		for (name, change) in [
			("its parent opened to others", { XCTAssertEqual(chmod(self.parent.path, 0o777), 0) }),
			("the copy moved away", { XCTAssertEqual(rename(self.stage.path, self.stage.path + "2"), 0) }),
		] as [(String, () throws -> Void)] {
			try refill()
			XCTAssertFalse(try OwnedRuntimeBootstrapStageOwner.fixtureRetire(stage: stage, afterPin: change), name)
			XCTAssertEqual(chmod(parent.path, 0o755), 0)
			XCTAssertTrue(try everything().contains { $0.hasSuffix("/program") }, name)
			try? FileManager.default.removeItem(atPath: stage.path + "2")
		}
	}
#endif
}
