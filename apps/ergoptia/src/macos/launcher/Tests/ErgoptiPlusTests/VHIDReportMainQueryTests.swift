// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainQueryTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Query Tests
// DESCRIPTION:
// Every step between the start of a request and its password prompt. What is lost,
// changed, stopped or too late at one step is seen before the next one: the
// helper is not started, no meeting place is made and nothing is asked of the
// administrator.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainQueryTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private typealias Fixture = VHIDReportLauncherFixture
	private var desk: VHIDReportMainDesk!
	private var before: Set<Int32> = []
	/// What the launcher asked, in order, and what happens when it asks the n-th thing of that name.
	private var steps: [String] = [], events: [String: () -> Void] = [:]

	override func setUpWithError() throws { before = openDescriptors(); try begin() }
	override func tearDownWithError() throws { try finish() }
	private func finish() throws { try desk?.remove(); desk = nil; VHIDReportFixture.close(since: before) }
	private func renew() throws { try finish(); try begin() }
	private func begin() throws {
		desk = try Desk(); steps = []; events = [:]
		let system = desk.fixture.system
		func step(_ name: String) { steps.append(name); events["\(name) \(steps.filter { $0 == name }.count)"]?(); events[name]?() }
		desk.fixture.system.helper = { step("helper"); return system.helper() }
		desk.fixture.system.request.code = { step($1 == nil ? "code" : "part"); return system.request.code($0, $1) }
		desk.fixture.system.shape = { step("shape"); return system.shape($0) }
		desk.fixture.system.isolate = { step("isolate"); return system.isolate() }
		desk.fixture.system.report.clock = { step("clock"); return system.report.clock() }
		desk.fixture.system.report.guest = { step("guest"); return system.report.guest($0) }
		desk.fixture.system.prompt = { step("prompt"); return system.prompt($0) }
		desk.fixture.prompted = { _ in [NSAppleScript.errorNumber: -128] }
	}
	/// The steps without the questions about the time that end them.
	private var stepsBeforeTheWait: [String] { Array(steps.reversed().drop { $0 == "clock" }.reversed()) }
	private var mark: String { desk.fixture.root.path + "/started" }
	private func lose() { desk.fixture.users = (0, 0) }
	private func stop() { desk.operation.requestStop() }
	private func expire() { desk.fixture.wait(seconds: 3) }
	/// Nothing was asked of the administrator, and nothing is left of the request.
	private func assertNoPrompt(_ name: String, owed: Bool = false, line: UInt = #line) throws {
		XCTAssertFalse(steps.contains("prompt"), name, line: line)
		XCTAssertEqual(try desk.poll(), owed ? "cleanupPending" : "unavailable", name, line: line)
		XCTAssertEqual(desk.operation.retired(), !owed, name, line: line)
		XCTAssertEqual(try desk.places(), [], name, line: line)
	}

	func testEverythingInOrderAsksThePasswordOnce() throws {
		try desk.begin()
		XCTAssertEqual(steps.prefix(5), ["helper", "code", "shape", "clock", "isolate"])
		XCTAssertEqual(steps.suffix(3), ["part", "part", "prompt"])
		XCTAssertEqual(try desk.poll(), "cancelled")
		XCTAssertTrue(desk.operation.retired())
	}

	/// The launcher is no longer itself from this step on: these are all the steps it takes. While a helper it made
	/// is being ended, it only goes on asking the time.
	func testALauncherLostAtAStepDoesNotTakeTheNext() throws {
		let first = ["helper", "code", "shape"], started = first + ["clock", "isolate"], looked = started + ["clock", "clock", "guest"]
		let cases = [("helper", first), ("code", first), ("shape", first), ("clock 1", first), ("isolate", started), ("clock 2", started),
					 ("clock 3", looked), ("guest 1", looked)]
		for (moment, taken) in cases {
			try desk.fixture.writeHelper("echo > '\(mark)'; echo '\(Fixture.reply)'")
			var files = 0
			events["shape"] = { files = openFileCount() }
			events[moment] = { [unowned self] in if moment == "shape" { files = openFileCount() }; lose() }
			try desk.begin()
			XCTAssertEqual(stepsBeforeTheWait, taken, moment)
			if moment != "clock 2", taken.count <= started.count { XCTAssertEqual(openFileCount(), files, "\(moment): not even a pipe is made") }
			XCTAssertFalse(desk.exists(mark), "\(moment): the helper never ran")
			desk.fixture.users = (501, 501)
			try assertNoPrompt(moment)
			try renew()
		}
	}

	/// It is looked at twice more before its helper is even searched.
	func testALauncherLostJustAfterALookIsSeenAtTheNext() throws {
		for number in 1...2 {
			try desk.acquire()
			desk.looked = Desk.at(number) { [unowned self] in lose() }
			try desk.begin()
			XCTAssertEqual(steps, [], "\(number)")
			try renew()
		}
	}

	/// The launcher looks at itself this many times before each step: lost at any of them, it does not take the step.
	func testEachLookBeforeAStepCounts() throws {
		let table: [(after: String?, looks: Int, next: String)] = [
			(nil, 5, "helper"), ("clock 1", 1, "isolate"), ("isolate", 2, "clock 2"), ("clock 2", 1, "clock 3"),
			("last clock", 4, "part 1"), ("part 2", 4, "prompt"),
		]
		for (after, looks, next) in table {
			for look in 1...looks {
				let lost = Desk.at(look) { [unowned self] in lose() }
				if let after { events[after] = { [unowned self] in desk.look = lost } } else { desk.look = lost }
				var taken = false
				events[next] = { taken = true }
				if after == "last clock" { whenTheHelperIsCollected { [unowned self] in desk.look = lost } }
				try desk.acquire()
				if try offMainThread({ [desk] in desk!.operation.start() }) {
					LeaseGuardianFixture.until("it ends") { Desk.part(desk.operation!, "scriptFinished") == true }
				}
				let ending = next.hasPrefix("clock") && steps.last == "clock"
				// To end a helper it already made, it asks the time once more, but not about the helper.
				XCTAssertTrue(ending ? !steps.contains("guest") : !taken, "look \(look) before \(next)")
				desk.fixture.users = (501, 501)
				try assertNoPrompt("look \(look) before \(next)")
				try renew()
			}
		}
	}
	/// Runs this when the launcher asks the time for the last time: its helper has answered and is gone.
	private func whenTheHelperIsCollected(_ body: @escaping () -> Void) {
		var last = false
		events["clock"] = { [unowned self] in
			guard !last, Desk.part(desk.operation!, "queryNativeClosed") == true else { return }
			last = true; body()
		}
	}

	func testAHelperChangedWhileItIsReadIsNotAsked() throws {
		events["shape"] = { [unowned self] in XCTAssertEqual(Darwin.chmod(desk.fixture.program.path, 0o700), 0) }
		try desk.begin()
		XCTAssertEqual(steps, ["helper", "code", "shape"])
		try assertNoPrompt("changed")
	}

	/// The time allowed is over from this question on; the last one comes when the helper has answered and is gone.
	func testAnEnquiryThatTookTooLongOpensNoPrompt() throws {
		for question in 2...6 {
			try desk.fixture.writeHelper("echo > '\(mark)'; echo '\(Fixture.reply)'")
			events["clock \(question)"] = { [unowned self] in expire() }
			try desk.begin()
			XCTAssertFalse(steps.contains("prompt"), "\(question)")
			if question <= 3 {
				XCTAssertFalse(steps.contains("guest"), "\(question): nothing is asked about a helper that comes too late")
				XCTAssertFalse(desk.exists(mark), "\(question)")
			}
			try renew()
		}
		var last = false
		events["clock"] = { [unowned self] in if !last, Desk.part(desk.operation!, "queryNativeClosed") == true { last = true; expire() } }
		try desk.begin()
		XCTAssertTrue(last)
		try assertNoPrompt("the last")
	}

	func testAStopAtAnyStepOpensNoPrompt() throws {
		let started = ["helper", "code", "shape", "clock", "isolate"]
		for (moment, taken) in [("helper", started), ("isolate", started), ("clock 2", started), ("guest 1", nil), ("guest 2", nil), ("part 1", nil), ("part 2", nil)]
			as [(String, [String]?)] {
			events[moment] = { [unowned self] in stop() }
			// It is asked who it is a second time only while it runs: this one would never end by itself.
			if moment == "guest 2" { try desk.fixture.writeHelper("exec sleep 60") }
			try desk.begin()
			if let taken { XCTAssertEqual(stepsBeforeTheWait, taken, moment) }
			try assertNoPrompt(moment)
			try renew()
		}
	}

	/// The meeting place is just made, and the request does not hold it yet.
	private func whenThePlaceIsMade(_ body: @escaping () -> Void) {
		var made = false
		desk.look = { [unowned self] in
			guard !made, (try? desk.places())?.isEmpty == false else { return }
			made = true; body()
		}
	}
	func testAStopWhileThePlaceIsMadeAsksNothingMore() throws {
		whenThePlaceIsMade { [unowned self] in stop() }
		try desk.begin()
		XCTAssertFalse(steps.contains("part"))
		try assertNoPrompt("stopped")
	}

	func testAPlaceTouchedAsSoonAsItIsMadeAsksNothingMore() throws {
		var place = ""
		whenThePlaceIsMade { [unowned self] in
			place = desk.fixture.root.path + "/" + ((try? desk.places())?.first ?? "")
			XCTAssertEqual(Darwin.chmod(place, 0o755), 0)
		}
		try desk.begin()
		XCTAssertFalse(steps.contains("part")); XCTAssertFalse(steps.contains("prompt"))
		XCTAssertEqual(Darwin.chmod(place, 0o700), 0)
	}

	/// Once the helper's parts are read, the place is still looked at until the prompt is made.
	func testAPlaceTouchedAtAnyOfTheLastLooksGetsNoPrompt() throws {
		for number in 1...3 {
			events["part 2"] = { [unowned self] in
				desk.look = Desk.at(number) { [unowned self] in XCTAssertEqual(Darwin.chmod(desk.fixture.root.path + "/" + ((try? desk.places())?.first ?? ""), 0o755), 0) }
			}
			try desk.begin()
			XCTAssertFalse(steps.contains("prompt"), "\(number)")
			try renew()
		}
	}

	// =================================================
	// ===== The helper that says what it is for =====
	// =================================================

	/// The pipes it answers through are for it alone, and the launcher never waits on them.
	func testThePipesAreNotLeftToOtherPrograms() throws {
		var pipes: [OwnedVHDReportDescriptor] = [], closing: [Int32] = [], status: [Int32] = []
		events["clock 2"] = { [unowned self] in
			pipes = Desk.part(desk.operation!, "queryDescriptors") ?? []
			closing = pipes.map { fcntl($0.number, F_GETFD) }
			status = pipes.map { fcntl($0.number, F_GETFL) }
		}
		try desk.begin()
		XCTAssertEqual(pipes.count, 6)
		XCTAssertEqual(closing, Array(repeating: FD_CLOEXEC, count: 6))
		XCTAssertEqual(status.filter { $0 & O_ACCMODE == O_RDONLY && $0 & O_NONBLOCK == 0 }, [])
	}

	/// Numbers for new files run out one step later each time: what was opened is closed, and the request just ends.
	func testAnEnquiryWithoutAllItsFilesEndsCleanly() throws {
		var former = rlimit(), opened = 0
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		for spare in 0...7 {
			let restore = { XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0) }
			events["isolate"] = {
				let limit = Desk.limit(sparing: spare)
				var tight = former
				tight.rlim_cur = limit
				XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &tight), 0)
			}
			events["clock 2"] = restore
			try desk.begin()
			restore()
			if steps.contains("prompt") { opened += 1 } else { try assertNoPrompt("\(spare)") }
			try renew()
		}
		XCTAssertGreaterThan(opened, 0); XCTAssertLessThan(opened, 8)
	}

	func testAHelperThatCannotStartLeavesNoPipe() throws {
		var files = 0
		events["isolate"] = { files = openFileCount() }
		try Data("#!/absent\n".utf8).write(to: desk.fixture.program)
		try desk.begin()
		XCTAssertEqual(openFileCount(), files)
		try assertNoPrompt("absent")
	}

	/// It ended before the launcher looked at it: nothing is asked about a process that is gone.
	func testAHelperKilledBeforeItRanIsNotAskedAbout() throws {
		var child: pid_t?
		desk.look = { [unowned self] in
			guard child == nil, desk.operation != nil, let found = desk.asked else { return }
			child = found
			XCTAssertEqual(kill(found, SIGKILL), 0)
			LeaseGuardianFixture.until("it is gone") { ergopti_owned_program_observe(found).nonlive }
		}
		try desk.begin()
		XCTAssertNotNil(child)
		XCTAssertFalse(steps.contains("guest"))
		try assertNoPrompt("killed")
	}

	/// The time never runs out here: one byte too many, or one complaint, ends the helper at once.
	func testOneByteTooManyEndsTheHelper() throws {
		for words in ["printf '%0129d' 0", "printf x >&2"] {
			try desk.fixture.writeHelper("\(words); exec sleep 60")
			desk.fixture.system.report.clock = { 1 }
			try desk.begin()
			try assertNoPrompt(words)
			try renew()
		}
	}

	/// The helper left somebody behind who can still write in its place: its answer has no end.
	func testAPipeSomebodyElseStillHoldsIsNotAnAnswer() throws {
		for other in [">/dev/null", "2>/dev/null"] {
			try desk.fixture.writeHelper("echo '\(Fixture.reply)'; /usr/bin/perl -e 'setpgrp; sleep 2' \(other) &")
			try desk.begin()
			try assertNoPrompt(other)
			try renew()
		}
	}

	/// The pipe the helper was given is no longer the launcher's own: it never runs, and it is still owed.
	func testAPipeReplacedBeforeTheHelperIsMadeIsOwed() throws {
		try desk.fixture.writeHelper("echo > '\(mark)'; echo '\(Fixture.reply)'")
		let (_, writer) = Desk.pipe()
		events["clock 2"] = { [unowned self] in
			let pipes: [OwnedVHDReportDescriptor] = Desk.part(desk.operation!, "queryDescriptors") ?? []
			guard pipes.count == 6 else { return XCTFail("\(pipes.count)") }
			Desk.replace(pipes[1].number, by: writer)
		}
		try desk.begin()
		XCTAssertFalse(steps.contains("guest"))
		let child = try XCTUnwrap(desk.asked)
		defer { kill(child, SIGKILL); var status: Int32 = 0; waitpid(child, &status, 0) }
		try assertNoPrompt("replaced", owed: true)
		XCTAssertFalse(desk.retire())
		XCTAssertFalse(desk.exists(mark))
	}

	/// Every number in use, a watch on a process included.
	private static func numbers() -> Set<Int32> { Set((0..<min(getdtablesize(), 4096)).filter { fcntl($0, F_GETFD) != -1 }) }

	/// The launcher watches its helper through a file: when that one cannot be closed, no password is asked.
	func testAWatchThatCannotBeClosedIsOwed() throws {
		var opened: Set<Int32> = [], watch: Set<Int32> = []
		events["clock 2"] = { opened = Self.numbers() }
		events["guest 1"] = { watch = Self.numbers().subtracting(opened); watch.forEach { Darwin.close($0) } }
		try desk.begin()
		XCTAssertEqual(watch.count, 1)
		try assertNoPrompt("watch", owed: true)
	}

	func testARequestThatEndedLeavesNoNumberInUse() throws {
		// The first one also opens what the system keeps for the whole process.
		var left: [Set<Int32>] = []
		for _ in 0..<2 {
			let opened = Self.numbers()
			try desk.begin()
			XCTAssertEqual(try desk.poll(), "cancelled")
			LeaseGuardianFixture.until("everything is closed") { left.isEmpty || Self.numbers() == opened }
			left.append(Self.numbers().subtracting(opened))
			if left.count == 1 { try renew() }
		}
		XCTAssertEqual(left.last, [])
	}

	// ==============================
	// ===== The time it takes =====
	// ==============================

	private func child() throws -> pid_t {
		try XCTUnwrap(pid_t(String(contentsOfFile: mark, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
	}
	private func sleeps(_ first: String = ":") throws { try desk.fixture.writeHelper("\(first); echo $$ > '\(mark).new'; mv '\(mark).new' '\(mark)'; exec sleep 60") }

	/// Its time ends right after the launcher looked at everything: it is still told to end.
	func testAHelperWhoseTimeEndsBetweenTwoLooksIsEnded() throws {
		try sleeps()
		var looked = false
		desk.look = { looked = true }
		events["clock"] = { [unowned self] in if !looked, desk.exists(mark) { expire() }; looked = false }
		try desk.begin()
		let child = try child()
		LeaseGuardianFixture.until("it ends") { let seen = ergopti_owned_program_observe(child); return seen.nonlive || seen.error_code != 0 }
		var status: Int32 = 0
		_ = waitpid(child, &status, WNOHANG)
		XCTAssertFalse(steps.contains("prompt"))
	}

	/// One that does not listen is not waited for: it is said to be still there.
	func testAHelperThatDoesNotEndIsOwed() throws {
		try sleeps("trap '' TERM")
		events["clock"] = { [unowned self] in if desk.exists(mark) { expire() } }
		try desk.begin()
		let child = try child()
		defer { kill(child, SIGKILL); var status: Int32 = 0; waitpid(child, &status, 0) }
		XCTAssertFalse(desk.retire())
		try assertNoPrompt("still there", owed: true)
		XCTAssertFalse(ergopti_owned_program_observe(child).nonlive)
	}

	/// The launcher rests between two looks at a helper that takes its time.
	func testTheLauncherRestsBetweenTwoLooks() throws {
		try desk.fixture.writeHelper("sleep 0.3; echo '\(Fixture.reply)'")
		var began = 0.0, ended = 0.0, looks = 0
		desk.look = { looks += 1 }
		events["isolate"] = { looks = 0; began = ProcessInfo.processInfo.systemUptime }
		events["part 1"] = { [unowned self] in ended = ProcessInfo.processInfo.systemUptime; desk.look = nil }
		try desk.begin()
		XCTAssertGreaterThan(ended, began)
		// The looks that are not part of the wait are few and always the same.
		XCTAssertLessThan(Double(looks), (ended - began) / LauncherTimings.vhidReportQueryPoll.seconds + 20)
	}
}
#endif
