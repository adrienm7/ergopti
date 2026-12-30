// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherOwnershipTrailTests.swift

// ==============================================================================
// MODULE: Launcher Ownership Trail Tests
// DESCRIPTION:
// What the launcher writes down when it becomes the only one or gives way, how
// it treats a lock it cannot take, and that its state changes on the main thread
// alone, whichever thread brings the news.
// ==============================================================================

import AppKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

private final class NewsLogger: LoggerDatagramServing {
	let endpoint = LoggerDatagramEndpoint(port: 31_337, token: "a-token")
	var ready: (() -> Void)?, refusal: ((LogDirectoryFailure) -> Void)?
	func setBootstrapReadyHandler(_ handler: @escaping () -> Void) { ready = handler }
	func setConfigureRefusalHandler(_ handler: @escaping (LogDirectoryFailure) -> Void) { refusal = handler }
	func stop() {}
}
private final class CountedMonitor: EmbeddedProcessExitMonitoring {
	var cancels = 0
	func cancel() { cancels += 1 }
}
/// An engine that ends only when it is forced to.
private final class DeafEngine: NSRunningApplication, @unchecked Sendable {
	private let identifier: pid_t
	var forced = false
	init(_ identifier: pid_t) { self.identifier = identifier; super.init() }
	override var processIdentifier: pid_t { identifier }
	override var bundleIdentifier: String? { kEmbeddedHammerspoonBundleId }
	override var isTerminated: Bool { forced }
	override func terminate() -> Bool { true }
	override func forceTerminate() -> Bool { forced = true; return true }
}

