// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallTreeDescriptorTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Tree Descriptor Tests
// DESCRIPTION:
// The open files a pinned tree lives on: a process with none left, the numbers
// they get, and one that is closed or replaced behind the tree at any moment of
// a check.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallTreeDescriptorTests: XCTestCase {
	private var parent: URL!
	private var root: URL { parent.appendingPathComponent("Tree") }

	override func setUpWithError() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		try FileManager.default.createDirectory(at: root.appendingPathComponent("lib"), withIntermediateDirectories: true)
		for file in ["lib/text", "main"] { try Data("text".utf8).write(to: root.appendingPathComponent(file)) }
	}
	override func tearDownWithError() throws { if let parent { try FileManager.default.removeItem(at: parent) } }

	private func tree(_ url: URL? = nil, children: Bool = true) throws -> OwnedRuntimeInstallTree {
		try OwnedRuntimeInstallTree(root: url ?? root, protected: false, includeChildren: children)
	}

	// =================================
	// ===== 1.1) Too few numbers =====
	// =================================

	/// A field report must say which step ran out, how many files were open and how many were allowed.
	func testATreeWithoutRoomNamesTheStepThatRanOut() throws {
		let parts = Array(root.pathComponents.dropFirst()), files = steadyOpenFileCount()
		var steps = [("source-root-open", "")] + parts.map { ("source-ancestor-open", "-" + $0) } + [("source-root-dup", "")]
		// Reading a folder takes one number for a moment: twice, there is none for it.
		steps += [("untraced", ""), ("untraced", ""), ("source-entry-open", "-main")]
		for (room, (step, end)) in steps.enumerated() {
			var limit = rlimit(), open = 0
			let cause = try withRoom(for: room) { () -> String in
				getrlimit(RLIMIT_NOFILE, &limit)
				open = (0..<Int32(limit.rlim_cur)).filter { fcntl($0, F_GETFD) != -1 }.count + room
				return installCause { _ = try tree() }
			}
			if step == "untraced" { XCTAssertTrue(cause.hasPrefix(step), cause) }
			else { XCTAssertEqual(cause, "\(step)-errno-\(EMFILE)-fds-\(open)-of-\(limit.rlim_cur)\(end)") }
			XCTAssertEqual(openFileCount(), files, step)
		}
		XCTAssertEqual(try withRoom(for: steps.count) { installCause { _ = try tree() } }, "accepted")
	}

	func testATreeThatCannotLendItsFolderSaysSo() throws {
		let held = try tree()
		let cause = try withRoom(for: 0) { installCause { _ = try held.duplicateRootDescriptor() } }
		XCTAssertTrue(cause.hasPrefix("source-duplicate-errno-\(EMFILE)-fds-"), cause)
	}

	// ==============================
	// ===== 1.2) The numbers =====
	// ==============================

	/// What a tree keeps or lends for long never takes the place of standard input, output or error.
	func testAFolderIsHeldAboveTheStandardNumbersOnly() throws {
		let folder = URL(fileURLWithPath: "/usr"), held = try tree(folder, children: false)
		var lent: Int32 = -1
		XCTAssertEqual(try withFree([1, 2, 3], below: 4, last: true) {
			installCause { lent = try held.duplicateRootDescriptor(); Darwin.close(lent) }
		}, "accepted")
		XCTAssertEqual(lent, 3)
		// The two folders of the path take what is free, and the tree's own root the last number.
		XCTAssertEqual(try withFree([0, 1, 3], below: 4, last: true) { installCause { _ = try tree(folder, children: false) } }, "accepted")
		let refused = try withFree([0, 1, 2], below: 3, last: true) {
			[installCause { _ = try held.duplicateRootDescriptor() }, installCause { _ = try tree(folder, children: false) }]
		}
		XCTAssertTrue(refused[0].hasPrefix("source-duplicate-errno-"), refused[0])
		XCTAssertTrue(refused[1].hasPrefix("source-root-dup-errno-"), refused[1])
	}

	// ==========================================
	// ===== 1.3) Taken away behind it =====
	// ==========================================

	func testAFolderAboveThatIsNoLongerHeldRefusesBothChecks() throws {
		let count = heldNumbers("ancestors", of: try tree()).count
		XCTAssertEqual(count, root.pathComponents.count)
		for index in 0..<count {
			let held = try tree(), number = heldNumbers("ancestors", of: held)[index]
			let copy = fcntl(number, F_DUPFD_CLOEXEC, 200)
			Darwin.close(number)
			let causes = [installCause { try held.verify() }, installCause { try held.verifyAnchor() }]
			dup2(copy, number); Darwin.close(copy)
			XCTAssertEqual(causes, ["mutated", "mutated"], "\(index)")
			XCTAssertEqual(installCause { try held.verify(); try held.verifyAnchor() }, "accepted")
		}
	}

	func testAnotherFileUnderAHeldNumberIsSeen() throws {
		let held = try tree()
		for (number, name) in zip(heldNumbers("entries", of: held), ["", "lib", "lib/text", "main"]) {
			let own = root.appendingPathComponent(name), other = parent.appendingPathComponent("other")
			try FileManager.default.copyItem(at: own, to: other)
			let copy = fcntl(number, F_DUPFD_CLOEXEC, 200), foreign = Darwin.open(other.path, O_RDONLY | O_CLOEXEC)
			dup2(foreign, number)
			let cause = installCause { try held.verify() }
			dup2(copy, number); Darwin.close(copy); Darwin.close(foreign)
			XCTAssertEqual(cause, "mutated", name)
			try FileManager.default.removeItem(at: other)
		}
		XCTAssertEqual(installCause { try held.verify() }, "accepted")
	}

	/// Nothing tells the twin from the file but its place on the disk, when both were written in the same step of the clock.
	func testATwinUnderAHeldNumberIsSeen() throws {
		let paths = [root.path + "/main", parent.path + "/twin"]
		var alike = false
		for _ in 1...50 where !alike {
			paths.forEach { Darwin.unlink($0) }
			let files = paths.map { Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644) }
			for file in files { XCTAssertEqual(Darwin.write(file, "twin", 4), 4) }
			files.forEach { Darwin.close($0) }
			var values = [stat(), stat()]
			for index in 0..<2 { XCTAssertEqual(lstat(paths[index], &values[index]), 0) }
			alike = values[0].st_ctimespec.tv_nsec == values[1].st_ctimespec.tv_nsec
				&& values[0].st_mtimespec.tv_nsec == values[1].st_mtimespec.tv_nsec
		}
		let held = try tree(), number = try XCTUnwrap(heldNumbers("entries", of: held).last)
		let copy = fcntl(number, F_DUPFD_CLOEXEC, 200), twin = Darwin.open(paths[1], O_RDONLY | O_CLOEXEC)
		dup2(twin, number)
		let cause = installCause { try held.verify() }
		dup2(copy, number); Darwin.close(copy); Darwin.close(twin)
		XCTAssertEqual(cause, "mutated")
		XCTAssertEqual(installCause { try held.verify() }, "accepted")
	}
}
