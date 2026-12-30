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

	func testTheLockIsTakenUnderAnyFileMask() throws {
		let programs = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
		let program = try XCTUnwrap([programs, programs.deletingLastPathComponent()]
			.map { $0.appendingPathComponent("ErgoptiPlus").path }.first(where: FileManager.default.isExecutableFile(atPath:)))
		let app = root.appendingPathComponent("a.app").path, staged = root.appendingPathComponent("b.app").path
		for mask in ["000", "022", "077"] {
			let process = Process(), output = Pipe()
			process.executableURL = URL(fileURLWithPath: "/bin/sh")
			process.arguments = ["-c", "umask \(mask); exec \"$@\"", "lock", program, kReleaseRenameFlag, "lock",
				app, "echo \"$1 $2 $3 $4\"", "42", staged, app + ".previous"]
			process.environment = NativeFixtureChildEnvironment.make()
			process.standardInput = FileHandle.nullDevice
			process.standardOutput = output
			try process.run()
			let said = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
			process.waitUntilExit()
			XCTAssertEqual(process.terminationStatus, 0, mask)
			XCTAssertEqual(said, "42 \(app) \(staged) \(app).previous\n", mask)
			try FileManager.default.removeItem(atPath: app + ".release-lock")
		}
	}
}
