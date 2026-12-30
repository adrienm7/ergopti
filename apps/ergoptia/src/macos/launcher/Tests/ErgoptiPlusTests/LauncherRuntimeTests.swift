// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherRuntimeTests.swift

// ==============================================================================
// MODULE: Launcher Runtime Tests
// DESCRIPTION:
// The life of the embedded engine as its launcher sees it: what it is told when
// it starts, what is taken back when it cannot, the copies an earlier crash left
// running, and a quit that lets it finish. macOS's running applications are
// played by hand, so an engine can be slow, deaf or already gone.
// ==============================================================================

import AppKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

private final class PlayedLogger: LoggerDatagramServing {
	let endpoint = LoggerDatagramEndpoint(port: 31_337, token: "a-token")
	var stops = 0, ready: (() -> Void)?, refusal: ((LogDirectoryFailure) -> Void)?
	func setBootstrapReadyHandler(_ handler: @escaping () -> Void) { ready = handler }
	func setConfigureRefusalHandler(_ handler: @escaping (LogDirectoryFailure) -> Void) { refusal = handler }
	func stop() { stops += 1 }
}
private final class PlayedMonitor: EmbeddedProcessExitMonitoring {
	var cancels = 0
	func cancel() { cancels += 1 }
}
/// An application that ends when asked, after some time, or never.
private final class PlayedApplication: NSRunningApplication, @unchecked Sendable {
	private let identifier: pid_t, name: String
	/// How many more times it is still seen running once asked to end; nil never ends.
	var delay: Int? = 0
	var ended = false, asked = 0, forced = 0, looks = 0
	/// Ends by itself when looked at for the n-th time.
	var endsAtLook: Int?
	init(_ identifier: pid_t, _ name: String = kEmbeddedHammerspoonBundleId) { self.identifier = identifier; self.name = name; super.init() }
	override var processIdentifier: pid_t { identifier }
	override var bundleIdentifier: String? { name }
	override var isTerminated: Bool {
		looks += 1
		if looks == endsAtLook { ended = true }
		if asked > 0, let left = delay { if left == 0 { ended = true } else { delay = left - 1 } }
		return ended
	}
	override func terminate() -> Bool { asked += 1; return true }
	override func forceTerminate() -> Bool { forced += 1; ended = true; return true }
}

final class LauncherRuntimeTests: XCTestCase {
	private let binary = "/tmp/Engine.app/Contents/MacOS/Engine"
	private var logger = PlayedLogger(), monitor = PlayedMonitor()
	private var fatal: [String] = [], quits = 0, replies: [Bool] = [], requested: [pid_t] = [], seeded: [String] = []
	private var starts: [(url: URL, configuration: NSWorkspace.OpenConfiguration)] = []
	private var completion: ((NSRunningApplication?, Error?) -> Void)?
	private var watched: [pid_t] = [], exited: ((EmbeddedProcessExit) -> Void)?
	private var held = 0, running: [NSRunningApplication] = []
	private var geometry: () throws -> KeyboardGeometryMap = {
		try KeyboardGeometryMap(ranges: [KeyboardGeometryRange(first: 0, last: KeyboardGeometryMap.maximum, form: .iso)])
	}
	private var report: URL!
	/// The launcher holds itself weakly in its callbacks, as AppKit owns it.
	private var kept: [AppDelegate] = []

	override func setUpWithError() throws {
		report = FileManager.default.temporaryDirectory.appendingPathComponent("runtime " + UUID().uuidString)
		try FileManager.default.createDirectory(at: report, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: report) }

