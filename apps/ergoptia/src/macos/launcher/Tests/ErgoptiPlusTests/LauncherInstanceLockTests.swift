// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherInstanceLockTests.swift

// ==============================================================================
// MODULE: Launcher Instance Lock Tests
// DESCRIPTION:
// The descriptor behind the sole-launcher lock: it exists only while the lock is
// held, it is closed by every way out, its file is private, and a refusal of the
// system is told apart from another launcher.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LauncherInstanceLockTests: XCTestCase {
	private var folder: URL!
	private var path: String { folder.appendingPathComponent("launcher.lock").path }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("instance-lock-" + UUID().uuidString)
	}

	override func tearDownWithError() throws {
		try? FileManager.default.removeItem(at: folder)
	}

	private func isOpen(_ descriptor: Int32) -> Bool { fcntl(descriptor, F_GETFD) >= 0 }

	private func permissions(_ path: String) -> mode_t {
		var attributes = stat()
		XCTAssertEqual(stat(path, &attributes), 0)
		return attributes.st_mode & 0o777
	}

	func testTheDescriptorLivesExactlyAsLongAsTheLock() throws {
		let lock = LauncherInstanceLock(path: path)
		XCTAssertFalse(lock.isHeld)
		XCTAssertNil(lock.heldDescriptor)
		XCTAssertEqual(lock.acquire(), .acquired)
		XCTAssertTrue(lock.isHeld)
		let descriptor = try XCTUnwrap(lock.heldDescriptor)
		XCTAssertTrue(isOpen(descriptor))
		lock.release()
		XCTAssertFalse(isOpen(descriptor))
		XCTAssertFalse(lock.isHeld)
		XCTAssertNil(lock.heldDescriptor)
		XCTAssertEqual(lock.acquire(), .acquired, "a released lock can be taken again by its owner")
	}

	/// The descriptor's number is free once released: whoever opens it next keeps it.
	func testASecondReleaseClosesNobodyElsesDescriptor() throws {
		let lock = LauncherInstanceLock(path: path)
		XCTAssertEqual(lock.acquire(), .acquired)
		let number = try XCTUnwrap(lock.heldDescriptor)
		lock.release()
		let other = Darwin.open("/dev/null", O_RDONLY)
		defer { Darwin.close(other) }
		XCTAssertEqual(other, number, "the lowest free number is given again")
		lock.release()
		XCTAssertTrue(isOpen(other))
	}

	func testAForgottenLockIsReleasedWithItsOwner() throws {
		var owner: LauncherInstanceLock? = LauncherInstanceLock(path: path)
		XCTAssertEqual(owner?.acquire(), .acquired)
		let descriptor = try XCTUnwrap(owner?.heldDescriptor)
		owner = nil
		XCTAssertFalse(isOpen(descriptor))
		XCTAssertEqual(LauncherInstanceLock(path: path).acquire(), .acquired)
	}

	/// A copy of the descriptor shares the lock: closing alone would leave it held.
	func testAReleaseFreesTheLockUnderACopyOfItsDescriptor() throws {
		let lock = LauncherInstanceLock(path: path)
		XCTAssertEqual(lock.acquire(), .acquired)
		let copy = dup(try XCTUnwrap(lock.heldDescriptor))
		defer { Darwin.close(copy) }
		lock.release()
		XCTAssertEqual(LauncherInstanceLock(path: path).acquire(), .acquired)
	}

	func testTheFolderAndTheFileArePrivateToTheUser() {
		let previous = umask(0)
		defer { umask(previous) }
		XCTAssertEqual(LauncherInstanceLock(path: path).acquire(), .acquired)
		XCTAssertEqual(permissions(folder.path), 0o700)
		XCTAssertEqual(permissions(path), 0o600)
	}

	func testARefusalOfTheSystemIsNotAnotherLauncher() throws {
		XCTAssertEqual(LauncherInstanceLock(path: folder.path + "/absent/launcher.lock").acquire(),
			.failed(errorCode: ENOENT), "the parent of the folder is missing")
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: "/dev/null")
		let lock = LauncherInstanceLock(path: path)
		XCTAssertEqual(lock.acquire(), .failed(errorCode: ELOOP), "a link is never followed")
		XCTAssertFalse(lock.isHeld)
	}

	func testARefusedAttemptLeavesNoDescriptorOpen() {
		let owner = LauncherInstanceLock(path: path)
		XCTAssertEqual(owner.acquire(), .acquired)
		let next = Darwin.open("/dev/null", O_RDONLY)
		Darwin.close(next)
		XCTAssertEqual(LauncherInstanceLock(path: path).acquire(), .heldByAnotherLauncher)
		XCTAssertFalse(isOpen(next), "the refused attempt closed the number it was given")
	}

	/// The driver's own launcher name with the clone's word in place of its last one.
	func testACloneIsNamedBesideTheLauncher() {
		let root = Identifiers.BundleIds.launcher.components(separatedBy: ".").dropLast()
		XCTAssertGreaterThan(root.count, 1)
		XCTAssertEqual(kAppCloneBundlePrefix, (root + ["clone", ""]).joined(separator: "."))
	}

	func testTheFirstProcessOfAScanCanBeStale() {
		let running = [RunningRuntimeCandidate(processIdentifier: 1, bundleIdentifier: kEmbeddedHammerspoonBundleId)]
		XCTAssertEqual(staleEmbeddedRuntimes(running, trackedChild: nil), [1])
	}

	/// The second launcher must outwait the first one's own exit, then the five
	/// seconds an update relaunch takes.
	func testATakeoverOutwaitsTheRunningLaunchersControlledExit() {
		let retry = LauncherTimings.instanceLockRetry.seconds
		XCTAssertEqual(Double(kLauncherLockRetryAttempts) * retry, 5, accuracy: retry / 2)
		let exit = LauncherTimings.userQuitDeadline.seconds + LauncherTimings.quitHandshakeMargin.seconds
		XCTAssertEqual(Double(kLauncherTakeoverRetryAttempts) * retry, 5 + exit, accuracy: retry)
	}
}
