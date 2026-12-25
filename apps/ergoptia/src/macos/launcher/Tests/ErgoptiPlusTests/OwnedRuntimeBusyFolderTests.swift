// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBusyFolderTests.swift

// ==============================================================================
// MODULE: Owned Runtime Busy Folder Tests
// DESCRIPTION:
// The folders above an install belong to the whole computer: another program
// may add a file there at any moment, and that is not a change of the install.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeBusyFolderTests: XCTestCase {
	/// Adds and removes a file in the folder until told to stop.
	private final class Neighbour {
		private let lock = NSLock(), ended = DispatchSemaphore(value: 0)
		private var stopping = false
		init(in folder: URL) {
			let path = folder.appendingPathComponent("someone else's").path
			Thread.detachNewThread { [self] in
				while !lock.withLock({ stopping }) { Darwin.close(Darwin.open(path, O_CREAT | O_WRONLY, 0o600)); unlink(path) }
				ended.signal()
			}
		}
		func stop() { lock.withLock { stopping = true }; ended.wait() }
	}

	func testAFileAddedBesideAnInstallNeverRefusesIt() throws {
		let shared = try OwnedRuntimeFixtureDirectory.create()
		defer { try? FileManager.default.removeItem(at: shared) }
		let root = shared.appendingPathComponent("Product")
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
		try Data("program".utf8).write(to: root.appendingPathComponent("main"))
		let neighbour = Neighbour(in: shared)
		defer { neighbour.stop() }
		var refusals: [String] = []
		for _ in 0..<4000 {
			do {
				let tree = try OwnedRuntimeInstallTree(root: root, protected: false)
				try tree.verify()
				try tree.verifyAnchor()
				XCTAssertTrue(tree.releaseOwnedDescriptors())
			} catch { refusals.append(String(describing: error)) }
		}
		XCTAssertEqual(refusals, [])
	}
}
