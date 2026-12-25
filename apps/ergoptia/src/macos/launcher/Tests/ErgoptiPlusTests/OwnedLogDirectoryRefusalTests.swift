// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedLogDirectoryRefusalTests.swift

// ==============================================================================
// MODULE: Owned Log Directory Refusal Tests
// DESCRIPTION:
// The refusals of a configured log folder the usual layouts never meet: a path
// no folder can have, a folder of another user, a loop of links, and what each
// refusal shows beside its folder.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedLogDirectoryRefusalTests: XCTestCase {
	private var root: URL!

	override func setUpWithError() throws {
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent("log-refusal-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		// The resolver answers symlink-free paths, and the temporary folder can be a link.
		let resolved = try XCTUnwrap(realpath(folder.path, nil))
		defer { free(resolved) }
		root = URL(fileURLWithPath: String(cString: resolved))
	}

	override func tearDownWithError() throws {
		try FileManager.default.removeItem(at: root)
	}

	private func path(_ name: String) -> String { root.appendingPathComponent(name).path }

	private func refusal(_ path: String) -> LogDirectoryRefusal? {
		switch OwnedLogDirectoryResolver.open(path) {
		case let .failure(failure): return failure.refusal
		case let .success(directory):
			Darwin.close(directory.descriptor)
			return nil
		}
	}

	private func link(_ name: String, to target: String) throws {
		try FileManager.default.createSymbolicLink(atPath: path(name), withDestinationPath: target)
	}

	func testOnlyAnAbsoluteFolderBelowTheRootHasANormalForm() {
		let normalize = OwnedLogDirectoryResolver.normalizedAbsoluteDirectoryPath
		XCTAssertEqual(normalize("/a/b/../c/"), "/a/c")
		for refused in ["", "a/b", "/", "/a/..", "/a\0b"] {
			XCTAssertNil(normalize(refused), refused.debugDescription)
		}
	}

	/// PATH_MAX counts the terminating zero: the longest path is one byte shorter.
	func testAPathLongerThanTheSystemAcceptsIsInvalid() {
		let longest = String(String(repeating: "/abcdefgh", count: Int(PATH_MAX)).prefix(Int(PATH_MAX) - 1))
		XCTAssertNotNil(OwnedLogDirectoryResolver.normalizedAbsoluteDirectoryPath(longest))
		XCTAssertNil(OwnedLogDirectoryResolver.normalizedAbsoluteDirectoryPath(longest + "z"))
	}

	func testAFolderOfAnotherUserIsRefusedByItsRealPath() throws {
		try link("logs", to: "/usr")
		XCTAssertEqual(refusal(path("logs")), .notOwned(resolvedPath: "/usr"))
	}

	func testALoopOfLinksIsNotADanglingLink() throws {
		try link("a", to: path("b"))
		try link("b", to: path("a"))
		XCTAssertEqual(refusal(path("a")), .unavailable(errorCode: ELOOP))
	}

	/// The user reads the folder as configured, not as the links above it resolve.
	func testADanglingLinkIsNamedAsConfigured() throws {
		try FileManager.default.createDirectory(atPath: path("real"), withIntermediateDirectories: false)
		try link("real/logs", to: "/nowhere/at/all")
		try link("config", to: path("real"))
		XCTAssertEqual(refusal(path("config/logs")), .danglingSymlink(link: path("config/logs")))
	}

	/// A program started without standard input opens its folder as descriptor 0.
	func testDescriptorZeroIsAnOpenFolder() throws {
		let input = dup(STDIN_FILENO)
		Darwin.close(STDIN_FILENO)
		let opened = OwnedLogDirectoryResolver.open(root.path)
		let descriptor = try? opened.get().descriptor
		Darwin.close(STDIN_FILENO)
		if input >= 0 {
			dup2(input, STDIN_FILENO)
			Darwin.close(input)
		}
		XCTAssertEqual(descriptor, 0)
	}

	func testEachRefusalShowsItsOwnDetail() {
		XCTAssertEqual(LogDirectoryRefusal.invalidPath.detail, "")
		XCTAssertEqual(LogDirectoryRefusal.notDirectory.detail, "")
		XCTAssertEqual(LogDirectoryRefusal.danglingSymlink(link: "/l").detail, "/l")
		XCTAssertEqual(LogDirectoryRefusal.notOwned(resolvedPath: "/o").detail, "/o")
		let denied = String(cString: strerror(EACCES))
		XCTAssertFalse(denied.isEmpty)
		for refusal in [LogDirectoryRefusal.accessDenied(errorCode: EACCES), .cannotCreate(errorCode: EACCES),
						.cannotSetPermissions(errorCode: EACCES), .unavailable(errorCode: EACCES)] {
			XCTAssertEqual(refusal.detail, denied)
		}
	}

	func testEachDiagnosticNamesTheFolderAndTheCause() {
		let denied = String(cString: strerror(EACCES))
		let expected: [(LogDirectoryRefusal, String)] = [
			(.invalidPath, "log folder /f is not an absolute directory path"),
			(.danglingSymlink(link: "/l"),
				"log folder /f cannot be used: /l is a symbolic link whose target does not exist"),
			(.accessDenied(errorCode: EACCES), "macOS denied access to log folder /f (\(denied))"),
			(.notDirectory, "log folder /f is not a directory"),
			(.notOwned(resolvedPath: "/o"), "log folder /f resolves to /o, which is not owned by the current user"),
			(.cannotCreate(errorCode: EACCES), "log folder /f could not be created (\(denied))"),
			(.cannotSetPermissions(errorCode: EACCES),
				"log folder /f could not be restricted to the current user (\(denied))"),
			(.unavailable(errorCode: EACCES), "log folder /f cannot be opened (\(denied))"),
		]
		for (refusal, text) in expected {
			XCTAssertEqual(LogDirectoryFailure(path: "/f", refusal: refusal).diagnostic, text)
		}
	}
}