	private func launcher() -> AppDelegate {
		let start: (URL, NSWorkspace.OpenConfiguration, @escaping (NSRunningApplication?, Error?) -> Void) -> Void = { url, configuration, done in
			self.starts.append((url: url, configuration: configuration))
			self.completion = done
		}
		let watch: EmbeddedProcessExitMonitorFactory = { process, exited in
			self.watched.append(process)
			self.exited = exited
			return self.monitor
		}
		let activity = EmbeddedChildActivity(begin: { self.held += 1; return NSObject() }, end: { _ in self.held -= 1 })
		let launcher = AppDelegate(
			launcherIdentityReader: { $0 == nil ? nil : (device: "11", inode: "22") },
			applicationLauncher: start,
			fatalReporter: { self.fatal.append($0) },
			applicationTerminator: { _ in self.quits += 1 },
			loggerWorkerFactory: { self.logger },
			processExitMonitorFactory: watch,
			fatalReportStore: EmbeddedFatalReportStore(path: report.appendingPathComponent("fatal.txt").path),
			childActivity: activity,
			instanceLock: LauncherInstanceLock(path: report.appendingPathComponent("lock").path),
			runningApplicationsReader: { _ in self.running },
			hammerspoonConfigSeeder: { self.seeded.append($0) },
			quitRequestPoster: { self.requested.append($0) },
			terminationReplier: { self.replies.append($0) },
			launcherQuitRequester: { 0 },
			environment: [:],
			keyboardGeometryReader: { try self.geometry() },
			endingBounds: (leftover: 0.3, quit: 0.3)
		)
		kept.append(launcher)
		return launcher
	}
	private func until(_ name: String, line: UInt = #line, _ reached: @escaping () -> Bool) {
		let deadline = Date(timeIntervalSinceNow: 10)
		while !reached() && Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005)) }
		XCTAssertTrue(reached(), name, line: line)
	}
	/// Nothing of a start that failed is kept.
	private func assertGivenBack(_ message: String, line: UInt = #line) {
		XCTAssertEqual(fatal, [message], line: line)
		XCTAssertEqual(logger.stops, 1, line: line)
		XCTAssertEqual(held, 0, line: line)
	}

	func testTheEngineIsToldEverythingItNeeds() throws {
		let launcher = launcher()
		launcher.launchHammerspoon(at: binary, remapGuardianStatus: .requiresApproval)
		let start = try XCTUnwrap(starts.first), environment = start.configuration.environment
		XCTAssertEqual(start.url.path, "/tmp/Engine.app")
		XCTAssertFalse(start.configuration.activates)
		XCTAssertFalse(start.configuration.addsToRecentItems)
		XCTAssertTrue(start.configuration.createsNewApplicationInstance)
		let geometry = try geometry().environmentValue
		// The configuration stands in the launcher's own bundle, so its place names that bundle.
		let configuration = try XCTUnwrap(environment["ERGOPTI_CONFIG_DIR"])
		let bundle = try XCTUnwrap(configuration.range(of: "/Contents/Resources").map { String(configuration[..<$0.lowerBound]) })
		let updatable = UserOwnedLocationRelocation.updatableByUser(bundle) ? "1" : "0"
		let expected: [(String, String?)] = [
			("ERGOPTI_LAUNCHER_PID", String(getpid())), ("ERGOPTI_LAUNCHER_DEVICE", "11"), ("ERGOPTI_LAUNCHER_INODE", "22"),
			("ERGOPTI_PATHS_FILE", managedPathsFile()),
			("ERGOPTI_REMAP_GUARDIAN_STATUS", "requires_approval"),
			(kLoggerDatagramPortEnvironment, "31337"), (kLoggerDatagramTokenEnvironment, "a-token"),
			(kFatalReportEnvironment, report.appendingPathComponent("fatal.txt").path), (kLauncherLogEnvironment, LauncherLog.filePath),
			(kKeyboardGeometryEnvironment, geometry), (kBundleUpdatableEnvironment, updatable), (kLeftoverCopyEnvironment, nil),
		]
		for (key, value) in expected { XCTAssertEqual(environment[key], value, key) }
		XCTAssertNotNil(environment["ERGOPTI_LAUNCHER_VERSION"])
		XCTAssertEqual(environment[kUpdateConsentTokenEnvironment]?.isEmpty, false)
		XCTAssertEqual(environment["ERGOPTI_LAUNCHER_EXECUTABLE"]?.hasPrefix("/"), true)
		XCTAssertEqual(held, 1)
		XCTAssertEqual(fatal, [])
	}

	func testAKeyboardThatCannotBeReadStartsNothing() {
		geometry = { throw KeyboardGeometryError.invalidPartition }
		launcher().launchHammerspoon(at: binary)
		XCTAssertEqual(starts.count, 0)
		assertGivenBack("Native keyboard geometry could not be captured.")
	}

	func testAnEngineOutsideAnApplicationIsNotStarted() {
		launcher().launchHammerspoon(at: "/tmp/Engine/Contents/MacOS/Engine")
		XCTAssertEqual(starts.count, 0)
		assertGivenBack("Embedded runtime application bundle path is invalid.")
	}

	func testAnOldReportThatCannotBeRemovedStopsTheStart() throws {
		let path = report.appendingPathComponent("fatal.txt")
		try FileManager.default.createDirectory(at: path.appendingPathComponent("inside"), withIntermediateDirectories: true)
		XCTAssertEqual(chmod(path.path, 0o500), 0)
		launcher().launchHammerspoon(at: binary)
		XCTAssertEqual(chmod(path.path, 0o700), 0)
		// A folder in its place cannot be unlinked as a report is; removing it whole is as good.
		if FileManager.default.fileExists(atPath: path.path) {
			XCTAssertEqual(fatal, ["Stale embedded fatal report \(path.path) could not be removed."])
			XCTAssertEqual(starts.count, 0)
		} else { XCTAssertEqual(starts.count, 1) }
	}

	func testAStartThatMacOSRefusesIsGivenBack() {
		launcher().launchHammerspoon(at: binary)
		completion?(nil, nil)
		assertGivenBack("Failed to launch the embedded runtime: Launch Services returned no application.")
	}

	func testARunningEngineIsWatchedUntilItsExit() {
		let launcher = launcher(), engine = PlayedApplication(42)
		launcher.launchHammerspoon(at: binary)
		completion?(engine, nil)
		XCTAssertEqual(watched, [42])
		XCTAssertEqual(monitor.cancels, 0)
		logger.ready?()
		exited?(.exited(code: 0))
		until("the exit is handled") { self.quits == 1 }
		XCTAssertEqual(monitor.cancels, 1)
		XCTAssertEqual(held, 0)
		XCTAssertEqual(fatal, [])
		exited?(.exited(code: 1))
		RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
		XCTAssertEqual(quits, 1, "one engine ends once")
		XCTAssertEqual(fatal, [])
	}

	func testAnEngineAlreadyGoneIsAFailedStart() {
		let gone = "Embedded runtime stopped unexpectedly with unavailable exit status (errno \(ESRCH)). "
			+ "The independent remap guardian is unavailable; \(Identifiers.App.displayName) rules remain inert."
		let first = launcher(), engine = PlayedApplication(42)
		engine.ended = true
		first.launchHammerspoon(at: binary, remapGuardianStatus: .unavailable)
		completion?(engine, nil)
		XCTAssertEqual(watched, [], "nothing is left to watch")
		XCTAssertEqual(fatal, [gone])

		fatal = []
		let second = launcher(), late = PlayedApplication(43)
		late.endsAtLook = 2
		second.launchHammerspoon(at: binary, remapGuardianStatus: .unavailable)
		completion?(late, nil)
		XCTAssertEqual(watched, [43], "it ended while the watch was set up")
		XCTAssertEqual(monitor.cancels, 1)
		XCTAssertEqual(fatal, [gone])
	}

	func testAQuitWaitsOnlyForAnEngineThatFinishedStarting() {
		let launcher = launcher(), engine = PlayedApplication(42)
		launcher.launchHammerspoon(at: binary)
		completion?(engine, nil)
		XCTAssertEqual(launcher.applicationShouldTerminate(NSApplication.shared), .terminateNow)
		XCTAssertEqual(requested, [])
		DispatchQueue.global().async { self.logger.ready?() }
		until("ready, told from another thread") { launcher.applicationShouldTerminate(NSApplication.shared) == .terminateLater }
		XCTAssertEqual(launcher.applicationShouldTerminate(NSApplication.shared), .terminateLater)
		XCTAssertEqual(requested, [42], "asked once")
		XCTAssertEqual(engine.asked, 0, "it ends by itself")
		exited?(.exited(code: 0))
		until("answered") { self.replies == [true] }
		XCTAssertEqual(quits, 0)
		XCTAssertEqual(launcher.applicationShouldTerminate(NSApplication.shared), .terminateNow)
	}

	func testAQuitThatIsNeverAnsweredGoesOnAnyway() {
		let launcher = launcher()
		launcher.launchHammerspoon(at: binary)
		completion?(PlayedApplication(42), nil)
		logger.ready?()
		XCTAssertEqual(launcher.applicationShouldTerminate(NSApplication.shared), .terminateLater)
		XCTAssertEqual(replies, [])
		until("gone on") { self.replies == [true] }
		exited?(.exited(code: 0))
		until("the late exit") { self.quits == 1 }
		XCTAssertEqual(replies, [true], "answered once")
	}

	func testAQuitDoesNotWaitForAnEngineThatHasEnded() {
		let launcher = launcher(), engine = PlayedApplication(42)
		launcher.launchHammerspoon(at: binary)
		completion?(engine, nil)
		logger.ready?()
		engine.ended = true
		XCTAssertEqual(launcher.applicationShouldTerminate(NSApplication.shared), .terminateNow)
		XCTAssertEqual(requested, [])
	}

	func testTheLastStepOfAQuitEndsTheEngineAndTheLogger() {
		let launcher = launcher(), engine = PlayedApplication(42)
		launcher.launchHammerspoon(at: binary)
		completion?(engine, nil)
		launcher.applicationWillTerminate(Notification(name: Notification.Name("test")))
		XCTAssertEqual(engine.asked, 1)
		XCTAssertEqual(monitor.cancels, 1)
		XCTAssertEqual(logger.stops, 1)
		XCTAssertEqual(held, 0)
		launcher.applicationWillTerminate(Notification(name: Notification.Name("test")))
		XCTAssertEqual(engine.asked, 1, "an engine that has ended is not asked again")
		XCTAssertEqual(logger.stops, 1)
	}

	func testALeftoverEngineEndsBeforeTheNewOneStarts() {
		let leftover = PlayedApplication(7), user = PlayedApplication(8, "org.hammerspoon.Hammerspoon")
		leftover.delay = 3
		running = [leftover, user]
		launcher().startManagedHammerspoon(at: binary)
		XCTAssertEqual(leftover.asked, 1)
		XCTAssertEqual(starts.count, 0, "both must never run together")
		until("started") { self.starts.count == 1 }
		XCTAssertEqual(leftover.forced, 0)
		XCTAssertEqual(user.asked + user.forced, 0, "the user's own application is not touched")
		XCTAssertEqual(starts.first?.configuration.environment["ERGOPTI_REMAP_GUARDIAN_STATUS"], "not_requested")
	}

	func testALeftoverEngineThatIgnoresTheRequestIsForced() {
		let deaf = PlayedApplication(7), polite = PlayedApplication(9)
		deaf.delay = nil
		running = [deaf, polite]
		launcher().startManagedHammerspoon(at: binary)
		until("started") { self.starts.count == 1 }
		XCTAssertEqual(deaf.forced, 1)
		XCTAssertEqual(polite.forced, 0)
	}

	func testTheEngineLeavesOneRetryForAStartItNeverFinished() {
		let launcher = launcher()
		launcher.launchHammerspoon(at: binary, remapGuardianStatus: .ready)
		completion?(PlayedApplication(42), nil)
		exited?(.exited(code: 0))
		until("tried again") { self.starts.count == 2 }
		XCTAssertEqual(seeded.count, 1)
		XCTAssertEqual(seeded.first?.hasSuffix("/init.lua"), true)
		XCTAssertEqual(starts[1].url, starts[0].url)
		XCTAssertEqual(starts[1].configuration.environment["ERGOPTI_REMAP_GUARDIAN_STATUS"], "ready")
		XCTAssertEqual(held, 1)
		completion?(PlayedApplication(43), nil)
		XCTAssertEqual(watched, [42, 43])
		exited?(.signaled(signal: SIGKILL))
		until("given up") { !self.fatal.isEmpty }
		XCTAssertEqual(starts.count, 2)
	}
}
