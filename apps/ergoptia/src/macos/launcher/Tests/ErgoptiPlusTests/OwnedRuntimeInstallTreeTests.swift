// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallTreeTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Tree Tests
// DESCRIPTION:
// Pins real folders and changes them one attribute at a time: what a tree
// refuses to hold, by the exact cause it names, and what it no longer
// recognizes afterwards.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallTreeTests: XCTestCase {
	private var parent: URL!
	private var root: URL { parent.appendingPathComponent("Tree") }

	override func setUpWithError() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		try fill()
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: parent) }

	/// A folder holding a program, a folder and a text inside it.
	private func fill() throws {
		try FileManager.default.createDirectory(at: root.appendingPathComponent("lib"), withIntermediateDirectories: true)
		try write("main", "program", mode: 0o755)
		try write("lib/text", "text", mode: 0o644)
	}

	private func renew() throws {
		try FileManager.default.removeItem(at: root)
		try fill()
	}

	private func write(_ relative: String, _ text: String, mode: mode_t = 0o644) throws {
		let url = root.appendingPathComponent(relative)
		try Data(text.utf8).write(to: url)
		XCTAssertEqual(chmod(url.path, mode), 0)
	}

	private func tree(_ url: URL? = nil, children: Bool = true) throws -> OwnedRuntimeInstallTree {
		try OwnedRuntimeInstallTree(root: url ?? root, protected: false, includeChildren: children)
	}

	/// The case and check the refusal names, or "accepted".
	private func cause(_ body: () throws -> Void) -> String {
		OwnedRuntimeInstallTrail.clearLastRefusal()
		do { try body() } catch { return OwnedRuntimeInstallTrail.lastRefusal(or: error) }
		return "accepted"
	}

	func testARootIsAPlainAbsoluteFolder() throws {
		XCTAssertEqual(symlink(root.path, parent.path + "/link"), 0)
		let expected: [(URL, String)] = [
			(try XCTUnwrap(URL(string: "https://example.invalid/a")), "source-root-path"),
			(URL(fileURLWithPath: "/"), "source-root-parts"),
			(URL(fileURLWithPath: parent.path + "/absent"), "source-ancestor-stat-errno-\(ENOENT)-absent"),
			(URL(fileURLWithPath: root.path + "/main"), "source-ancestor-not-directory-main"),
			(URL(fileURLWithPath: root.path + "/main/x"), "source-ancestor-not-directory-main"),
			(URL(fileURLWithPath: parent.path + "/link"), "source-ancestor-not-directory-link"),
		]
		let descriptor = nextFreeDescriptor()
		for (url, named) in expected { XCTAssertEqual(cause { _ = try tree(url) }, named, url.path) }
		XCTAssertEqual(nextFreeDescriptor(), descriptor, "a refusal closes every folder above")
	}

	func testATreeHoldsOnlyPrivateFilesWithOneName() throws {
		let cases: [(String, () throws -> Void)] = [
			("protection-mode-775", { XCTAssertEqual(chmod(self.root.path, 0o775), 0) }),
			("protection-mode-757", { XCTAssertEqual(chmod(self.root.path + "/lib", 0o757), 0) }),
			("protection-mode-664", { XCTAssertEqual(chmod(self.root.path + "/lib/text", 0o664), 0) }),
			("protection-mode-4755", { XCTAssertEqual(chmod(self.root.path + "/main", 0o4755), 0) }),
			("source-entry-kind-10000-links-1-lib/pipe", { XCTAssertEqual(mkfifo(self.root.path + "/lib/pipe", 0o600), 0) }),
			("source-entry-kind-120000-links-1-link", { XCTAssertEqual(symlink("main", self.root.path + "/link"), 0) }),
			("source-entry-kind-100000-links-2-lib/text",
				{ XCTAssertEqual(link(self.root.path + "/lib/text", self.parent.path + "/text"), 0) }),
			("source-file-size-268435457-", {
				XCTAssertEqual(truncate(self.root.path + "/lib/text", 268_435_457), 0)
			}),
		]
		for (named, change) in cases {
			try renew()
			try change()
			let descriptor = nextFreeDescriptor()
			XCTAssertEqual(cause { _ = try tree() }, named.hasSuffix("-") ? String(named.dropLast()) : named)
			XCTAssertEqual(nextFreeDescriptor(), descriptor, named)
			// The second name lives outside the tree.
			unlink(parent.path + "/text")
		}
	}

	func testAnyChangeInsideAPinnedTreeIsSeen() throws {
		let changes: [(String, () throws -> Void)] = [
			("other bytes", { try self.write("lib/text", "TEXT") }),
			("one more file", { try self.write("lib/new", "new") }),
			("one file less", { XCTAssertEqual(unlink(self.root.path + "/lib/text"), 0) }),
			("another mode", { XCTAssertEqual(chmod(self.root.path + "/main", 0o700), 0) }),
			("a second name", { XCTAssertEqual(link(self.root.path + "/main", self.parent.path + "/main"), 0) }),
			("a replaced file", {
				XCTAssertEqual(rename(self.root.path + "/main", self.parent.path + "/main"), 0)
				try self.write("main", "program", mode: 0o755)
			}),
			("a replaced root", {
				XCTAssertEqual(rename(self.root.path, self.parent.path + "/old"), 0)
				try self.fill()
			}),
		]
		for (name, change) in changes {
			try renew()
			let held = try tree()
			XCTAssertEqual(cause { try held.verify() }, "accepted", name)
			try change()
			XCTAssertEqual(cause { try held.verify() }, "mutated", name)
			XCTAssertEqual(cause { try held.synchronize() }, "mutated", name)
			unlink(parent.path + "/main")
			try? FileManager.default.removeItem(at: parent.appendingPathComponent("old"))
		}
	}

	/// An anchor is a folder others may fill: only the folder itself must stay.
	func testAnAnchorFollowsItsFoldersAndNotTheirContent() throws {
		let above = parent.appendingPathComponent("above")
		let anchored = above.appendingPathComponent("anchor")
		let changes: [(String, String, () throws -> Void)] = [
			("a new file", "accepted", { try Data().write(to: anchored.appendingPathComponent("new")) }),
			("its mode", "mutated", { XCTAssertEqual(chmod(anchored.path, 0o700), 0) }),
			("a mode others may write", "mutated", { XCTAssertEqual(chmod(anchored.path, 0o777), 0) }),
			("a folder above it", "mutated", { XCTAssertEqual(chmod(above.path, 0o700), 0) }),
			("replaced", "mutated", {
				XCTAssertEqual(rename(anchored.path, anchored.path + "-old"), 0)
				try FileManager.default.createDirectory(at: anchored, withIntermediateDirectories: false)
			}),
			("a folder above it replaced", "mutated", {
				XCTAssertEqual(rename(above.path, self.parent.path + "/moved"), 0)
				try FileManager.default.createDirectory(at: anchored, withIntermediateDirectories: true)
			}),
			("gone", "mutated", { try FileManager.default.removeItem(at: anchored) }),
		]
		for (name, expected, change) in changes {
			try? FileManager.default.removeItem(at: above)
			try? FileManager.default.removeItem(at: parent.appendingPathComponent("moved"))
			try FileManager.default.createDirectory(at: anchored, withIntermediateDirectories: true)
			let held = try tree(anchored, children: false)
			try change()
			XCTAssertEqual(cause { try held.verifyAnchor() }, expected, name)
			// The whole tree also follows a folder above, in its own check.
			if name.hasPrefix("a folder above") { XCTAssertEqual(cause { try held.verify() }, expected, name) }
		}
	}

	func testAReleasedTreeHoldsNothingAndSaysSo() throws {
		let descriptor = nextFreeDescriptor()
		let held = try tree()
		XCTAssertNotEqual(nextFreeDescriptor(), descriptor)
		XCTAssertTrue(held.releaseOwnedDescriptors())
		XCTAssertEqual(nextFreeDescriptor(), descriptor)
		XCTAssertTrue(held.releaseOwnedDescriptors(), "a second release closes nothing")
		for step in [held.verify, held.verifyAnchor, { _ = try held.duplicateRootDescriptor() }] {
			XCTAssertEqual(cause { try step() }, "cleanupPending")
		}
	}

	/// The launcher and the helper start other programs, which must not inherit the folders they hold.
	func testEveryDescriptorOfATreeClosesInAStartedProgram() throws {
		let open = { Set((0..<Int32(256)).filter { fcntl($0, F_GETFD) != -1 }) }
		let before = open()
		let held = try tree()
		let copy = try held.duplicateRootDescriptor()
		defer { Darwin.close(copy) }
		let added = open().subtracting(before)
		XCTAssertGreaterThan(added.count, 4)
		for descriptor in added { XCTAssertNotEqual(fcntl(descriptor, F_GETFD) & FD_CLOEXEC, 0, "descriptor \(descriptor)") }
		XCTAssertEqual(cause { try held.verify() }, "accepted")
	}

	func testTwoTreesMatchByNamesKindsAndBytes() throws {
		let first = try tree()
		let other = parent.appendingPathComponent("Other")
		let changes: [(String, Bool, () throws -> Void)] = [
			("the same", true, {}),
			("other modes", true, { XCTAssertEqual(chmod(other.path + "/lib/text", 0o600), 0) }),
			("other bytes", false, { try Data("TEXT".utf8).write(to: other.appendingPathComponent("lib/text")) }),
			("another name", false, { XCTAssertEqual(rename(other.path + "/lib/text", other.path + "/lib/texu"), 0) }),
			("one more", false, { try Data().write(to: other.appendingPathComponent("zzz")) }),
			("a folder for a file", false, {
				XCTAssertEqual(unlink(other.path + "/lib/text"), 0)
				XCTAssertEqual(mkdir(other.path + "/lib/text", 0o755), 0)
			}),
		]
		for (name, matches, change) in changes {
			try? FileManager.default.removeItem(at: other)
			try FileManager.default.copyItem(at: root, to: other)
			try change()
			XCTAssertEqual(try first.matchesBytes(of: tree(other)), matches, name)
		}
	}
}
