// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ReleaseRenameRefusalTests.swift

// ==============================================================================
// MODULE: Release Rename Refusal Tests
// DESCRIPTION:
// What the update's folder move leaves alone: a missing folder on either side, a disk
// in the place of a folder. And its lock, taken under any file mask of the caller.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ReleaseRenameRefusalTests: XCTestCase {
	private var root: URL!

	override func setUpWithError() throws {
		root = FileManager.default.temporaryDirectory.appendingPathComponent("rename-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

	func testAMissingFolderOnEitherSideMovesNothingAndClosesNothingTwice() throws {
		let source = root.appendingPathComponent("app"), absent = root.appendingPathComponent("absent/app").path
		try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
		for (from, to) in [(absent, root.appendingPathComponent("new").path), (source.path, absent)] {
			let files = steadyOpenFileCount()
			var closed: [Int32] = []
			XCTAssertEqual(ReleaseRenameWorker.move(source: from, destination: to) { closed.append($0); return Darwin.close($0) }, 2)
			XCTAssertEqual(closed, [], "no pair of folders was ever held")
			assertOpenFiles(comeBackTo: files, "the folder that was there is let go")
		}
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["app"])
	}

	func testADiskInAFoldersPlaceIsRefusedBeforeTheMove() {
		// The devices are a disk of their own on every system.
		XCTAssertEqual(ReleaseRenameWorker.move(source: "/dev", destination: "/dev-" + UUID().uuidString), 2)
	}

	/// The launcher itself, started by a shell with the given words.
	private func run(_ shell: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
		let programs = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
		let program = try XCTUnwrap([programs, programs.deletingLastPathComponent()]
			.map { $0.appendingPathComponent("ErgoptiPlus").path }.first(where: FileManager.default.isExecutableFile(atPath:)))
		let process = Process(), output = Pipe()
		process.executableURL = URL(fileURLWithPath: "/bin/sh")
		process.arguments = ["-c", shell, "shell", program, kReleaseRenameFlag] + arguments
		process.environment = NativeFixtureChildEnvironment.make()
		process.standardInput = FileHandle.nullDevice
		process.standardOutput = output
		try process.run()
		let said = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
		process.waitUntilExit()
		return (process.terminationStatus, said)
	}

	func testTheLockIsTakenUnderAnyFileMask() throws {
		let app = root.appendingPathComponent("a.app").path, staged = root.appendingPathComponent("b.app").path
		for mask in ["000", "022", "077"] {
			let end = try run("umask \(mask); exec \"$@\"", ["lock", app, "echo \"$1 $2 $3 $4\"", "42", staged, app + ".previous"])
			XCTAssertEqual(end.status, 0, mask)
			XCTAssertEqual(end.output, "42 \(app) \(staged) \(app).previous\n", mask)
			try FileManager.default.removeItem(atPath: app + ".release-lock")
		}
	}

	/// A caller may start the program with its input and its output closed: the first files it opens are then 0 and 1.
	func testAMoveAndALockWorkWithoutInputOrOutput() throws {
		let source = root.appendingPathComponent("a.app").path, target = root.appendingPathComponent("b.app").path
		try FileManager.default.createDirectory(atPath: source, withIntermediateDirectories: false)
		XCTAssertEqual(try run("exec \"$@\" <&- >&-", ["move", source, target]).status, 0)
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["b.app"])
		XCTAssertEqual(try run("exec \"$@\" <&- >&-", ["lock", source, "exit 9", "42", target, source + ".previous"]).status, 9)
	}
}
