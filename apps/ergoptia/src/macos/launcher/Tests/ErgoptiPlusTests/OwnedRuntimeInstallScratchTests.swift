// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallScratchTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Scratch Tests
// DESCRIPTION:
// A runtime being written before it has its final name: the rights of each file
// from its first moment, a disk that takes only a part, the publication and the
// removal of exactly what was created.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallScratchTests: XCTestCase {
	private var parent: URL!
	private var place: URL { parent.appendingPathComponent("Copy") }
	private var runtime: URL { parent.appendingPathComponent("Runtime") }

	override func setUpWithError() throws { parent = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws {
		guard let parent else { return }
		chmod(parent.path, 0o755)
		try FileManager.default.removeItem(at: parent)
	}

	private func scratch(_ url: URL? = nil, created: ((String, Int32) throws -> Void)? = nil) throws -> OwnedRuntimeInstallScratch {
		try OwnedRuntimeInstallScratch(destination: url ?? place, protected: false, afterCreation: created)
	}
	private func contents(_ url: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: url.path).sorted() }
	private func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

	// ===================================
	// ===== 1.1) Names and rights =====
	// ===================================

	func testAQuestionMarkIsANameLikeAnother() throws {
		let scratch = try scratch(parent.appendingPathComponent("?"))
		try scratch.directory("?")
		try scratch.file("?/?", data: Data("odd".utf8), executable: 0)
		XCTAssertEqual(try text(parent.appendingPathComponent("?/?/?")), "odd")
	}

	/// A name that ends early for the system would create another folder than the one asked for.
	func testANameCutByItsEndSignCreatesNothing() throws {
		let url = try XCTUnwrap(URL(string: "file://" + parent.path + "/Copy%00more"))
		guard url.lastPathComponent.contains("\0") else { return }
		XCTAssertEqual(installCause { _ = try scratch(url) }, "destination")
		XCTAssertEqual(try contents(parent), [])
	}

	func testAFileIsItsOwnersAloneUntilItIsWhole() throws {
		let previous = umask(0)
		defer { umask(previous) }
		var modes: [String: mode_t] = [:]
		let scratch = try scratch(created: { name, descriptor in
			var value = stat()
			XCTAssertEqual(fstat(descriptor, &value), 0)
			modes[name] = value.st_mode & 0o7777
		})
		try scratch.file("main", data: Data("main".utf8), executable: 0o111)
		XCTAssertEqual(modes, ["": 0o755, "main": 0o600])
	}

	// ====================================
	// ===== 1.2) Files and numbers =====
	// ====================================

	func testAScratchWithoutRoomSaysWhatStopped() throws {
		let scratch = try scratch()
		XCTAssertEqual(try withRoom(for: 0) { installCause { try scratch.directory("lib") } }, "cleanupPending", "it exists and is not held")
		XCTAssertEqual(try withRoom(for: 0) { installCause { try scratch.file("main", data: Data(), executable: 0) } }, "copy")
		XCTAssertEqual(try contents(place), ["lib"])
	}

	func testNumberZeroHoldsAFolderOrAFileLikeAnother() throws {
		try withFree([0], below: 3) {
			let scratch = try scratch(), files = steadyOpenFileCount()
			try scratch.directory("lib")
			XCTAssertEqual(fcntl(STDIN_FILENO, F_GETFD) & FD_CLOEXEC, FD_CLOEXEC)
			XCTAssertEqual(openFileCount(), files + 1)
			XCTAssertTrue(scratch.retire())
		}
		try withFree([], below: 3) {
			let scratch = try scratch()
			Darwin.close(STDIN_FILENO)
			try scratch.file("main", data: Data("main".utf8), executable: 0)
			XCTAssertEqual(try text(place.appendingPathComponent("main")), "main")
			XCTAssertTrue(scratch.retire())
			dup2(STDERR_FILENO, STDIN_FILENO)
		}
	}

	func testAFileThatCannotBeWrittenOrCannotReachTheDiskIsRefused() throws {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(Darwin.pipe(&ends), 0)
		defer { ends.forEach { Darwin.close($0) } }
		for (name, other) in [("a file open for reading alone", ends[0]), ("a pipe, which no disk keeps", ends[1])] {
			let scratch = try scratch(created: { relative, descriptor in
				if !relative.isEmpty { XCTAssertEqual(dup2(other, descriptor), descriptor) }
			})
			XCTAssertEqual(installCause { try scratch.file("main", data: Data("main".utf8), executable: 0) }, "copy", name)
			try FileManager.default.removeItem(at: place)
		}
	}

	// =======================================
	// ===== 1.3) Publication and removal =====
	// =======================================

	func testNothingIsPublishedOrRemovedInAFolderThatChanged() throws {
		let scratch = try scratch()
		try scratch.file("main", data: Data("main".utf8), executable: 0)
		XCTAssertEqual(chmod(parent.path, 0o777), 0)
		XCTAssertEqual(installCause { try scratch.publishRuntime() }, "mutated")
		XCTAssertFalse(scratch.retire())
		XCTAssertEqual(try contents(parent), ["Copy"])
		XCTAssertEqual(try contents(place), ["main"])
		XCTAssertEqual(chmod(parent.path, 0o755), 0)
		XCTAssertTrue(scratch.retire(), "the same scratch may try again")
	}

	/// The name and the number may both lead to one other folder: it is still not the one that was created.
	func testOnlyTheVeryFileThatWasCreatedIsPublishedOrRemoved() throws {
		let scratch = try scratch()
		try scratch.file("main", data: Data("main".utf8), executable: 0)
		for (index, name) in [(0, ""), (1, "/main")] {
			let path = place.path + name, number = heldNumbers("nodes", of: scratch)[index], own = fcntl(number, F_DUPFD_CLOEXEC, 200)
			XCTAssertEqual(Darwin.rename(path, parent.path + "/former"), 0)
			if index == 0 { XCTAssertEqual(mkdir(path, 0o755), 0) } else { try Data("user".utf8).write(to: URL(fileURLWithPath: path)) }
			let other = Darwin.open(path, O_RDONLY | O_CLOEXEC)
			dup2(other, number)
			Darwin.close(other)
			if index == 0 { XCTAssertEqual(installCause { try scratch.publishRuntime() }, "mutated") } else {
				XCTAssertFalse(scratch.retire())
				XCTAssertEqual(try text(URL(fileURLWithPath: path)), "user")
			}
			XCTAssertEqual(remove(path), 0)
			XCTAssertEqual(Darwin.rename(parent.path + "/former", path), 0)
			dup2(own, number); Darwin.close(own)
		}
		XCTAssertFalse(FileManager.default.fileExists(atPath: runtime.path))
		XCTAssertTrue(scratch.retire())
	}

	func testAPublishedRuntimeIsKeptEvenUnderItsFirstName() throws {
		let scratch = try scratch()
		try scratch.file("main", data: Data("main".utf8), executable: 0)
		try scratch.publishRuntime()
		XCTAssertEqual(Darwin.rename(runtime.path, place.path), 0)
		XCTAssertFalse(scratch.retire())
		XCTAssertEqual(try contents(place), ["main"])
	}

	/// The numbers of the removed folders now lead elsewhere: nothing more is written through them.
	func testNothingIsWrittenThroughTheNumberOfARemovedFolder() throws {
		let foreign = parent.appendingPathComponent("foreign")
		try FileManager.default.createDirectory(at: foreign, withIntermediateDirectories: false)
		let scratch = try scratch()
		try scratch.directory("lib")
		let numbers = heldNumbers("nodes", of: scratch)
		XCTAssertTrue(scratch.retire())
		let other = Darwin.open(foreign.path, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(other) }
		for number in numbers where number != other { XCTAssertEqual(dup2(other, number), number) }
		defer { for number in numbers where number != other { Darwin.close(number) } }
		for name in ["late", "lib/late"] {
			XCTAssertEqual(installCause { try scratch.file(name, data: Data(), executable: 0) }, "copy", name)
			XCTAssertEqual(installCause { try scratch.directory(name) }, "copy", name)
		}
		XCTAssertEqual(try contents(foreign), [])
	}
}