final class LauncherOwnershipTrailTests: XCTestCase {
	private let binary = "/tmp/Engine.app/Contents/MacOS/Engine"
	private var folder: URL!
	private var logger = NewsLogger(), monitors: [CountedMonitor] = []
	private var fatal: [String] = [], quits = 0, replies: [Bool] = [], starts = 0, refused: [SecondLaunchRefusal] = []
	private var completion: ((NSRunningApplication?, Error?) -> Void)?
	private var running: [NSRunningApplication] = [], seeded: [String] = []
	private var kept: [AppDelegate] = []
	private var mark: UInt64 = 0

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("ownership " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		LauncherLog.write("test: launcher ownership trail")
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
	private func launcher(lock: String = "lock", asked: Int = 0) -> AppDelegate {
		let launcher = AppDelegate(
			launcherIdentityReader: { _ in (device: "11", inode: "22") },
			applicationLauncher: { _, _, done in self.starts += 1; self.completion = done },
			fatalReporter: { self.fatal.append($0) },
			applicationTerminator: { _ in self.quits += 1 },
			loggerWorkerFactory: { self.logger },
			processExitMonitorFactory: { _, _ in self.monitors.append(CountedMonitor()); return self.monitors.last },
			fatalReportStore: EmbeddedFatalReportStore(path: folder.appendingPathComponent("fatal.txt").path),
			childActivity: EmbeddedChildActivity(begin: { NSObject() }, end: { _ in }),
			instanceLock: LauncherInstanceLock(path: folder.appendingPathComponent(lock).path),
			runningApplicationsReader: { _ in self.running },
			hammerspoonConfigSeeder: { self.seeded.append($0) },
			quitRequestPoster: { _ in },
			terminationReplier: { self.replies.append($0) },
			launcherQuitRequester: { asked },
			secondLaunchReporter: { self.refused.append($0) },
			environment: [:],
			keyboardGeometryReader: {
				try KeyboardGeometryMap(ranges: [KeyboardGeometryRange(first: 0, last: KeyboardGeometryMap.maximum, form: .iso)])
			},
			endingBounds: (leftover: 0.1, quit: 0.1))
		kept.append(launcher)
		return launcher
	}
	private func until(_ name: String, line: UInt = #line, _ reached: () -> Bool) {
		let deadline = Date(timeIntervalSinceNow: 20)
		while !reached() && Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: LauncherTimings.testPoll.seconds)) }
		XCTAssertTrue(reached(), name, line: line)
	}
	/// Tells this from another thread while the main one is held up, and returns once it was told.
	private func fromAnotherThread(_ tell: @escaping () -> Void) {
		let told = DispatchSemaphore(value: 0)
		Thread.detachNewThread { tell(); told.signal() }
		XCTAssertEqual(told.wait(timeout: .now() + 20), .success)
	}
	private var refusal: LogDirectoryFailure { LogDirectoryFailure(path: "/nowhere", refusal: .invalidPath) }

	@MainActor
	func testTheOnlyLauncherAndTheOneThatGivesWayAreWrittenDown() {
		let path = folder.appendingPathComponent("lock").path
		var started = 0
		launcher().acquireSoleLauncherOwnership(attempt: 0) { started += 1 }
		XCTAssertEqual(started, 1)
		assertTrail("sole-launcher lock held at \(path)")
		let second = launcher(asked: 1)
		second.acquireSoleLauncherOwnership(attempt: kLauncherTakeoverRetryAttempts, takingOver: true) { started += 1 }
		XCTAssertEqual(refused, [.stillRunning])
		assertTrail("launcher holds \(path); this launch is refused (\(SecondLaunchRefusal.stillRunning.rawValue))")
		XCTAssertFalse(trail().contains("asked it to quit"))
		second.acquireSoleLauncherOwnership(attempt: 0) { started += 1 }
		assertTrail("launcher runs; asked it to quit so this launch restarts the app")
		XCTAssertEqual(started, 1)
	}

	@MainActor
	func testAStartIsTheFirstLineEvenOfALaunchThatGivesWay() {
		launcher().acquireSoleLauncherOwnership(attempt: 0) {}
		launcher().applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
		assertTrail("launcher startup started — version ")
		until("refused") { self.refused == [.unidentified] }
	}

	@MainActor
	func testALockThatCannotBeTakenStartsNothingAndSaysWhich() throws {
		try Data().write(to: folder.appendingPathComponent("file"))
		launcher(lock: "file/lock").acquireSoleLauncherOwnership(attempt: 0) { XCTFail("it is not the only one") }
		XCTAssertEqual(fatal.count, 1)
		let said = fatal.first ?? ""
		XCTAssertTrue(said.contains(folder.appendingPathComponent("file/lock").path) && said.contains("(errno "), said)
		XCTAssertEqual(quits, 0, "the message comes first")
	}

	func testAnAbsentEngineIsSeededAgainAndADeafOneIsNamed() {
		let launcher = launcher()
		launcher.launchHammerspoon(at: binary)
		launcher.handleEmbeddedHammerspoonExit(.exited(code: 0), guardianStatus: .ready)
		XCTAssertEqual(seeded.count, 1)
		assertTrail("seeded to \(seeded.first ?? "nothing")")
		running = [DeafEngine(77)]
		launcher.startManagedHammerspoon(at: binary)
		until("started") { self.starts == 3 }
		assertTrail("leftover embedded Hammerspoon pid 77 ignored terminate; forcing it")
	}

	func testAQuitThatGoesOnWithoutTheEngineSaysSo() {
		XCTAssertEqual(launcher().beginQuitHandshake(runtimePid: 42), .terminateLater)
		until("answered") { self.replies == [true] }
		assertTrail("did not finish its controlled exit in time; quitting anyway")
	}

	/// The fonts of the menu were never registered here: there is nothing to give back.
	func testAQuitWithoutFontsSaysNothingOfThem() {
		launcher().applicationWillTerminate(Notification(name: Notification.Name("test")))
		XCTAssertFalse(trail().contains("menu reading font"), trail())
	}

	func testEachWatchIsCanceledOnce() {
		let launcher = launcher()
		XCTAssertTrue(launcher.beginEmbeddedHammerspoonExitMonitoring(processIdentifier: 42, guardianStatus: .ready))
		XCTAssertTrue(launcher.beginEmbeddedHammerspoonExitMonitoring(processIdentifier: 43, guardianStatus: .ready))
		XCTAssertEqual(monitors.map(\.cancels), [1, 0])
		for _ in 0..<2 { launcher.applicationWillTerminate(Notification(name: Notification.Name("test"))) }
		XCTAssertEqual(monitors.map(\.cancels), [1, 1])
	}

	func testARefusedFolderToldOnTheMainThreadExplainsTheVeryNextExit() {
		let launcher = launcher()
		launcher.launchHammerspoon(at: binary)
		logger.refusal?(refusal)
		launcher.handleEmbeddedHammerspoonExit(.exited(code: 0), guardianStatus: .ready)
		XCTAssertEqual(fatal, ["Log folder refused: \(refusal.diagnostic)."])
	}

	func testNewsFromAnotherThreadWaitsForTheMainOne() {
		launcher().launchHammerspoon(at: binary)
		fromAnotherThread { self.logger.refusal?(self.refusal) }
		XCTAssertFalse(trail().contains("log folder refused"))
		until("the refusal") { self.trail().contains("log folder refused") }
		fromAnotherThread { self.logger.ready?() }
		XCTAssertFalse(trail().contains("bootstrap logger configured"))
		until("the readiness") { self.trail().contains("bootstrap logger configured") }
		let answer = completion
		fromAnotherThread { answer?(DeafEngine(42), nil) }
		XCTAssertEqual(monitors.count, 0)
		until("the engine") { self.monitors.count == 1 }
	}
}
