// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallCopyTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Copy Tests
// DESCRIPTION:
// Copies a real tree and publishes or removes the copy: every byte and mode of
// the result, whatever the process's file mask, and the files of someone else
// that a cleanup must leave.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallCopyTests: XCTestCase {
	private var parent: URL!
	private var destination: URL { parent.appendingPathComponent("Copy") }

	override func setUpWithError() throws { parent = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: parent) }

	private func scratch() throws -> OwnedRuntimeInstallScratch {
		try OwnedRuntimeInstallScratch(destination: destination, protected: false)
	}

	/// A scratch holding a folder, a file inside it and a file beside it.
	private func filled() throws -> OwnedRuntimeInstallScratch {
		let scratch = try scratch()
		try scratch.directory("lib")
		try scratch.file("lib/text", data: Data("text".utf8), executable: 0)
		try scratch.file("main", data: Data("main".utf8), executable: 0o111)
		return scratch
	}

	private func mode(_ url: URL) -> mode_t? {
		var attributes = stat()
		return lstat(url.path, &attributes) == 0 ? attributes.st_mode & 0o7777 : nil
	}

	private func assertRefuses(_ expected: OwnedRuntimeInstallFailure, _ name: String = "", line: UInt = #line,
							   _ body: () throws -> Void) {
		XCTAssertThrowsError(try body(), name, line: line) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line)
		}
	}

	func testACopyHasEveryByteAndTheModesOfAPublishedRuntime() throws {
		let source = parent.appendingPathComponent("Source")
		try FileManager.default.createDirectory(at: source.appendingPathComponent("a/b"), withIntermediateDirectories: true)
		// Around the size read at once, and empty.
		let sizes = ["empty": 0, "a/one": 1, "a/b/exact": 65_536, "a/b/large": 200_001]
		for (name, size) in sizes {
			let bytes = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 / 257) })
			try bytes.write(to: source.appendingPathComponent(name))
			XCTAssertEqual(chmod(source.path + "/" + name, name == "a/one" ? 0o700 : 0o600), 0)
		}
		XCTAssertEqual(chmod(source.path + "/a", 0o700), 0)
		// The administrator helper runs under this private mask.
		let previous = umask(0o077)
		defer { umask(previous) }
		let filesBefore = openFileCount()
		try OwnedRuntimeInstallTree(root: source, protected: false).copy(into: destination)
		XCTAssertEqual(openFileCount(), filesBefore)
		for name in sizes.keys {
			XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent(name)),
				try Data(contentsOf: source.appendingPathComponent(name)), name)
			// Only the owner could run it: everyone reads the copy, and the same bit stays.
			XCTAssertEqual(mode(destination.appendingPathComponent(name)), name == "a/one" ? 0o744 : 0o644, name)
		}
		for folder in ["", "a", "a/b"] { XCTAssertEqual(mode(destination.appendingPathComponent(folder)), 0o755, folder) }
		assertRefuses(.destination, "a copy never replaces one") {
			try OwnedRuntimeInstallTree(root: source, protected: false).copy(into: destination)
		}
	}

	func testNamesStayInsideFoldersTheScratchMade() throws {
		let scratch = try filled()
		for relative in ["", ".", "..", "../x", "lib/..", "lib//x", "/x", "x/", "absent/x", "main/x", "a\0b"] {
			assertRefuses(.copy, relative.debugDescription) { try scratch.directory(relative) }
			assertRefuses(.copy, relative.debugDescription) { try scratch.file(relative, data: Data(), executable: 0) }
		}
		assertRefuses(.copy, "a folder twice") { try scratch.directory("lib") }
		assertRefuses(.copy, "a file twice") { try scratch.file("main", data: Data(), executable: 0) }
		XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("main"), encoding: .utf8), "main")
	}

	func testARetiredScratchLeavesNothing() throws {
		let filesBefore = openFileCount()
		do {
			let scratch = try filled()
			XCTAssertTrue(scratch.retire())
			XCTAssertTrue(scratch.retire(), "there is nothing left to remove")
			assertRefuses(.copy, "its folders are gone") { try scratch.directory("lib") }
			assertRefuses(.destination, "there is nothing to publish") { try scratch.publishRuntime() }
		}
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: parent.path), [])
		XCTAssertEqual(openFileCount(), filesBefore)
		do { _ = try filled() }
		XCTAssertEqual(openFileCount(), filesBefore, "a forgotten scratch closes its files too")
	}

	func testAScratchNeverRemovesWhatIsNotItsOwn() throws {
		let copy = destination.path, main = copy + "/main"
		let changes: [(String, String, () throws -> Void)] = [
			("a foreign file", copy + "/lib/foreign", { try Data("user".utf8).write(to: URL(fileURLWithPath: copy + "/lib/foreign")) }),
			("a second name", main, { XCTAssertEqual(link(main, copy + "-main"), 0) }),
			("a replaced file", main, {
				XCTAssertEqual(rename(main, copy + "-main"), 0)
				try Data("user".utf8).write(to: URL(fileURLWithPath: main))
			}),
			("a link", main, {
				XCTAssertEqual(rename(main, copy + "-main"), 0)
				XCTAssertEqual(symlink(copy + "-main", main), 0)
			}),
		]
		for (name, kept, change) in changes {
			let scratch = try filled()
			try change()
			XCTAssertFalse(scratch.retire(), name)
			XCTAssertNotNil(mode(URL(fileURLWithPath: kept)), name)
			try FileManager.default.removeItem(at: destination)
			unlink(copy + "-main")
		}
	}

	func testAScratchIsPublishedOnceUnderTheRuntimeName() throws {
		let runtime = parent.appendingPathComponent("Runtime")
		let scratch = try filled()
		try FileManager.default.createDirectory(at: runtime, withIntermediateDirectories: false)
		assertRefuses(.destination, "a runtime is never replaced") { try scratch.publishRuntime() }
		try FileManager.default.removeItem(at: runtime)
		try scratch.publishRuntime()
		XCTAssertEqual(try String(contentsOf: runtime.appendingPathComponent("lib/text"), encoding: .utf8), "text")
		XCTAssertNil(mode(destination))
		assertRefuses(.destination, "once") { try scratch.publishRuntime() }
		XCTAssertFalse(scratch.retire(), "a published runtime is never removed")
		XCTAssertNotNil(mode(runtime))
	}

	func testAScratchWhoseFolderWasSwappedIsNotPublished() throws {
		let scratch = try filled()
		XCTAssertEqual(rename(destination.path, destination.path + "-old"), 0)
		assertRefuses(.mutated, "gone") { try scratch.publishRuntime() }
		try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
		assertRefuses(.mutated, "another folder") { try scratch.publishRuntime() }
		XCTAssertFalse(scratch.retire())
		XCTAssertNil(mode(parent.appendingPathComponent("Runtime")))
	}

	// MARK: - The descriptor budget and the trail

	/// What a body writes on the standard error.
	private func errors(_ body: () -> Void) throws -> String {
		let file = parent.appendingPathComponent("errors").path
		let captured = Darwin.open(file, O_RDWR | O_CREAT | O_TRUNC, 0o600), saved = dup(STDERR_FILENO)
		dup2(captured, STDERR_FILENO)
		body()
		dup2(saved, STDERR_FILENO)
		Darwin.close(saved)
		Darwin.close(captured)
		return try String(contentsOfFile: file, encoding: .utf8)
	}

	func testTheBudgetIsRaisedOnlyAsFarAsItIsAllowed() throws {
		let raise = { (soft: rlim_t, hard: rlim_t, read: Int32, written: Int32) -> (rlim_t, rlim_t?) in
			var asked: rlim_t?
			let result = OwnedRuntimeDescriptorBudget.raiseSoftLimit(
				read: { $0 = rlimit(rlim_cur: soft, rlim_max: hard); errno = EPERM; return read },
				write: { asked = $0.rlim_cur; errno = EINVAL; return written })
			return (result, asked)
		}
		let wanted = OwnedRuntimeDescriptorBudget.wanted, trail = "OWNED_RUNTIME_INSTALL_TRAIL|fd-limit-"
		let cases: [(rlim_t, rlim_t, Int32, Int32, rlim_t, rlim_t?, String)] = [
			(256, wanted * 2, 0, 0, wanted, wanted, "256-to-\(wanted)\n"),
			(256, 1024, 0, 0, 1024, 1024, "256-to-1024\n"),
			(256, 1024, 0, -1, 256, 1024, "256-kept-errno-\(EINVAL)\n"),
			(1024, 1024, 0, 0, 1024, nil, ""),
			(256, 1024, -1, 0, 0, nil, "unreadable-errno-\(EPERM)\n"),
		]
		for (soft, hard, read, written, expected, asked, line) in cases {
			var outcome: (rlim_t, rlim_t?) = (0, nil)
			let text = try errors { outcome = raise(soft, hard, read, written) }
			XCTAssertEqual(outcome.0, expected, line)
			XCTAssertEqual(outcome.1, asked, line)
			XCTAssertEqual(text, line.isEmpty ? "" : trail + line)
		}
	}

	func testExhaustionCountsTheOpenDescriptors() {
		let count = { (code: Int32) in
			Int(OwnedRuntimeDescriptorBudget.errnoDetail(code).split(separator: "-")[3]) ?? -1
		}
		let before = count(ENFILE)
		let opened = (0..<50).map { _ in Darwin.open("/dev/null", O_RDONLY) }
		defer { for descriptor in opened { Darwin.close(descriptor) } }
		// The system's own libraries may open a timer or two meanwhile.
		XCTAssertTrue((50..<60).contains(count(EMFILE) - before))
	}

	func testTheLastRefusalBelongsToItsThreadAndCanBeForgotten() {
		OwnedRuntimeInstallTrail.clearLastRefusal()
		XCTAssertEqual(OwnedRuntimeInstallTrail.lastRefusal(or: OwnedRuntimeInstallFailure.copy), "untraced-copy")
		_ = OwnedRuntimeInstallFailure.traced(.protection, "check")
		XCTAssertEqual(OwnedRuntimeInstallTrail.lastRefusal(or: OwnedRuntimeInstallFailure.copy), "protection-check")
		let other = expectation(description: "another thread")
		Thread.detachNewThread {
			XCTAssertEqual(OwnedRuntimeInstallTrail.lastRefusal(or: OwnedRuntimeInstallFailure.copy), "untraced-copy")
			other.fulfill()
		}
		wait(for: [other], timeout: 10)
		_ = OwnedRuntimeInstallFailure.traced(.mutated)
		XCTAssertEqual(OwnedRuntimeInstallTrail.lastRefusal(or: OwnedRuntimeInstallFailure.copy), "mutated")
		OwnedRuntimeInstallTrail.clearLastRefusal()
	}
}
