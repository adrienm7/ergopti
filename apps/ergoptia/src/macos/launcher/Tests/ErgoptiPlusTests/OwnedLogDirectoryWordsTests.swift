// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedLogDirectoryWordsTests.swift

// ==============================================================================
// MODULE: Owned Log Directory Words Tests
// DESCRIPTION:
// What a refused log folder tells the user: which folder, what is wrong with it and
// what the system said. And which paths are no folder to begin with.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedLogDirectoryWordsTests: XCTestCase {
	private let folder = "/Volumes/Work/logs"

	func testARefusalNamesTheFolderAndItsCause() {
		let denied = String(cString: strerror(EACCES))
		let causes: [(LogDirectoryRefusal, detail: String)] = [
			(.invalidPath, ""), (.notDirectory, ""),
			(.danglingSymlink(link: "/Volumes/Work/link"), "/Volumes/Work/link"),
			(.notOwned(resolvedPath: "/Users/other/logs"), "/Users/other/logs"),
			(.accessDenied(errorCode: EACCES), denied), (.cannotCreate(errorCode: EACCES), denied),
			(.cannotSetPermissions(errorCode: EACCES), denied), (.unavailable(errorCode: EACCES), denied),
		]
		var said: Set<String> = []
		for (refusal, detail) in causes {
			let words = LogDirectoryFailure(path: folder, refusal: refusal).diagnostic
			XCTAssertEqual(refusal.detail, detail, "\(refusal)")
			XCTAssertTrue(words.contains(folder), words)
			XCTAssertTrue(words.contains(detail) || detail.isEmpty, words)
			said.insert(words)
		}
		XCTAssertFalse(denied.isEmpty)
		XCTAssertEqual(said.count, causes.count, "each cause has its own words")
	}

	func testAPathThatCannotBeAFolderIsRefusedBeforeAnythingIsMade() {
		let limit = Int(PATH_MAX)
		for path in ["", "logs", "/", "//", "/logs/..", "/lo\0gs", "/" + String(repeating: "a", count: limit - 1)] {
			XCTAssertNil(OwnedLogDirectoryResolver.normalizedAbsoluteDirectoryPath(path), String(path.prefix(20)))
		}
		XCTAssertEqual(OwnedLogDirectoryResolver.normalizedAbsoluteDirectoryPath("/logs/./here/"), "/logs/here")
		let longest = "/" + String(repeating: "a", count: limit - 2)
		XCTAssertEqual(OwnedLogDirectoryResolver.normalizedAbsoluteDirectoryPath(longest), longest)
	}
}
