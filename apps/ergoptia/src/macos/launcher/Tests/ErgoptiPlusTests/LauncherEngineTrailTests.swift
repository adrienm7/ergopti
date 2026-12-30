// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherEngineTrailTests.swift

// ==============================================================================
// MODULE: Launcher Engine Trail Tests
// DESCRIPTION:
// The engine's starts and ends at their edges, and the trail each leaves in the
// launcher's log, which is what a user sends when the application does not
// start: an old refusal or an old watch never speaks for a new engine.
// ==============================================================================

import AppKit
import Foundation
import XCTest
@testable import ErgoptiPlus

private final class TrailLogger: LoggerDatagramServing {
	let endpoint = LoggerDatagramEndpoint(port: 31_337, token: "a-token")
	var stops = 0, ready: (() -> Void)?, refusal: ((LogDirectoryFailure) -> Void)?
	func setBootstrapReadyHandler(_ handler: @escaping () -> Void) { ready = handler }
	func setConfigureRefusalHandler(_ handler: @escaping (LogDirectoryFailure) -> Void) { refusal = handler }
	func stop() { stops += 1 }
}
private final class TrailMonitor: EmbeddedProcessExitMonitoring {
	func cancel() {}
}
private final class TrailEngine: NSRunningApplication, @unchecked Sendable {
	private let identifier: pid_t
	/// Looks left before it has ended, once asked.
	var left = 0, asked = 0
	init(_ identifier: pid_t) { self.identifier = identifier; super.init() }
	override var processIdentifier: pid_t { identifier }
	override var bundleIdentifier: String? { kEmbeddedHammerspoonBundleId }
	override var isTerminated: Bool {
		guard asked > 0 else { return false }
		if left > 0 { left -= 1; return false }
		return true
	}
	override func terminate() -> Bool { asked += 1; return true }
}

