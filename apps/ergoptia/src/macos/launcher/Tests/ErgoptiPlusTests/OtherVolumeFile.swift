// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OtherVolumeFile.swift

// ==============================================================================
// MODULE: Other Volume File
// DESCRIPTION:
// A file's number names it on its own volume only. This makes a file that carries
// the number of another one, on another volume: whoever compares the numbers and
// forgets the volume takes one for the other.
// ==============================================================================

import Darwin
import Foundation
import XCTest

enum OtherVolumeFile {
	/// Makes a file on another volume with the number and the rights of this one.
	/// - Parameters:
	///   - path: The file to resemble.
	///   - contents: What the new one holds.
	/// - Returns: The new file's path. Only the memory disks of Linux number their files from one upwards, so
	///   elsewhere no file can be given a chosen number: the test says that it was skipped.
	static func sameNumber(as path: String, contents: Data) throws -> String {
		#if os(Linux)
		var wanted = stat()
		XCTAssertEqual(lstat(path, &wanted), 0)
		let place = "/dev/shm/" + UUID().uuidString
		while true {
			XCTAssertTrue(FileManager.default.createFile(atPath: place, contents: contents))
			var made = stat()
			XCTAssertEqual(lstat(place, &made), 0)
			XCTAssertNotEqual(made.st_dev, wanted.st_dev)
			if made.st_ino == wanted.st_ino { break }
			XCTAssertEqual(Darwin.unlink(place), 0)
			if made.st_ino > wanted.st_ino { throw POSIXError(.ERANGE) }
		}
		XCTAssertEqual(Darwin.chmod(place, wanted.st_mode & 0o7777), 0)
		return place
		#else
		throw XCTSkip("only the memory disks of Linux number their files from one upwards")
		#endif
	}
}
