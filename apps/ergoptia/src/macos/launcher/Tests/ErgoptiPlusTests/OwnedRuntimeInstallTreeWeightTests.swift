// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallTreeWeightTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Tree Weight Tests
// DESCRIPTION:
// The most bytes an installed tree may hold. It reads half a gibibyte of empty
// sparse files, so it is alone here.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallTreeWeightTests: XCTestCase {
	private var parent: URL!
	private var root: URL { parent.appendingPathComponent("Tree") }

	override func setUpWithError() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { if let parent { try FileManager.default.removeItem(at: parent) } }

	/// Each file at the largest size, then one byte above what a whole tree may weigh.
	func testATreeWeighsAtMostHalfAGibibyte() throws {
		for (name, size) in [("a", 268_435_456), ("b", 268_435_456), ("c", 1)] {
			try Data().write(to: root.appendingPathComponent(name))
			XCTAssertEqual(truncate(root.path + "/" + name, off_t(size)), 0)
		}
		try AdministratorRoom.run(as: .sameUser) { room in
			var opened: [String] = []
			let end = OwnedRuntimeInstallSystemScene(room).run([.openat], {
				_ = try OwnedRuntimeInstallTree(root: self.root, protected: false)
			}, turn: { _, arguments in
				opened.append(OwnedRuntimeInstallSystemScene.name(arguments))
				return .usual
			})
			room.equal(end.cause, "source-tree-bytes-536870913", "the cause")
			room.equal(opened.last, "c", "the file that is too much")
		}
	}
}
#endif
