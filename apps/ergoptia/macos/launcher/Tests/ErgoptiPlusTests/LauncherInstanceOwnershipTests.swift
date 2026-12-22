// Tests/ErgoptiPlusTests/LauncherInstanceOwnershipTests.swift

// ==============================================================================
// MODULE: Launcher Instance Ownership Tests
// DESCRIPTION:
// On 2026-10-21 and 2026-10-22 a second embedded runtime ran beside the
// launcher's own (hs-second-instance-2026-10-22). These tests pin the two
// launcher-side halves of the fix: one launcher per user, and a replacement
// scan that can select only the embedded runtime's own bundle identity, so a
// Hammerspoon the user installed is never terminated.
//
// NOTE: This target requires the macOS Swift toolchain; it runs on macOS CI.
// ==============================================================================

import AppKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LauncherInstanceOwnershipTests: XCTestCase {
	private var directory: URL!

	override func setUpWithError() throws {
		directory = FileManager.default.temporaryDirectory
			.appendingPathComponent("ergopti-instance-lock-\(UUID().uuidString)", isDirectory: true)
	}

	override func tearDownWithError() throws {
		try? FileManager.default.removeItem(at: directory)
	}

	private var lockPath: String {
		directory.appendingPathComponent("launcher.lock").path
	}

	func testTheLockLivesBesideTheLauncherPathsFile() {
		XCTAssertEqual(
			launcherInstanceLockPath(homeDirectory: "/Users/u"),
			"/Users/u/" + kMacOSSupportHomeRelativePath + "/launcher.lock"
		)
		XCTAssertEqual(
			(launcherInstanceLockPath(homeDirectory: "/Users/u") as NSString).deletingLastPathComponent,
			(managedPathsFile(homeDirectory: "/Users/u") as NSString).deletingLastPathComponent
		)
	}

	func testASecondLauncherIsRefusedWhileTheFirstHoldsTheLock() {
		let first = LauncherInstanceLock(path: lockPath)
		let second = LauncherInstanceLock(path: lockPath)
		XCTAssertEqual(first.acquire(), .acquired, "the lock folder is created when absent")
		XCTAssertEqual(second.acquire(), .heldByAnotherLauncher)
		XCTAssertFalse(second.isHeld)
		first.release()
		XCTAssertEqual(second.acquire(), .acquired, "a released lock is free for the next launcher")
		second.release()
	}

	/// A second launcher hands over without touching MJConfigFile: an early write
	/// before the lock repointed the running copy's runtime at the second
	/// launcher's bundle (MLC-001).
	@MainActor
	func testASecondLauncherSeedsNothingWhileTheFirstHoldsTheLock() {
		let first = LauncherInstanceLock(path: lockPath)
		XCTAssertEqual(first.acquire(), .acquired)
		var seeded: [String] = []
		var refused: [SecondLaunchRefusal] = []
		let handedOver = expectation(description: "the second launcher exits")
		let delegate = AppDelegate(
			launcherIdentityReader: { _ in (device: "11", inode: "22") },
			applicationLauncher: { _, _, _ in XCTFail("a second launcher starts no runtime") },
			fatalReporter: { XCTFail("unexpected fatal: \($0)") },
			applicationTerminator: { _ in handedOver.fulfill() },
			loggerWorkerFactory: { nil },
			instanceLock: LauncherInstanceLock(path: lockPath),
			runningApplicationsReader: { _ in [] },
			hammerspoonConfigSeeder: { seeded.append($0) },
			secondLaunchReporter: { refused.append($0) },
			environment: [:]
		)
		delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
		wait(for: [handedOver], timeout: 20)
		XCTAssertEqual(seeded, [], "only the lock holder writes MJConfigFile")
		XCTAssertEqual(refused, [.unidentified], "a launch that does not start says why (second-launch-visible)")
		first.release()
	}

	/// A second launch restarts the running app, as Windows' #SingleInstance Force
	/// does: it asks the running launcher to quit once and takes the lock that
	/// launcher releases (MLC-003, decided by the maintainer on 2026-11-11).
	@MainActor
	func testASecondLauncherAsksTheRunningOneToQuitAndTakesOver() {
		let first = LauncherInstanceLock(path: lockPath)
		XCTAssertEqual(first.acquire(), .acquired)
		var asked = 0
		let tookOver = expectation(description: "the second launcher holds the lock")
		let second = LauncherInstanceLock(path: lockPath)
		let delegate = AppDelegate(
			launcherIdentityReader: { _ in (device: "11", inode: "22") },
			applicationLauncher: { _, _, _ in },
			fatalReporter: { XCTFail("unexpected fatal: \($0)") },
			applicationTerminator: { _ in XCTFail("a restart does not hand over to the old launcher") },
			loggerWorkerFactory: { nil },
			instanceLock: second,
			runningApplicationsReader: { _ in [] },
			hammerspoonConfigSeeder: { _ in },
			launcherQuitRequester: {
				asked += 1
				// The running launcher's controlled exit ends with its lock released.
				DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { first.release() }
				return 1
			},
			secondLaunchReporter: { XCTFail("unexpected refusal: \($0)") },
			environment: ["__CFBundleIdentifier": kErgoptiBundleId]
		)
		delegate.acquireSoleLauncherOwnership(attempt: 0) { tookOver.fulfill() }
		wait(for: [tookOver], timeout: 10)
		XCTAssertEqual(asked, 1, "the running launcher is asked to quit once")
		XCTAssertTrue(second.isHeld)
		second.release()
	}

	/// An App Cloner clone of the application is another application: it must not
	/// close the original, and says why it cannot run beside it (second-launch-clone).
	@MainActor
	func testAnAppClonerCloneNeverAsksTheOriginalToQuit() {
		let first = LauncherInstanceLock(path: lockPath)
		XCTAssertEqual(first.acquire(), .acquired)
		var refused: [SecondLaunchRefusal] = []
		let ended = expectation(description: "the clone exits")
		let delegate = AppDelegate(
			launcherIdentityReader: { _ in (device: "11", inode: "22") },
			applicationLauncher: { _, _, _ in XCTFail("a refused clone starts no runtime") },
			fatalReporter: { XCTFail("unexpected fatal: \($0)") },
			applicationTerminator: { _ in ended.fulfill() },
			loggerWorkerFactory: { nil },
			instanceLock: LauncherInstanceLock(path: lockPath),
			runningApplicationsReader: { _ in [] },
			hammerspoonConfigSeeder: { _ in },
			launcherQuitRequester: {
				XCTFail("a clone asked the original to quit")
				return 1
			},
			secondLaunchReporter: { refused.append($0) },
			environment: ["__CFBundleIdentifier": "\(kAppCloneBundlePrefix)0A1B2C3D-0000-4000-8000-000000000000"]
		)
		// The last retry: the wait before it is the update-relaunch window.
		delegate.acquireSoleLauncherOwnership(attempt: kLauncherLockRetryAttempts - 1) {
			XCTFail("the original still owns the keyboard")
		}
		wait(for: [ended], timeout: 10)
		XCTAssertEqual(refused, [.clone])
		XCTAssertTrue(first.isHeld)
		first.release()
	}

	func testOnlyAppClonersIdentifierMarksAClone() {
		XCTAssertTrue(launchedByAppCloner(environment: ["__CFBundleIdentifier": kAppCloneBundlePrefix + "X"]))
		for other in [[:], ["__CFBundleIdentifier": kErgoptiBundleId], ["__CFBundleIdentifier": "com.apple.Terminal"]] {
			XCTAssertFalse(launchedByAppCloner(environment: other))
		}
	}

	func testADuplicateAcquireOnTheSameOwnerIsRefused() {
		let lock = LauncherInstanceLock(path: lockPath)
		XCTAssertEqual(lock.acquire(), .acquired)
		XCTAssertEqual(lock.acquire(), .failed(errorCode: EALREADY))
		lock.release()
	}

	func testTheLockDescriptorIsNotInheritedByHelpers() throws {
		let lock = LauncherInstanceLock(path: lockPath)
		XCTAssertEqual(lock.acquire(), .acquired)
		let descriptor = try XCTUnwrap(lock.heldDescriptor)
		XCTAssertNotEqual(fcntl(descriptor, F_GETFD) & FD_CLOEXEC, 0,
			"a helper that inherited the lock would keep it after the launcher exits")
		lock.release()
	}

	func testOnlyTheEmbeddedRuntimeIdentityIsEverReplaced() {
		let running = [
			RunningRuntimeCandidate(processIdentifier: 10, bundleIdentifier: kEmbeddedHammerspoonBundleId),
			RunningRuntimeCandidate(processIdentifier: 11, bundleIdentifier: "org.hammerspoon.Hammerspoon"),
			RunningRuntimeCandidate(processIdentifier: 12, bundleIdentifier: nil),
			RunningRuntimeCandidate(processIdentifier: 13, bundleIdentifier: kEmbeddedHammerspoonBundleId),
			RunningRuntimeCandidate(processIdentifier: 0, bundleIdentifier: kEmbeddedHammerspoonBundleId),
		]
		XCTAssertEqual(staleEmbeddedRuntimes(running, trackedChild: 13), [10],
			"the user's Hammerspoon, an unknown identity and this launcher's own child stay untouched")
		XCTAssertEqual(staleEmbeddedRuntimes(running, trackedChild: nil), [10, 13])
	}

	func testStartupProceedsAtOnceWhenNoLeftoverRuntimeRuns() {
		var childStartCount = 0
		var fatalMessages: [String] = []
		var scannedBundles: [String] = []
		let delegate = AppDelegate(
			launcherIdentityReader: { _ in (device: "11", inode: "22") },
			applicationLauncher: { _, _, _ in childStartCount += 1 },
			fatalReporter: { fatalMessages.append($0) },
			loggerWorkerFactory: { nil },
			instanceLock: LauncherInstanceLock(path: lockPath),
			runningApplicationsReader: { bundle in
				scannedBundles.append(bundle)
				return []
			}
		)
		delegate.startManagedHammerspoon(at: "/nonexistent/Hammerspoon.app/Contents/MacOS/Hammerspoon")
		XCTAssertEqual(scannedBundles, [kEmbeddedHammerspoonBundleId],
			"the replacement scan asks for the embedded identity only")
		XCTAssertEqual(childStartCount, 0, "a missing logger worker still fails before any child start")
		XCTAssertEqual(fatalMessages.count, 1, "the launch itself was attempted right after the scan")
	}
}
