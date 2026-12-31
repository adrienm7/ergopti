// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InstalledPhysicalSourceTests.swift

// ==============================================================================
// MODULE: Installed Physical Source Tests
// DESCRIPTION:
// The bridge between the interface and the installed program that reads the
// keyboard. A script plays that program: its words go through, it is asked to
// stop before it is made to, and success needs its own word that all is over.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class InstalledPhysicalSourceTests: XCTestCase {
	private typealias Bridge = InstalledPhysicalSourceBridge
	private var fixture: OwnedRuntimeInstalledPeerFixture!
	private var system = InstalledPhysicalSourceBridge.System()
	private var asked: [String] = [], consoleStarts = true, consoleEnds = true, consoleFailed = false, files = 0
	private let prepared = #"{"version":1,"kind":"prepared","coverage":"pending","incarnation":"one","preparation":"7"}"#
	private let retired = #"{"version":1,"kind":"cohort_retired","incarnation":"one","preparation":"7","cohort":"3"}"#
	private var folder: URL { fixture.launcher.parent }

	override func setUpWithError() throws {
		// The program is held by the leader of a session, which the role makes itself: here it is the test's process.
		try XCTSkipUnless(getsid(0) == getpid() || setsid() == getpid(), "this process cannot lead a session")
		files = openFileCount(); try begin()
	}
	override func tearDownWithError() throws {
		system = .init()
		guard fixture != nil else { return }
		try fixture.remove(); fixture = nil
		XCTAssertEqual(openFileCount(), files, "every file is closed again")
	}
	private func begin() throws {
		fixture = try OwnedRuntimeInstalledPeerFixture()
		asked = []; consoleStarts = true; consoleEnds = true; consoleFailed = false
		system = .init()
		system.peer = { [unowned self] in fixture.acquire() }
		system.privateSession = { [unowned self] in asked.append("session"); return 0 }
		system.console = { [unowned self] _ in
			.init(owner: self, start: { [unowned self] in asked.append("start"); return consoleStarts }, stop: { [unowned self] in asked.append("stop") },
				  ended: { [unowned self] in consoleEnds }, failed: { [unowned self] in consoleFailed })
		}
	}
	private func renew() throws { try fixture.remove(); try begin() }
	private var program: String { OwnedRuntimeInstalledPeerOwner.Image.cli.program(in: fixture.runtime).path }
	private func text(_ name: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }

	/// The bridge, with this script as the program that reads the keyboard.
	private func run(_ script: String, _ words: String = "", hangsUp: Bool = false, react: @escaping (String) -> String? = { _ in nil }) throws -> (said: [String], exit: Int32) {
		try fixture.write(.cli, "#!/bin/sh\ncd '\(folder.path)'\necho \"$@\" > arguments\n" + script + "\n")
		try fixture.recognize(.cli)
		_ = Darwin.signal(SIGPIPE, SIG_IGN)
		let ended = inProcessRole(words, hangsUp: hangsUp, react: react) { Bridge.run(self.system) }
		XCTAssertEqual(waitpid(-1, nil, WNOHANG), -1, "no child is left")
		return ended
	}
	/// A program that says it is ready, then waits to be asked to stop.
	private func reader(_ last: String? = nil, exit: Int32 = 0) -> String {
		"trap 'echo '\"'\"'\(last ?? retired)'\"'\"'; exit \(exit)' TERM\necho '\(prepared)'\n(cat <&3 > heard) 3<&0 &\nwhile :; do sleep 0.02; done"
	}
	/// Leaves once it has read the first line.
	private let leaving: (String) -> String? = { $0.contains("\n") ? "" : nil }

	func testTheProgramRunsUntilTheInterfaceLeaves() throws {
		let (said, exit) = try run(reader(), react: leaving)
		XCTAssertEqual(said, [prepared, retired])
		XCTAssertEqual(exit, 0)
		XCTAssertEqual(text("arguments"), "--installed-physical-capture 25\n")
		XCTAssertEqual(asked, ["session", "start", "stop"])
	}

	func testTheInterfacesWordsReachTheProgram() throws {
		var sent = false
		let (said, exit) = try run("echo '\(prepared)'; read -r word; echo \"{\\\"kind\\\":\\\"$word\\\"}\"\ntrap 'echo '\"'\"'\(retired)'\"'\"'; exit 0' TERM\nwhile :; do sleep 0.02; done",
			react: { said in
				if !sent { sent = true; return "hello\n" }
				return said.contains("hello") ? "" : nil
			})
		XCTAssertEqual(said, [prepared, #"{"kind":"hello"}"#, retired])
		XCTAssertEqual(exit, 0)
	}

	func testAnEndWithoutItsOwnWordIsNotASuccess() throws {
		let other = retired.replacingOccurrences(of: "\"3\"", with: "\"4\"")
		let ends: [(String, String)] = [
			("no word", "echo '\(prepared)'"), ("a word cut short", "echo '\(prepared)'; printf '%s' '\(retired)'"), ("not prepared", "echo '\(retired)'"),
			("another status", "printf '%s\\n' '\(prepared)' '\(retired)'; exit 3"), ("killed", "printf '%s\\n' '\(prepared)' '\(retired)'; kill -9 $$"),
			("a word after the end", "printf '%s\\n' '\(prepared)' '\(retired)' '{\"kind\":\"more\"}'"), ("two ends", "printf '%s\\n' '\(prepared)' '\(retired)' '\(other)'"),
			("prepared twice", "printf '%s\\n' '\(prepared)' '\(prepared)' '\(retired)'"), ("a word on its errors", "printf '%s\\n' '\(prepared)' '\(retired)'; echo x >&2"),
			("not a word", "printf '%s\\n' '\(prepared)' 'x' '\(retired)'"), ("an empty line", "printf '%s\\n' '\(prepared)' '' '\(retired)'"),
			("no kind", "printf '%s\\n' '\(prepared)' '{\"a\":1}' '\(retired)'"), ("too much at once", "echo '\(prepared)'; head -c 70000 /dev/zero"),
		]
		for (name, script) in ends {
			let (_, exit) = try run(script)
			// Without « start » the runtime was no longer its own before the program; with it, the program was not made.
			XCTAssertEqual(exit, 70, "\(name): \(asked)")
			XCTAssertEqual(asked.last, "stop", name)
			try renew()
		}
		XCTAssertEqual(try run("printf '%s\\n' '\(prepared)' '{\"kind\":\"key\",\"code\":4}' '\(retired)'").exit, 0, "it ended by itself, and said so")
	}

	func testEachFieldOfTheTwoWordsIsExact() throws {
		let changes: [(Bool, String, String)] = [
			(true, "\"version\":1", "\"version\":2"), (true, "\"version\":1", "\"version\":true"), (true, "\"version\":1", "\"version\":\"1\""), (true, "\"version\":1,", ""),
			(true, "pending", "whole"), (true, "\"coverage\":\"pending\",", ""), (true, "\"one\"", "\"\""), (true, "\"one\"", "1"), (true, "\"7\"", "7"), (true, "\"7\"", "\"07\""),
			(true, "\"7\"", "\"\""), (true, "\"7\"", "\"7x\""), (true, "\"7\"", "\"99999999999999999999\""), (true, "}", ",\"more\":1}"),
			(false, "\"one\"", "\"two\""), (false, "\"7\"", "\"8\""), (false, "\"3\"", "3"), (false, "\"3\"", "\"0\""), (false, "\"3\"", "\"/\""), (false, "\"3\"", "\":\""),
			(false, ",\"cohort\":\"3\"", ""), (false, "}", ",\"more\":1}"), (false, "cohort_retired", "cohort_retirement_refused"), (false, "\"version\":1", "\"version\":1.5"),
		]
		for (first, old, new) in changes {
			let one = first ? prepared.replacingOccurrences(of: old, with: new) : prepared, two = first ? retired : retired.replacingOccurrences(of: old, with: new)
			XCTAssertNotEqual(one + two, prepared + retired)
			let (_, exit) = try run("printf '%s\\n' '\(one)' '\(two)'")
			XCTAssertEqual(exit, 70, "\(old) -> \(new)")
			try renew()
		}
	}

	func testAProgramThatDoesNotStopIsMadeTo() throws {
		var left = false
		let bridge = { (said: String) -> String? in
			guard said.contains("\n"), !left else { return nil }
			left = true
			return ""
		}
		// It answers the request to stop with a word that ends nothing.
		let (_, exit) = try run(reader(#"{"kind":"later"}"#, exit: 0), react: bridge)
		XCTAssertEqual(exit, 70)
	}

	func testWhatIsHeldIsCheckedWhileTheProgramRuns() throws {
		let losses: [(String, () -> Void)] = [
			("the console", { self.consoleFailed = true }), ("the signature of the launcher", { self.fixture.launcher.fields = [:] }),
			("the lock", { unlink(self.fixture.locks.path + "/.runtime-service-lifecycle-lock") }),
			("the program", { XCTAssertEqual(chmod(self.program, 0o700), 0) }),
			("the process", { self.fixture.guestLeaf = Data("another".utf8) }),
		]
		for (name, loss) in losses {
			var done = false
			let (said, exit) = try run(reader(), react: { said in
				if said.contains("\n"), !done { done = true; loss() }
				return nil
			})
			XCTAssertEqual(said, [prepared], name)
			XCTAssertEqual(exit, 70, name)
			consoleFailed = false
			try renew()
		}
	}

	func testNothingStartsBeforeEverythingIsHeld() throws {
		let script = "echo '\(prepared)'"
		let refusals: [(String, Int32, [String], () throws -> Void)] = [
			("no runtime", 77, [], { self.system.peer = { nil } }), ("no program", 77, [], { XCTAssertEqual(unlink(self.program), 0) }),
			("no session", 77, [], { self.system.privateSession = { 1 } }), ("no console", 77, ["session"], { self.system.console = { _ in nil } }),
			("a console that does not start", 77, ["session", "start", "stop"], { self.consoleStarts = false }),
			("a console that fails to end", 70, ["session", "start", "stop"], { self.consoleStarts = false; self.consoleEnds = false; self.consoleFailed = true }),
			("a runtime lost meanwhile", 77, ["session", "stop"], {
				let console = self.system.console
				self.system.console = { peer in unlink(self.fixture.locks.path + "/.runtime-service-lifecycle-lock"); return console(peer) }
			}),
			("a runtime lost before the session", 77, ["session"], {
				self.system.privateSession = { [unowned self] in asked.append("session"); unlink(fixture.locks.path + "/.runtime-service-lifecycle-lock"); return 0 }
			}),
		]
		for (name, status, steps, change) in refusals {
			let before = openDescriptors()
			try fixture.write(.cli, "#!/bin/sh\n" + script + "\n")
			try fixture.recognize(.cli)
			try change()
			let (said, exit) = inProcessRole { Bridge.run(self.system) }
			XCTAssertEqual(said, [], name)
			XCTAssertEqual(exit, status, name)
			XCTAssertEqual(asked, steps, name)
			// What could not be given back is kept for good: the test alone closes it.
			let kept = openDescriptors().subtracting(before)
			XCTAssertEqual(kept.isEmpty, status == 77, name)
			for descriptor in kept { XCTAssertEqual(Darwin.close(descriptor), 0) }
			try renew()
		}
	}

	func testTheRoleHasOneFlagAndNoOption() {
		XCTAssertTrue(Bridge.handles(arguments: ["launcher", "--installed-physical-source"]))
		for arguments in [["launcher"], ["--installed-physical-source"], ["launcher", "--other"], ["launcher", "--installed-physical-source", "x"]] {
			XCTAssertFalse(Bridge.handles(arguments: arguments), "\(arguments)")
		}
	}
}
#endif
