// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBootstrapStageAccessListTests.swift

// ==============================================================================
// MODULE: Owned Runtime Bootstrap Stage Access List Tests
// DESCRIPTION:
// A folder of the installer's own copy whose macOS access list lets someone in
// once the removal has begun stops it. Only a Mac has these lists.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeBootstrapStageAccessListTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	func testAFolderWhoseListLetsSomeoneInMeanwhileStaysWithWhatItHolds() throws {
		let parent = try OwnedRuntimeFixtureDirectory.create()
		defer { try? FileManager.default.removeItem(at: parent) }
		XCTAssertEqual(chmod(parent.path, 0o755), 0)
		let stage = parent.appendingPathComponent(".runtime-installer-stage"), folder = stage.appendingPathComponent("Helper.app/Contents")
		let first = folder.appendingPathComponent("z").path, large = folder.appendingPathComponent("m").path
		var stopped = false
		// Again until the list came after the first file went and before the folder's own turn.
		for _ in 0..<20 where !stopped {
			try? FileManager.default.removeItem(at: stage)
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
			for (path, count) in [(first, 1), (large, 100_000_000)] {
				XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data(count: count)))
				XCTAssertEqual(chmod(path, 0o644), 0)
			}
			let done = DispatchSemaphore(value: 0)
			var inTime = false
			let removed = try OwnedRuntimeBootstrapStageOwner.fixtureRetire(stage: stage) {
				Thread.detachNewThread {
					while access(first, F_OK) == 0 {}
					let change = Process()
					change.executableURL = URL(fileURLWithPath: "/bin/chmod")
					change.arguments = ["+a", "everyone allow add_file,delete_child", folder.path]
					try? change.run()
					change.waitUntilExit()
					inTime = access(large, F_OK) == 0
					done.signal()
				}
			}
			done.wait()
			guard inTime else { continue }
			stopped = true
			XCTAssertFalse(removed)
			XCTAssertEqual(access(folder.path, F_OK), 0)
		}
		XCTAssertTrue(stopped)
	}
#endif
}
