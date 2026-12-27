// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherLockDescriptorTests.swift

// ==============================================================================
// MODULE: Launcher Lock Descriptor Tests
// DESCRIPTION:
// The sole-launcher lock when it is given the first descriptor number, as for a
// launcher started with its input closed: it is held like any other.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LauncherLockDescriptorTests: XCTestCase {
	func testTheLockIsHeldOnAnyDescriptorNumber() throws {
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lock-" + UUID().uuidString)
		defer { try? FileManager.default.removeItem(at: folder) }
		let lock = LauncherInstanceLock(path: folder.appendingPathComponent("lock").path)
		let input = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10)
		XCTAssertGreaterThanOrEqual(input, 10)
		Darwin.close(STDIN_FILENO)
		defer {
			lock.release()
			XCTAssertEqual(dup2(input, STDIN_FILENO), STDIN_FILENO)
			Darwin.close(input)
		}
		XCTAssertEqual(lock.acquire(), .acquired)
		XCTAssertEqual(lock.heldDescriptor, STDIN_FILENO)
		XCTAssertTrue(lock.isHeld)
		XCTAssertEqual(lock.acquire(), .failed(errorCode: EALREADY))
	}
}
