// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportLauncherTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Launcher Tests
// DESCRIPTION:
// The launcher asks its verified helper what it is for, opens one administrator
// prompt and reads one report from the helper that answers it. Anything else ends
// before the prompt, or says that the helper's end is not known.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import CryptoKit
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportLauncherTests: XCTestCase {
	private typealias Fixture = VHIDReportLauncherFixture
	private typealias Operation = OwnedVirtualHIDDaemonReportMainOperation
	private var fixture: VHIDReportLauncherFixture!
	private var files = 0, before: Set<Int32> = []

	override func setUpWithError() throws {
		before = openDescriptors()
		try begin()
		try XCTSkipUnless(fixture.system.isolate(), "the test program must lead its own session")
	}
	override func tearDownWithError() throws { try end() }
	private func begin() throws { fixture = try Fixture(root: VHIDReportFixture.folder()); files = steadyOpenFileCount() - 1 }
	private func end() throws { try fixture.remove(); fixture = nil; VHIDReportFixture.close(since: before) }
	/// The launcher holds nothing any more; the end that spoke to the child is the fixture's own.
	private func assertClosed(_ message: String, line: UInt = #line) { fixture.child.kill(); assertOpenFiles(comeBackTo: files, message, line: line) }
	private func renew() throws { try end(); try begin() }
	private func run() throws -> Int32 {
		try offMainThread { [system = fixture.system] in Operation.run(arguments: ["launcher", Fixture.role], in: system) }
	}
	private let cancelled: NSDictionary = [NSAppleScript.errorNumber: -128]

	func testTheReportIsAskedOnceAndSaidInOneLine() throws {
		for values in [[1, 0, 0, 0, 0], [0, 1, 0, 0, 0], [0, 0, 1, 0, 0], [0, 0, 0, 1, 0], [0, 0, 0, 0, 1], [1, 1, 0, 1, 1]] as [[UInt8]] {
			fixture.prompted = { try $0.answer([1, 1, 1] + values, 0); return nil }
			XCTAssertEqual(try run(), 0)
			XCTAssertEqual(fixture.written, ["OWNED_VHD_DAEMON_REPORT|1|historical-observer-connection|" + values.map(String.init).joined(separator: "|") + "|remote-cleanup-unobserved\n"])
			XCTAssertEqual(fixture.scripts.count, 1)
			XCTAssertEqual(fixture.logged, [])
			let script = try XCTUnwrap(fixture.scripts.first), digest = SHA256.hash(data: try Data(contentsOf: fixture.program)).map { String(format: "%02x", $0) }.joined()
			XCTAssertTrue(script.hasPrefix("do shell script \"/usr/bin/env -i ")); XCTAssertTrue(script.hasSuffix("\" with administrator privileges"))
			for part in [fixture.helper.path, digest, String(repeating: "aa", count: 20), String(repeating: "bb", count: 20), VHIDReportFixture.role, "ERGOPTI_VHD_REPORT_ROUTE="] {
				XCTAssertTrue(script.contains(part), part)
			}
			XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.route), "the meeting place is removed")
			XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fixture.root.path), ["Downloaded.app"])
			assertClosed("everything is closed")
			try renew()
		}
	}

	func testEachEndHasItsOwnStatus() throws {
		let good: [UInt8] = [1, 1, 1, 1, 1, 0, 1, 1], none: [UInt8] = [1, 1, 2, 0, 0, 0, 0, 0], debt: [UInt8] = [1, 1, 3, 0, 0, 0, 0, 0]
		let cases: [(String, Int32, (Fixture) throws -> NSDictionary?)] = [
			("no report", 77, { try $0.answer(none, 77); return nil }), ("no report, said as an error", 77, { try $0.answer(none, 77); return [NSAppleScript.errorNumber: 77] }),
			("a stage left", 75, { try $0.answer(debt, 75); return nil }), ("a report and a failure", 75, { try $0.answer(good, 75); return nil }),
			("no report and a success", 75, { try $0.answer(none, 0); return nil }), ("no report and another failure", 75, { try $0.answer(none, 78); return nil }),
			("a stage left, said otherwise", 75, { try $0.answer(debt, 77); return nil }), ("a report without a yes", 75, { try $0.answer([1, 1, 1, 2, 0, 0, 0, 0], 0); return nil }),
			("a request in return", 75, { try $0.answer([0, 1, 0, 0, 0, 0, 0, 0], 0); return nil }),
			("the prompt closed", 1, { _ in self.cancelled }), ("the shell refused", 75, { _ in [NSAppleScript.errorNumber: 77] }), ("nobody came", 75, { _ in nil }),
		]
		for (name, status, prompted) in cases {
			fixture.prompted = prompted
			XCTAssertEqual(try run(), status, name)
			XCTAssertEqual(fixture.written, [], name)
			XCTAssertEqual(fixture.scripts.count, 1, name)
			if status != 75 { assertClosed(name) }
			try renew()
		}
	}

	func testAReportThatCannotBeWrittenIsNotSaid() throws {
		fixture.prompted = { try $0.answer([1, 1, 1, 1, 1, 1, 1, 1], 0); return nil }
		fixture.system.request.write = { _ in throw POSIXError(.EPIPE) }
		XCTAssertEqual(try run(), 75)
	}

	func testNothingIsAskedOfTheAdministratorWhenSomethingIsWrong() throws {
		let changes: [(String, () throws -> Void)] = [
			("root", { self.fixture.users = (0, 0) }), ("another effective user", { self.fixture.users = (501, 0) }), ("other words", { self.fixture.system.report.arguments = { ["launcher"] } }),
			("another signer", { self.fixture.signer = Data("another".utf8) }), ("no code", { self.fixture.system.report.surroundings.principal = { (errSecCSStaticCodeNotFound, nil) } }),
			("no helper", { self.fixture.system.helper = { .failure(.downloadAbsent) } }), ("a helper that is gone", { try FileManager.default.removeItem(at: self.fixture.helper) }),
			("a helper that is a file", { try FileManager.default.removeItem(at: self.fixture.helper); try Data("x".utf8).write(to: self.fixture.helper) }),
			("a helper without its program", { try FileManager.default.removeItem(at: self.fixture.program) }),
			("a helper of another shape", { self.fixture.system.shape = { _ in false } }), ("a helper without a signature", { self.fixture.system.request.code = { _, _ in nil } }),
			("a helper without a hash", { self.fixture.fields[kSecCodeInfoCdHashes as String] = nil }), ("a helper without parts", { self.fixture.slices = [:] }),
			("another name", { self.fixture.fields[kSecCodeInfoIdentifier as String] = Identifiers.BundleIds.launcher }),
			("no meeting folder", { self.fixture.system.report.meetings = self.fixture.root.path + "/absent" }), ("no session", { self.fixture.system.isolate = { false } }),
			("no clock", { self.fixture.system.report.clock = { nil } }), ("no prompt", { self.fixture.system.prompt = { _ in nil } }),
			// What the helper says it is for.
			("another purpose", { try self.fixture.writeHelper("echo 'OWNED_VHD_DAEMON_REPORT_PURPOSE|1|install'") }), ("a failure", { try self.fixture.writeHelper("echo '\(Fixture.reply)'; exit 3") }),
			("no words", { try self.fixture.writeHelper("exit 0") }), ("a complaint", { try self.fixture.writeHelper("echo '\(Fixture.reply)'; echo no >&2") }),
			("more words", { try self.fixture.writeHelper("echo '\(Fixture.reply)'; echo more") }), ("too many words", { try self.fixture.writeHelper("printf '%0200d' 1") }),
			("no such program", { try Data("#!/absent\n".utf8).write(to: self.fixture.program) }),
			("a child nobody knows", { self.fixture.system.report.guest = { _ in nil } }), ("a child from elsewhere", { self.fixture.place = URL(fileURLWithPath: "/elsewhere") }),
			("a child without a place", { self.fixture.place = nil }),
		]
		for (name, change) in changes {
			try change()
			XCTAssertEqual(try run(), 77, name)
			XCTAssertEqual(fixture.scripts, [], name)
			XCTAssertEqual(fixture.written, [], name)
			XCTAssertEqual(fixture.logged, name == "no helper" ? ["owned runtime: installer helper refused (\(OwnedRuntimeDownloadedHelper.Refusal.downloadAbsent.rawValue)): \(OwnedRuntimeDownloadedHelper.Refusal.downloadAbsent.explanation)."] : [], name)
			XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: fixture.root.path).contains { $0.hasPrefix(".ergopti") }, "\(name): no meeting place stays")
			assertClosed(name)
			try renew()
		}
		// What was held for these checks is not known to be closed.
		for change in [{ $0.system.launcher = { nil } }, { XCTAssertEqual(chmod($0.program.path, 0o777), 0) }] as [(Fixture) -> Void] {
			change(fixture)
			XCTAssertEqual(try run(), 75)
			XCTAssertEqual(fixture.scripts, [])
			try renew()
		}
	}

	/// A helper that is not the verified one is not even asked what it is for.
	func testAForeignHelperIsNotStarted() throws {
		let mark = fixture.root.path + "/started"
		let changes: [(String, () throws -> Void)] = [
			("another signer", { self.fixture.signer = Data("another".utf8) }), ("another shape", { self.fixture.system.shape = { _ in false } }),
			("no signature", { self.fixture.fields[kSecCodeInfoCMS as String] = Data() }), ("no hash", { self.fixture.fields[kSecCodeInfoCdHashes as String] = nil }),
			("another launcher", { self.fixture.system.report.surroundings.system.certificate = { _ in Data("another".utf8) } }),
			("no session", { self.fixture.system.isolate = { false } }),
		]
		for (name, change) in changes {
			try fixture.writeHelper("echo > '\(mark)'")
			try change()
			XCTAssertEqual(try run(), 77, name)
			XCTAssertFalse(FileManager.default.fileExists(atPath: mark), name)
			try renew()
		}
	}

	/// The program that answers must be the one that was checked.
	func testAHelperReplacedWhenItStartsIsNotBelieved() throws {
		let changes: [(String, (Fixture) -> Void)] = [
			("another hash", { $0.fields[kSecCodeInfoCdHashes as String] = [Data(repeating: 9, count: 32)] }), ("another signer", { $0.signer = Data("another".utf8) }),
			("a changed file", { XCTAssertEqual(chmod($0.program.path, 0o700), 0) }), ("a stopped launcher", { $0.publisherUsers = (502, 502) }),
		]
		for (name, change) in changes {
			let guest = fixture.system.report.guest
			fixture.system.report.guest = { change(self.fixture); return guest($0) }
			XCTAssertNotEqual(try run(), 0, name)
			XCTAssertEqual(fixture.scripts, [], name)
			try renew()
		}
	}

	func testAStopWhileTheHelperIsAskedOpensNoPrompt() throws {
		let mark = fixture.root.path + "/started"
		try fixture.writeHelper("echo > '\(mark)'; while [ -e '\(mark)' ]; do sleep 0.01; done; echo '\(Fixture.reply)'")
		let operation = try acquire()
		XCTAssertTrue(try offMainThread { operation.start() })
		while !FileManager.default.fileExists(atPath: mark) { usleep(LauncherTimings.testFastPoll.microseconds) }
		operation.requestStop()
		XCTAssertEqual(unlink(mark), 0)
		XCTAssertEqual(try follow(operation), "unavailable")
		XCTAssertEqual(fixture.scripts, [])
		XCTAssertTrue(operation.retired())
	}

	func testALauncherThatStartedWrongIsNotMadeGood() throws {
		fixture.users = (0, 0)
		let root = try acquire()
		fixture.users = (501, 501)
		XCTAssertFalse(try offMainThread { root.start() })
		try renew()
		let own = fixture.system.launcher
		fixture.system.launcher = { let found = own(); self.fixture.publisherUsers = (502, 502); return found }
		let late = try acquire()
		fixture.publisherUsers = (501, 501)
		XCTAssertFalse(try offMainThread { late.start() })
		XCTAssertEqual(try poll(late), "unavailable")
	}

	/// The process that answers is the one that came, from its first word to its last.
	func testAHelperThatIsReplacedIsNotHeard() throws {
		let changes: [(inout ergopti_vhd_report_peer_identity) -> Void] = [{ $0.pid = getpid() }, { $0.uid += 1 }, { $0.start_seconds += 1 }, { $0.start_microseconds += 1 }]
		for (index, change) in changes.enumerated() {
			var replaced = false
			fixture.peer = { var found = $0; if replaced { change(&found) }; return found }
			fixture.prompted = { fixture in
				let end = try VHIDReportEnd.connect(fixture.route), request = end.receive(64)
				XCTAssertEqual(request.count, 64)
				XCTAssertEqual(end.receive(1, within: 50), Data(), "asked once")
				replaced = true
				end.send(Fixture.frame([1, 1, 1, 1, 1, 1, 1, 1], to: request))
				for _ in 0..<60 { usleep(LauncherTimings.testFastPoll.microseconds) }
				return nil
			}
			XCTAssertEqual(try run(), 75, "\(index)")
			XCTAssertEqual(fixture.written, [], "\(index)")
			try renew()
		}
	}

	func testTheRoleRunsWithItsOwnWordsAwayFromTheMainThread() throws {
		XCTAssertEqual(Operation.run(arguments: ["launcher", Fixture.role], in: fixture.system), 64)
		XCTAssertEqual(try offMainThread { [system = fixture.system] in Operation.run(arguments: ["launcher", "--other"], in: system) }, 64)
		XCTAssertEqual(fixture.scripts, [])
	}

	func testATextIsQuotedForTheShellAndForAppleScript() {
		XCTAssertEqual(Operation.quote("a'b"), "'a'\"'\"'b'")
		XCTAssertEqual(Operation.appleQuote("say \"a\\b\""), "\"say \\\"a\\\\b\\\"\"")
		XCTAssertEqual(Operation.testRequirementArgument("identifier x"), "=identifier x")
	}

	func testAHelperThatDoesNotSayItsPurposeInTimeIsEnded() throws {
		let mark = fixture.root.path + "/started"
		try fixture.writeHelper("echo $$ > '\(mark)'; exec sleep 60")
		DispatchQueue.global().async { [fixture] in
			while !FileManager.default.fileExists(atPath: mark) { usleep(LauncherTimings.testFastPoll.microseconds) }
			fixture?.wait(seconds: 2)
		}
		XCTAssertNotEqual(try run(), 0)
		XCTAssertEqual(fixture.scripts, [])
		let child = try XCTUnwrap(pid_t(String(contentsOfFile: mark, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
		let deadline = ProcessInfo.processInfo.systemUptime + 5
		while kill(child, 0) == 0 && ProcessInfo.processInfo.systemUptime < deadline {
			var status: Int32 = 0
			_ = waitpid(child, &status, WNOHANG)
			usleep(LauncherTimings.testFastPoll.microseconds)
		}
		XCTAssertNotEqual(kill(child, 0), 0, "it does not outlive its question")
	}

	/// Another program than the staged helper cannot answer in its place.
	func testOnlyTheStagedHelperIsHeard() throws {
		let changes: [(String, (Fixture) -> Void)] = [
			("another user", { $0.peer = { var found = $0; found.uid += 1; return found } }), ("nobody", { $0.peer = { _ in nil } }), ("no code", { $0.system.report.guest = { _ in nil } }),
			("the downloaded copy", { $0.place = $0.helper }), ("no place", { $0.place = nil }), ("another signer", { $0.signer = Data("another".utf8) }),
			("another program", { $0.fields[kSecCodeInfoCdHashes as String] = [Data(repeating: 8, count: 32)] }), ("no hash", { $0.fields[kSecCodeInfoCdHashes as String] = nil }),
			("the launcher", { $0.fields[kSecCodeInfoIdentifier as String] = Identifiers.BundleIds.launcher }),
		]
		for (name, change) in changes {
			fixture.prompted = { fixture in
				change(fixture)
				let end = try VHIDReportEnd.connect(fixture.route)
				XCTAssertEqual(end.receive(1, within: 60), Data(), "\(name): it is told nothing")
				return nil
			}
			let guest = fixture.system.report.guest
			if name == "no code" {
				fixture.system.report.guest = { [unowned self] in fixture.scripts.isEmpty ? guest($0) : nil }
			}
			XCTAssertEqual(try run(), 75, name)
			XCTAssertEqual(fixture.written, [], name)
			try renew()
		}
	}

	private func acquire() throws -> Operation { try offMainThread { [system = fixture.system] in Operation.acquire(in: system) } }
	private func poll(_ operation: Operation) throws -> String { try offMainThread { String(describing: operation.poll()) } }
	/// Polls until there is something to say.
	private func follow(_ operation: Operation) throws -> String {
		let deadline = ProcessInfo.processInfo.systemUptime + 10
		while ProcessInfo.processInfo.systemUptime < deadline {
			let answer = try poll(operation)
			if answer != "pending" { return answer }
			usleep(LauncherTimings.testFastPoll.microseconds)
		}
		return "pending"
	}

	func testARequestIsStartedOnce() throws {
		XCTAssertFalse(Operation.acquire(in: fixture.system).start(), "the main thread is not blocked")
		fixture.prompted = { try $0.answer([1, 1, 1, 1, 1, 1, 1, 1], 0); return nil }
		let operation = try acquire()
		XCTAssertEqual(try poll(operation), "pending")
		XCTAssertFalse(operation.retired())
		XCTAssertTrue(try offMainThread { operation.start() })
		XCTAssertFalse(try offMainThread { operation.start() }, "asked once")
		XCTAssertFalse(operation.retire(), "it is at work")
		XCTAssertEqual(String(describing: operation.poll()), "unavailable", "the main thread is not blocked")
		XCTAssertTrue(try follow(operation).hasPrefix("historical"))
		XCTAssertTrue(operation.retired())
		XCTAssertTrue(operation.retire())
		XCTAssertTrue(try poll(operation).hasPrefix("historical"), "said again")
		XCTAssertFalse(try offMainThread { operation.start() })
		XCTAssertEqual(fixture.scripts.count, 1)
	}

	func testARequestThatIsNotStartedCanEnd() throws {
		let operation = try acquire()
		XCTAssertTrue(operation.retire()); XCTAssertTrue(operation.retired())
		XCTAssertFalse(try offMainThread { operation.start() })
		assertClosed("ended")
		let stopped = try acquire()
		stopped.requestStop()
		XCTAssertFalse(try offMainThread { stopped.start() })
		XCTAssertEqual(try poll(stopped), "unavailable")
		XCTAssertTrue(stopped.retired())
		let lost = try acquire()
		fixture.publisherUsers = (502, 502)
		XCTAssertFalse(try offMainThread { lost.start() })
		XCTAssertEqual(try poll(lost), "unavailable")
	}

	/// The helper is told when the launcher no longer wants its report.
	func testAStoppedRequestIsWithdrawn() throws {
		var words: [UInt8] = []
		let asked = DispatchSemaphore(value: 0), told = DispatchSemaphore(value: 0)
		fixture.prompted = { fixture in
			let end = try VHIDReportEnd.connect(fixture.route), first = end.receive(64)
			asked.signal(); told.wait()
			let second = end.receive(64)
			words = [first, second].map { $0.count == 64 ? $0[$0.startIndex + 9] : 0 }
			XCTAssertEqual(first.suffix(32), second.suffix(32), "the same request")
			end.send(Fixture.frame([1, 1, 2, 0, 0, 0, 0, 0], to: first))
			fixture.child.end(77)
			return nil
		}
		let operation = try acquire()
		XCTAssertTrue(try offMainThread { operation.start() })
		let deadline = ProcessInfo.processInfo.systemUptime + 10
		while asked.wait(timeout: .now()) == .timedOut && ProcessInfo.processInfo.systemUptime < deadline { _ = try poll(operation); usleep(LauncherTimings.testFastPoll.microseconds) }
		try offMainThread { operation.requestStop() }
		told.signal()
		XCTAssertEqual(try follow(operation), "unavailable")
		XCTAssertEqual(words, [1, 2])
		XCTAssertTrue(operation.retired())
	}

	/// The application may be replaced while the prompt waits for the password: the request still ends.
	func testALauncherReplacedDuringThePromptEnds() throws {
		let changes: [(Fixture) -> Void] = [{ $0.publisherUsers = (502, 502) }, { XCTAssertEqual(chmod(URL(fileURLWithPath: $0.route).deletingLastPathComponent().path, 0o755), 0) }]
		for (index, change) in changes.enumerated() {
			fixture.prompted = { fixture in
				let end = try VHIDReportEnd.connect(fixture.route), request = end.receive(64)
				XCTAssertEqual(request.count, 64)
				change(fixture)
				fixture.child.end(75)
				return nil
			}
			let started = ProcessInfo.processInfo.systemUptime
			XCTAssertEqual(try run(), 75)
			XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 5)
			XCTAssertEqual(fixture.written, [])
			let place = URL(fileURLWithPath: fixture.route).deletingLastPathComponent().path
			XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.route), "nobody can meet any more")
			XCTAssertEqual(FileManager.default.fileExists(atPath: place), index == 1, "a folder somebody changed is not removed")
			try renew()
		}
	}

	/// The administrator's shell may fail before its helper connects: the meeting folder does not stay.
	func testAShellThatEndsAloneLeavesNoFolder() throws {
		fixture.prompted = { _ in [NSAppleScript.errorNumber: 77] }
		XCTAssertEqual(try run(), 75)
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fixture.root.path), ["Downloaded.app"])
	}

	/// Whatever is lost on the way, no report is said, and no prompt opens after the loss.
	func testALossAtAnyMomentGivesNoReport() throws {
		func work(_ lose: ((Int) -> Void)?) throws -> (status: Int32, asked: Int) {
			var asked = 0
			let lock = NSLock(), users = fixture.system.report.surroundings.users
			fixture.system.report.surroundings.users = { lock.lock(); asked += 1; let now = asked; lock.unlock(); lose?(now); return users() }
			fixture.prompted = { fixture in
				let end = try VHIDReportEnd.connect(fixture.route), request = end.receive(64, within: 300)
				if request.count == 64 { end.send(Fixture.frame([1, 1, 1, 1, 1, 1, 1, 1], to: request)) }
				fixture.child.end(0)
				return nil
			}
			return (try run(), asked)
		}
		let whole = try work(nil)
		XCTAssertEqual(whole.status, 0)
		XCTAssertGreaterThan(whole.asked, 30)
		try renew()
		let losses: [(String, (Fixture) -> Void)] = [("the user", { $0.users = (0, 0) }), ("the effective user", { $0.users = (501, 0) }), ("the publisher", { $0.publisherUsers = (502, 502) })]
		for (index, loss) in losses.enumerated() {
			for step in stride(from: 1 + index, to: whole.asked * 2 / 3, by: losses.count * 2) {
				let result = try work { [unowned self] in if $0 == step { loss.1(fixture) } }
				XCTAssertNotEqual(result.status, 0, "\(loss.0) at \(step) of \(whole.asked)")
				XCTAssertEqual(fixture.written, [])
				try renew()
			}
		}
	}
}
#endif
