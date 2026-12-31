// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallTreeRefusalTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Tree Refusal Tests
// DESCRIPTION:
// The places, names, sizes and bytes a pinned tree takes and those it refuses,
// by the first cause met, and the change behind an unchanged date that only the
// bytes tell.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallTreeRefusalTests: XCTestCase {
	private var parent: URL!
	private var root: URL { parent.appendingPathComponent("Tree") }

	override func setUpWithError() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { if let parent { try FileManager.default.removeItem(at: parent) } }

	private func write(_ relative: String, _ data: Data = Data("text".utf8), mode: mode_t = 0o644) throws {
		let url = root.appendingPathComponent(relative)
		try data.write(to: url)
		XCTAssertEqual(chmod(url.path, mode), 0)
	}
	private func tree(_ url: URL? = nil, protected: Bool = false, children: Bool = true) throws -> OwnedRuntimeInstallTree {
		try OwnedRuntimeInstallTree(root: url ?? root, protected: protected, includeChildren: children)
	}
	private func place(_ text: String) throws -> URL { try XCTUnwrap(URL(string: text), text) }

	func testAPlaceIsAWholePathWithoutADetour() throws {
		let start = "file://" + parent.path
		let expected = [
			(start + "//Tree", "source-root-path"), (start + "/Tree%00/", "source-root-path"), (start + "/Tree/../Tree", "source-root-parts"),
			(start + "/./Tree", "source-root-parts"), ("file:relative", "source-root-path"),
		]
		for (text, named) in expected {
			let url = try place(text)
			// Where the system already cuts the name at its end sign, nothing of it is left to refuse.
			if text.contains("%00"), !url.path.contains("\0") { continue }
			XCTAssertEqual(installCause { _ = try tree(url) }, named, text)
		}
	}

	func testAQuestionMarkIsANameLikeAnother() throws {
		let odd = root.appendingPathComponent("?")
		try FileManager.default.createDirectory(at: odd, withIntermediateDirectories: false)
		try write("?/?")
		XCTAssertEqual(installCause { _ = try tree() }, "accepted")
		XCTAssertEqual(installCause { _ = try tree(odd) }, "accepted")
	}

	/// The first thing wrong is the one named, before anything after it is looked at.
	func testTheFirstCauseMetIsTheOneNamed() throws {
		XCTAssertEqual(symlink("a", root.path + "/z"), 0)
		XCTAssertEqual(installCause { _ = try tree() }, "source-entry-kind-120000-links-1-z")
		try write("a", mode: 0o664)
		XCTAssertEqual(installCause { _ = try tree() }, "protection-mode-664")
		XCTAssertEqual(chmod(root.path, 0o775), 0)
		XCTAssertEqual(installCause { _ = try tree() }, "protection-mode-775")
	}

	/// An installed runtime is the administrator's alone all the way up: the first folder above it that others may
	/// write to is refused by its rights, one of another account by its owner. A runtime built in /tmp meets the first.
	func testAProtectedTreeSaysWhyAFolderAboveIsNotTheAdministratorsAlone() throws {
		let program = Bundle(for: Self.self).bundleURL.resolvingSymlinksInPath()
		var place = URL(fileURLWithPath: "/"), cause: String?
		for part in program.pathComponents.dropFirst() where cause == nil {
			place.appendPathComponent(part)
			var value = stat()
			XCTAssertEqual(lstat(place.path, &value), 0, place.path)
			if value.st_mode & 0o022 != 0 { cause = "mode-" + String(value.st_mode & 0o7777, radix: 8) } else if value.st_uid != 0 { cause = "owner-\(value.st_uid)" }
		}
		let expected = try XCTUnwrap(cause, "the tests are built in a folder of the account that runs them")
		XCTAssertEqual(installCause { _ = try tree(place, protected: true, children: false) }, "protection-" + expected)
	}

	func testATreeHoldsAtMostFourThousandAndNinetySixEntries() throws {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		var wide = rlimit(rlim_cur: 8192, rlim_max: former.rlim_max)
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &wide), 0)
		defer { XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0) }
		// The root is one of them.
		for index in 1..<4096 { Darwin.close(Darwin.open(root.path + "/\(index)", O_CREAT | O_WRONLY, 0o600)) }
		XCTAssertEqual(installCause { _ = try tree() }, "accepted")
		Darwin.close(Darwin.open(root.path + "/more", O_CREAT | O_WRONLY, 0o600))
		XCTAssertEqual(installCause { _ = try tree() }, "source-entry-limit-4096")
	}

	/// A program that has the file mapped changes its bytes, and some systems stamp the file only later.
	func testBytesChangedThroughAMappingAreSeen() throws {
		try write("a", Data(repeating: 7, count: 100))
		let descriptor = Darwin.open(root.path + "/a", O_RDWR)
		XCTAssertGreaterThanOrEqual(descriptor, 0)
		let mapped = mmap(nil, 100, PROT_READ | PROT_WRITE, MAP_SHARED, descriptor, 0)
		XCTAssertNotEqual(mapped, MAP_FAILED)
		defer { munmap(mapped, 100); Darwin.close(descriptor) }
		XCTAssertEqual(mapped?.load(fromByteOffset: 50, as: UInt8.self), 7)
		let held = try tree()
		mapped?.storeBytes(of: 8, toByteOffset: 50, as: UInt8.self)
		XCTAssertEqual(installCause { try held.verify() }, "mutated")
	}

	func testAFileCutWhileItIsCopiedIsNamedWithHowFarItWasRead() throws {
		try write("a"); try write("b", Data(repeating: 7, count: 70_000))
		let held = try tree(), copy = parent.appendingPathComponent("Copy")
		let cause = installCause {
			try held.copy(into: copy, afterCreatedFile: { _ in XCTAssertEqual(truncate(self.root.path + "/b", 65_536), 0) })
		}
		XCTAssertTrue(cause.hasPrefix("source-file-read-0-errno-"), cause)
		XCTAssertTrue(cause.hasSuffix("-at-65536-of-70000"), cause)
	}

	/// The copy holds what was pinned, never what another program added since.
	func testAFileThatGrowsWhileItIsCopiedIsCopiedAtItsPinnedSize() throws {
		try write("a"); try write("b", Data(repeating: 7, count: 70_000))
		let held = try tree(), copy = parent.appendingPathComponent("Copy")
		XCTAssertEqual(installCause {
			try held.copy(into: copy, afterCreatedFile: { _ in
				let more = try XCTUnwrap(FileHandle(forWritingAtPath: self.root.path + "/b"))
				try more.seekToEnd()
				try more.write(contentsOf: Data(repeating: 8, count: 50_000))
				try more.close()
			})
		}, "mutated")
		XCTAssertEqual(try Data(contentsOf: copy.appendingPathComponent("b")), Data(repeating: 7, count: 70_000))
	}

	func testASourceThatChangedIsNotEvenBegunToBeCopied() throws {
		try write("a")
		let held = try tree(), copy = parent.appendingPathComponent("Copy")
		try write("b")
		XCTAssertEqual(installCause { try held.copy(into: copy) }, "mutated")
		XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
	}

	/// Each created file is announced, and the source is looked at again before the copy is.
	func testACopyAnnouncesEachFileAndJudgesItsSourceFirst() throws {
		try FileManager.default.createDirectory(at: root.appendingPathComponent("lib"), withIntermediateDirectories: false)
		try write("a"); try write("lib/b"); try write("z")
		var created: [String] = []
		let copy = parent.appendingPathComponent("Copy")
		XCTAssertEqual(installCause {
			try tree().copy(into: copy, afterCreatedFile: { url in
				created.append(String(url.path.dropFirst(copy.path.count + 1)))
				guard created.count == 3 else { return }
				try self.write("late")
				XCTAssertEqual(symlink("a", copy.path + "/link"), 0)
			})
		}, "mutated")
		XCTAssertEqual(created, ["a", "lib/b", "z"])
	}

	func testACopyThatIsNotItsSourceIsRefused() throws {
		try write("a"); try write("b")
		let copy = parent.appendingPathComponent("Copy")
		XCTAssertEqual(installCause {
			try tree().copy(into: copy, afterCreatedFile: { try Data("TEXT".utf8).write(to: $0) })
		}, "copy")
	}

	func testATreeIsComparedOnlyWhileBothAreAsTheyWerePinned() throws {
		try write("a")
		let other = parent.appendingPathComponent("Other")
		for changed in [root, other] {
			try? FileManager.default.removeItem(at: other)
			try FileManager.default.copyItem(at: root, to: other)
			let first = try tree(), second = try tree(other)
			XCTAssertTrue(try first.matchesBytes(of: second))
			try Data().write(to: changed.appendingPathComponent("late"))
			XCTAssertEqual(installCause { _ = try first.matchesBytes(of: second) }, "mutated", changed.lastPathComponent)
			try FileManager.default.removeItem(at: changed.appendingPathComponent("late"))
		}
	}
}
