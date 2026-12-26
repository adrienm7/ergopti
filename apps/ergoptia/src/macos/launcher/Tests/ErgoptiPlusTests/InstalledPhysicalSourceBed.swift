// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InstalledPhysicalSourceBed.swift

// ==============================================================================
// MODULE: Installed Physical Source Bed
// DESCRIPTION:
// What the tests of the capture bridge share: an installed runtime on the disk, a
// console that records what it is asked, and a script that plays the program
// that reads the keyboard. The tests of the class are in the files beside this one.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class InstalledPhysicalSourceBoundaryTests: XCTestCase {
	typealias Bridge = InstalledPhysicalSourceBridge
	var fixture: OwnedRuntimeInstalledPeerFixture!
	var system = InstalledPhysicalSourceBridge.System()
	var asked: [String] = [], consoleStarts = true, consoleEnds = true, consoleFailed = false
	/// What happens to the machine when the console is started, then when it is asked to stop.
	var onStart: () -> Void = {}, onStop: () -> Void = {}, onEnded: () -> Bool? = { nil }
	private var files = 0
	let prepared = #"{"version":1,"kind":"prepared","coverage":"pending","incarnation":"one","preparation":"7"}"#
	let retired = #"{"version":1,"kind":"cohort_retired","incarnation":"one","preparation":"7","cohort":"3"}"#
	var folder: URL { fixture.launcher.parent }
	var program: String { OwnedRuntimeInstalledPeerOwner.Image.cli.program(in: fixture.runtime).path }
	var lockFile: String { fixture.locks.path + "/.runtime-service-lifecycle-lock" }

	override func setUpWithError() throws {
		try XCTSkipUnless(getsid(0) == getpid() || setsid() == getpid(), "this process cannot lead a session")
		files = openFileCount()
		try begin()
	}

	override func tearDownWithError() throws {
		system = .init()
		guard fixture != nil else { return }
		try fixture.remove()
		fixture = nil
		XCTAssertEqual(openFileCount(), files, "every file is closed again")
	}

	func begin() throws {
		fixture = try OwnedRuntimeInstalledPeerFixture()
		asked = []
		consoleStarts = true
		consoleEnds = true
		consoleFailed = false
		onStart = {}
		onStop = {}
		onEnded = { nil }
		system = .init()
		system.peer = { [unowned self] in fixture.acquire() }
		system.privateSession = { [unowned self] in asked.append("session"); return 0 }
		system.console = { [unowned self] _ in
			.init(owner: self,
				start: { [unowned self] in asked.append("start"); onStart(); return consoleStarts },
				stop: { [unowned self] in asked.append("stop"); onStop() },
				ended: { [unowned self] in onEnded() ?? consoleEnds },
				failed: { [unowned self] in consoleFailed })
		}
	}

	func renew() throws {
		try fixture.remove()
		try begin()
	}

	func text(_ name: String) -> String? {
		try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
	}

	/// The bridge, with this script as the program that reads the keyboard.
	@discardableResult
	func run(_ script: String, shebang: String = "#!/bin/sh", _ words: String = "",
		react: @escaping (String) -> String? = { _ in nil }) throws -> (said: [String], exit: Int32) {
		try fixture.write(.cli, "\(shebang)\ncd '\(folder.path)'\n" + script + "\n")
		try fixture.recognize(.cli)
		let former = Darwin.signal(SIGPIPE, SIG_IGN)
		defer { _ = Darwin.signal(SIGPIPE, former) }
		let ended = inProcessRole(words, react: react) { Bridge.run(self.system) }
		XCTAssertEqual(waitpid(-1, nil, WNOHANG), -1, "no child is left")
		return ended
	}

	/// The shell words that print these lines.
	func say(_ lines: String...) -> String {
		"printf '%s\\n' " + lines.map { "'\($0)'" }.joined(separator: " ")
	}

	/// Files the bridge kept open for good, which the test alone may then close.
	func closeKept(since before: Set<Int32>) -> Int {
		let kept = openDescriptors().subtracting(before)
		for descriptor in kept { XCTAssertEqual(Darwin.close(descriptor), 0) }
		return kept.count
	}
}
#endif
