// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherRestartEdgeTests.swift

// ==============================================================================
// MODULE: Launcher Restart Edge Tests
// DESCRIPTION:
// A second launch at the limits of its waiting: who is asked to quit, how long
// the lock is waited for, what the refused launch says, and that it then ends
// without treating its own exit as a failure.
// ==============================================================================

import AppKit
import Foundation
import XCTest
@testable import ErgoptiPlus

private final class OtherLauncher: NSRunningApplication, @unchecked Sendable {
	private let identifier: pid_t
	var asked = 0
	init(_ identifier: pid_t) { self.identifier = identifier; super.init() }
	override var processIdentifier: pid_t { identifier }
	override func terminate() -> Bool { asked += 1; return true }
}

final class LauncherRestartEdgeTests: XCTestCase {
	private var folder: URL!
	private var holder: LauncherInstanceLock!
	private var second: LauncherInstanceLock!
	private var refused: [SecondLaunchRefusal] = [], fatal: [String] = [], quits = 0, asked = 0, started = 0
	/// The launcher holds itself weakly while it waits, as AppKit owns it.
	private var kept: [AppDelegate] = []

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("restart " + UUID().uuidString)
		holder = LauncherInstanceLock(path: folder.appendingPathComponent("lock").path)
		second = LauncherInstanceLock(path: folder.appendingPathComponent("lock").path)
		XCTAssertEqual(holder.acquire(), .acquired)
	}
	override func tearDownWithError() throws {
		holder.release()
		second.release()
		try FileManager.default.removeItem(at: folder)
	}

	private func launcher(running: Int = 0, quitRequester: (() -> Int)? = nil, others: [NSRunningApplication] = []) -> AppDelegate {
		let launcher = AppDelegate(
			launcherIdentityReader: { _ in (device: "11", inode: "22") },
			applicationLauncher: { _, _, _ in XCTFail("no engine here") },
			fatalReporter: { self.fatal.append($0) },
			applicationTerminator: { _ in self.quits += 1 },
			loggerWorkerFactory: { nil },
			instanceLock: second,
			runningApplicationsReader: { _ in others },
			hammerspoonConfigSeeder: { _ in },
			launcherQuitRequester: quitRequester ?? (others.isEmpty ? { self.asked += 1; return running } : nil),
			secondLaunchReporter: { self.refused.append($0) },
			environment: [:])
		kept.append(launcher)
		return launcher
	}
	@MainActor
	private func acquire(_ launcher: AppDelegate, _ attempt: Int, takingOver: Bool = false) {
		launcher.acquireSoleLauncherOwnership(attempt: attempt, takingOver: takingOver) { self.started += 1 }
	}
	private func pause(_ seconds: TimeInterval) {
		RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
	}
	private func until(_ name: String, line: UInt = #line, _ reached: () -> Bool) {
		let deadline = Date(timeIntervalSinceNow: 20)
		while !reached() && Date() < deadline { pause(0.02) }
		XCTAssertTrue(reached(), name, line: line)
	}
	/// The time this many waits for the lock take at the least.
	private func waits(_ count: Int) -> TimeInterval { LauncherTimings.instanceLockRetry.seconds * Double(count) }

	@MainActor
	func testTheLastTryIsRefusedAtOnceAndTheLaunchEnds() {
		let launcher = launcher()
		acquire(launcher, kLauncherLockRetryAttempts)
		XCTAssertEqual(refused, [.unidentified])
		XCTAssertEqual(quits, 1)
		XCTAssertEqual(asked, 0, "only a first try asks")
		launcher.handleEmbeddedHammerspoonExit(.signaled(signal: 9), guardianStatus: .ready)
		XCTAssertEqual(fatal, [], "a launch that is ending takes no exit for a failure")
		XCTAssertEqual(quits, 2)
	}

	@MainActor
	func testALaunchTakingOverWaitsLongerAndThenSaysTheOtherStillRuns() {
		let launcher = launcher()
		acquire(launcher, kLauncherLockRetryAttempts, takingOver: true)
		XCTAssertEqual(refused, [], "the launcher asked to quit is still given time")
		holder.release()
		until("started") { self.started == 1 }
		second.release()
		XCTAssertEqual(holder.acquire(), .acquired)
		acquire(launcher, kLauncherTakeoverRetryAttempts, takingOver: true)
		XCTAssertEqual(refused, [.stillRunning])
	}

	@MainActor
	func testALaterTryNeverAsksTheRunningLauncherAgain() {
		let launcher = launcher(running: 1)
		acquire(launcher, 1)
		XCTAssertEqual(asked, 0)
		acquire(launcher, 0, takingOver: true)
		XCTAssertEqual(asked, 0)
		holder.release()
		until("started") { self.started > 0 }
	}

	@MainActor
	func testARunningLauncherThatWasAskedIsWaitedForLonger() {
		acquire(launcher(running: 1), 0)
		XCTAssertEqual(asked, 1)
		pause(waits(kLauncherLockRetryAttempts) + 1)
		XCTAssertEqual(refused, [])
		holder.release()
		until("started") { self.started == 1 }
	}

	@MainActor
	func testEveryTryOfTheWaitIsSpent() {
		acquire(launcher(running: 0), 0)
		pause(waits(kLauncherLockRetryAttempts) * 0.7)
		XCTAssertEqual(refused, [])
		holder.release()
		until("started") { self.started == 1 }
	}

	@MainActor
	func testAStartOfTheApplicationAsksTheRunningLauncher() {
		let launcher = launcher(quitRequester: { self.asked += 1; return 0 })
		launcher.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
		XCTAssertEqual(asked, 1)
		until("refused") { !self.refused.isEmpty }
	}

	@MainActor
	func testTheOtherCopiesAreAskedToQuitAndNeverThisOne() {
		let own = OtherLauncher(ProcessInfo.processInfo.processIdentifier), other = OtherLauncher(ProcessInfo.processInfo.processIdentifier + 1)
		acquire(launcher(others: [own, other]), 0)
		XCTAssertEqual(other.asked, 1)
		XCTAssertEqual(own.asked, 0)
		holder.release()
		until("started") { self.started == 1 }
	}
}