final class LauncherEngineTrailTests: XCTestCase {
	private let binary = "/tmp/Engine.app/Contents/MacOS/Engine"
	private var folder: URL!
	private var logger = TrailLogger(), loggers = 0
	private var fatal: [String] = [], quits = 0, replies: [Bool] = [], starts: [[String: String]] = []
	private var completion: ((NSRunningApplication?, Error?) -> Void)?
	private var exits: [(EmbeddedProcessExit) -> Void] = []
	private var running: [NSRunningApplication] = []
	private var geometryFails = false
	private var kept: [AppDelegate] = []
	private var mark: UInt64 = 0

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("trail " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		LauncherLog.write("test: launcher engine trail")
		mark = logSize()
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func logSize() -> UInt64 {
		((try? FileManager.default.attributesOfItem(atPath: LauncherLog.filePath))?[.size] as? NSNumber)?.uint64Value ?? 0
	}
	/// What the launcher wrote in its log since this test began, a rotation aside.
	private func trail() -> String {
		guard let file = FileHandle(forReadingAtPath: LauncherLog.filePath) else { return "" }
		defer { file.closeFile() }
		file.seek(toFileOffset: logSize() >= mark ? mark : 0)
		return String(decoding: file.readDataToEndOfFile(), as: UTF8.self)
	}
	private func assertTrail(_ words: String..., line: UInt = #line) {
		let written = trail()
		for word in words { XCTAssertTrue(written.contains(word), "\(word)\n\(written)", line: line) }
	}

	private func launcher() -> AppDelegate {
		let launcher = AppDelegate(
			launcherIdentityReader: { $0 == nil ? nil : (device: "11", inode: "22") },
			applicationLauncher: { _, configuration, done in
				self.starts.append(configuration.environment)
				self.completion = done
			},
			fatalReporter: { self.fatal.append($0) },
			applicationTerminator: { _ in self.quits += 1 },
			loggerWorkerFactory: { self.loggers += 1; return self.logger },
			processExitMonitorFactory: { _, exited in self.exits.append(exited); return TrailMonitor() },
			fatalReportStore: EmbeddedFatalReportStore(path: folder.appendingPathComponent("fatal.txt").path),
			childActivity: EmbeddedChildActivity(begin: { NSObject() }, end: { _ in }),
			instanceLock: LauncherInstanceLock(path: folder.appendingPathComponent("lock").path),
			runningApplicationsReader: { _ in self.running },
			hammerspoonConfigSeeder: { _ in },
			quitRequestPoster: { _ in },
			terminationReplier: { self.replies.append($0) },
			launcherQuitRequester: { 0 },
			environment: [:],
			keyboardGeometryReader: {
				if self.geometryFails { throw KeyboardGeometryError.invalidPartition }
				return try KeyboardGeometryMap(ranges: [KeyboardGeometryRange(first: 0, last: KeyboardGeometryMap.maximum, form: .iso)])
			},
			endingBounds: (leftover: 5, quit: 0.3))
		kept.append(launcher)
		return launcher
	}
	private func pause(_ seconds: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
	private func until(_ name: String, line: UInt = #line, _ reached: () -> Bool) {
		let deadline = Date(timeIntervalSinceNow: 10)
		while !reached() && Date() < deadline { pause(0.01) }
		XCTAssertTrue(reached(), name, line: line)
	}
	private var refusal: LogDirectoryFailure { LogDirectoryFailure(path: "/nowhere", refusal: .invalidPath) }

	func testAStartIsWrittenDownFromTheLoggerToTheWatch() {
		let launcher = launcher()
		pause(0.06)
		launcher.startManagedHammerspoon(at: binary)
		completion?(TrailEngine(42), nil)
		logger.ready?()
		assertTrail("native logger worker bound on loopback port 31337", "launch requested for /tmp/Engine.app",
			"child environment exports ERGOPTI_", "embedded Hammerspoon launched at /tmp/Engine.app (pid 42",
			"exit monitoring attached to pid 42", "bootstrap logger configured (+", "left to the driver's Karabiner switch")
		XCTAssertFalse(trail().contains("leftover embedded Hammerspoon"), "there was none")
		let since = trail().components(separatedBy: "bootstrap logger configured (+").last ?? ""
		let milliseconds = Int(since.prefix { $0.isNumber }) ?? -1
		XCTAssertGreaterThanOrEqual(milliseconds, 50, "since the launcher began")
		XCTAssertLessThan(milliseconds, 5_000)
		exits.last?(.exited(code: 0))
		until("ended") { self.quits == 1 }
		assertTrail("embedded Hammerspoon terminated with exit code 0 (bootstrap logger configured: true")
	}

	func testALeftoverEngineIsNamedAndWaitedForAtAPace() {
		let leftover = TrailEngine(7)
		leftover.left = 4
		running = [leftover]
		let began = Date()
		launcher().startManagedHammerspoon(at: binary)
		until("started") { self.starts.count == 1 }
		XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(began), 3 * kStaleRuntimePoll.seconds)
		assertTrail("replacing a leftover embedded Hammerspoon (pid 7)", "leftover embedded Hammerspoon ended")
	}

	func testALeftoverEngineAlreadyGoneHoldsNothingUp() {
		running = [TrailEngine(7)]
		launcher().startManagedHammerspoon(at: binary)
		XCTAssertEqual(starts.count, 1)
	}

	func testAQuitFromOutsideIsWrittenDownAndAnsweredOnce() {
		let launcher = launcher(), engine = TrailEngine(42)
		launcher.launchHammerspoon(at: binary)
		completion?(engine, nil)
		logger.ready?()
		XCTAssertEqual(launcher.applicationShouldTerminate(NSApplication.shared), .terminateLater)
		engine.asked = 1
		XCTAssertEqual(launcher.applicationShouldTerminate(NSApplication.shared), .terminateLater, "the answer is still owed")
		exits.last?(.exited(code: 0))
		until("answered") { self.replies == [true] }
		pause(0.5)
		assertTrail("asking embedded Hammerspoon pid 42", "finished its controlled exit; quitting")
		XCTAssertFalse(trail().contains("did not finish its controlled exit"))
	}

	func testTheLastStepOfAQuitTakesNoLaterExitForAFailure() {
		let launcher = launcher()
		launcher.launchHammerspoon(at: binary)
		launcher.applicationWillTerminate(Notification(name: Notification.Name("test")))
		assertTrail("applicationWillTerminate; stopping embedded Hammerspoon")
		launcher.handleEmbeddedHammerspoonExit(.signaled(signal: 9), guardianStatus: .ready)
		XCTAssertEqual(fatal, [])
		XCTAssertEqual(quits, 1)
	}

	func testAWatchThatWasReplacedSaysNothing() {
		let launcher = launcher()
		XCTAssertTrue(launcher.beginEmbeddedHammerspoonExitMonitoring(processIdentifier: 42, guardianStatus: .ready))
		XCTAssertTrue(launcher.beginEmbeddedHammerspoonExitMonitoring(processIdentifier: 43, guardianStatus: .ready))
		exits.first?(.signaled(signal: 9))
		pause(0.05)
		XCTAssertEqual(fatal, [])
		exits.last?(.signaled(signal: 9))
		until("the watched one speaks") { self.fatal.count == 1 }
	}

	func testARefusedLogFolderStopsTheStartAndIsNamed() {
		let launcher = launcher()
		launcher.launchHammerspoon(at: binary)
		DispatchQueue.global().async { self.logger.refusal?(self.refusal) }
		until("told from another thread") { self.trail().contains("embedded Hammerspoon log folder refused: ") }
		launcher.handleEmbeddedHammerspoonExit(.exited(code: 0), guardianStatus: .ready)
		XCTAssertEqual(fatal, ["Log folder refused: \(refusal.diagnostic)."])
	}

	func testAFolderRefusedToAnEarlierEngineIsForgotten() {
		let launcher = launcher()
		launcher.launchHammerspoon(at: binary)
		logger.refusal?(refusal)
		launcher.launchHammerspoon(at: binary)
		launcher.handleEmbeddedHammerspoonExit(.exited(code: 0), guardianStatus: .ready)
		XCTAssertEqual(fatal, [])
		XCTAssertEqual(starts.count, 3, "the one retry")
	}

	func testARefusalAfterTheEngineStartedDoesNotExplainItsQuit() {
		let launcher = launcher()
		launcher.launchHammerspoon(at: binary)
		logger.ready?()
		logger.refusal?(refusal)
		launcher.handleEmbeddedHammerspoonExit(.exited(code: 0), guardianStatus: .ready)
		XCTAssertEqual(fatal, [])
		XCTAssertEqual(quits, 1)
	}

	func testAStartThatNeverFinishesIsTriedOnceMoreAndNoFurther() {
		let launcher = launcher()
		launcher.launchHammerspoon(at: binary)
		launcher.handleEmbeddedHammerspoonExit(.exited(code: 0), guardianStatus: .ready)
		assertTrail("exited before bootstrap readiness; retrying once")
		launcher.handleEmbeddedHammerspoonExit(.exited(code: 0), guardianStatus: .ready)
		XCTAssertEqual(starts.count, 2)
		XCTAssertEqual(fatal.count, 1)
	}

	func testAStartThatFailedLeavesNoLoggerBehind() {
		let launcher = launcher()
		geometryFails = true
		launcher.launchHammerspoon(at: binary)
		geometryFails = false
		launcher.launchHammerspoon(at: "/tmp/Engine/Contents/MacOS/Engine")
		launcher.launchHammerspoon(at: binary)
		completion?(nil, nil)
		launcher.launchHammerspoon(at: binary)
		XCTAssertEqual(loggers, 4, "each start after a failed one binds its own")
	}

	func testAStartAnsweredFromAnotherThreadIsWatched() {
		launcher().launchHammerspoon(at: binary)
		let answer = completion
		DispatchQueue.global().async { answer?(TrailEngine(42), nil) }
		until("watched") { self.exits.count == 1 }
	}

	/// The names the Lua runtime reads them by.
	func testTheEngineFindsTheReportsAndTheBundleUnderTheNamesItReads() {
		launcher().launchHammerspoon(at: binary)
		let environment = starts.first ?? [:]
		XCTAssertEqual(environment["ERGOPTI_FATAL_REPORT_FILE"], folder.appendingPathComponent("fatal.txt").path)
		XCTAssertEqual(environment["ERGOPTI_LAUNCHER_LOG_FILE"], LauncherLog.filePath)
		XCTAssertNotNil(environment["ERGOPTI_LAUNCHER_BUNDLE_UPDATABLE"])
	}

	func testAnInheritedNoteAboutALeftoverCopyDoesNotReachTheEngine() {
		setenv(kLeftoverCopyEnvironment, "/Applications/Old.app", 1)
		defer { unsetenv(kLeftoverCopyEnvironment) }
		launcher().launchHammerspoon(at: binary)
		XCTAssertNotNil(starts.first)
		XCTAssertNil(starts.first?[kLeftoverCopyEnvironment])
	}
}
