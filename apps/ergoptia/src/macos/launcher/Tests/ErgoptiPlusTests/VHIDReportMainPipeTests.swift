// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainPipeTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Pipe Tests
// DESCRIPTION:
// The helper says what it is for through two pipes, before any password is asked.
// Here something happens between two calls that follow each other: another file
// takes the number of a pipe, or the system cannot tell who the helper is. The
// launcher sees it, does nothing more with what is not its own and asks nothing.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainPipeTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private typealias Gate = VHIDReportMainGate
	private var desk: VHIDReportMainDesk!
	private var before: Set<Int32> = []
	private var prompts = 0, guests = 0, times = 0
	/// Whether this computer lets a program answer for the system; without that these tests say they were skipped.
	private var stands = true
	/// Called with each question of the launcher's own thread, from the moment it makes its pipes.
	private var answer: ((Gate.Question) -> Gate.Answer)?
	/// Called when the launcher asks who the helper is, and when it asks the time.
	private var guest: (() -> Void)?, time: (() -> Void)?

	override func setUpWithError() throws { before = openDescriptors(); try begin() }
	override func tearDownWithError() throws { try finish() }
	private func finish() throws {
		Gate.release()
		answer = nil; guest = nil; time = nil
		try desk?.remove(); desk = nil
		VHIDReportFixture.close(since: before)
	}
	private func renew() throws { try finish(); try begin() }
	private func begin() throws {
		desk = try Desk()
		prompts = 0; guests = 0; times = 0
		let system = desk.fixture.system
		desk.fixture.system.report.guest = { [unowned self] in guests += 1; guest?(); return system.report.guest($0) }
		desk.fixture.system.report.clock = { [unowned self] in times += 1; time?(); return system.report.clock() }
		desk.fixture.system.isolate = { [unowned self] in
			let alone = system.isolate()
			stands = Gate.answerThisThread { [unowned self] in answer?($0) ?? .goOn }
			return alone
		}
		desk.fixture.prompted = { [unowned self] _ in prompts += 1; return [NSAppleScript.errorNumber: -128] }
	}
	private func ask() throws {
		try desk.begin()
		try XCTSkipUnless(stands, "only Linux lets a program stand between itself and the system")
	}

	// ======================
	// ===== The pipes =====
	// ======================

	/// What the launcher did to its first pipe, and what is done to it meanwhile.
	private struct Pipe { var reader: Int32 = -1, copies = 0, copy = -1, looks = 0, controls: [Int] = [] }
	/// Asks while another file takes the number of the first pipe at one moment, right after the system answered.
	private func ask(replacedAt moment: @escaping (Gate.Question, Pipe) -> Bool) throws -> (pipe: Pipe, foreign: Int32) {
		var pipe = Pipe(), done = false, after: [Int] = []
		let foreign = Desk.pipe().reader
		answer = { question in
			if question.call == .control {
				if done { after.append(question.words[1]) }
				if question.words[1] == Int(F_DUPFD_CLOEXEC) {
					pipe.copies += 1
					if pipe.copies == 1 { pipe.reader = Int32(question.words[0]) }
				}
			}
			if question.call == .statNumber || question.call == .stat, question.path.isEmpty, question.words[0] == pipe.copy { pipe.looks += 1 }
			guard question.call != .signal, question.call != .session else { return .goOn }
			let now = !done && moment(question, pipe)
			guard now || question.call == .control else { return .goOn }
			let result = question.answered()
			if case .give(let number) = result, question.words[1] == Int(F_DUPFD_CLOEXEC), pipe.copies == 1 { pipe.copy = number }
			if now { done = true; Desk.replace(pipe.reader, by: foreign) }
			return result
		}
		try ask()
		XCTAssertTrue(done)
		XCTAssertEqual(prompts, 0); XCTAssertEqual(guests, 0)
		pipe.controls = after
		return (pipe, foreign)
	}

	func testANumberThatIsNoLongerThePipesIsLeftAlone() throws {
		// Just before it is kept from other programs: the other file is not kept from them.
		let first = try ask { question, pipe in (question.call == .statNumber || question.call == .stat) && question.words[0] == pipe.copy && pipe.looks == 2 }
		XCTAssertEqual(fcntl(first.pipe.reader, F_GETFD) & FD_CLOEXEC, 0)
		XCTAssertEqual(first.pipe.controls, [])
		for command in [F_SETFD, F_GETFL, F_SETFL] {
			try renew()
			let next = try ask { question, _ in question.call == .control && question.words[1] == Int(command) }
			XCTAssertEqual(next.pipe.controls, [], "nothing more is asked of any pipe after \(command)")
			XCTAssertEqual(next.pipe.copies, 1, "nor is another one made")
			XCTAssertEqual(try desk.poll(), "cleanupPending")
		}
	}

	/// The copy that is kept to know the pipe again was made of another one, whose number was then given back.
	func testACopyOfAnotherPipeIsNotKept() throws {
		let foreign = Desk.pipe().reader
		var once = false
		answer = { question in
			guard question.call == .control, question.words[1] == Int(F_DUPFD_CLOEXEC), !once else { return .goOn }
			once = true
			let reader = Int32(question.words[0]), saved = Darwin.dup(reader)
			Desk.replace(reader, by: foreign)
			let result = question.answered()
			Desk.replace(reader, by: saved)
			Darwin.close(saved)
			return result
		}
		try ask()
		XCTAssertTrue(once)
		XCTAssertEqual(prompts, 0); XCTAssertEqual(guests, 0)
		XCTAssertEqual(try desk.poll(), "unavailable")
	}

	func testAPipeWhoseStateCannotBeReadIsRefused() throws {
		var asked: [Int] = []
		answer = { question in
			guard question.call == .control else { return .goOn }
			asked.append(question.words[1])
			return question.words[1] == Int(F_GETFL) ? .refuse(EIO) : .goOn
		}
		try ask()
		XCTAssertFalse(asked.contains(Int(F_SETFL)))
		XCTAssertEqual(prompts, 0); XCTAssertEqual(guests, 0)
		XCTAssertEqual(try desk.poll(), "unavailable")
	}

	/// The number of the standard input is the only one left when a pipe is copied: it is as good as any other.
	func testACopyUnderTheNumberZeroIsKept() throws {
		try Desk.withInputFree {
			var once = false
			answer = { question in
				guard question.call == .control, question.words[1] == Int(F_DUPFD_CLOEXEC), !once else { return .goOn }
				once = true
				Darwin.close(STDIN_FILENO)
				return Desk.sparing(1) { question.answered() }
			}
			try ask()
			XCTAssertTrue(once)
			XCTAssertEqual(prompts, 1)
			XCTAssertEqual(try desk.poll(), "cancelled")
		}
	}

	/// The copy of one of the pipes is another's at the end: it cannot be closed, so no password is asked.
	func testACopyThatCannotBeClosedIsOwed() throws {
		for index in [2, 5] {
			let foreign = Desk.pipe().reader
			guest = { [unowned self] in
				guest = nil
				let pipes: [OwnedVHDReportDescriptor] = Desk.part(desk.operation!, "queryDescriptors") ?? []
				guard pipes.count == 6 else { return XCTFail("\(pipes.count)") }
				Desk.replace(pipes[index].number, by: foreign)
			}
			try desk.begin()
			XCTAssertEqual(prompts, 0, "\(index)")
			XCTAssertEqual(try desk.poll(), "cleanupPending", "\(index)")
			XCTAssertFalse(desk.retire(), "\(index)"); XCTAssertFalse(desk.operation.retired(), "\(index)")
			try renew()
		}
	}

	// ========================
	// ===== The helper =====
	// ========================

	/// The system refuses to start it, for the reason whose number is the smallest: nothing is owed.
	func testAHelperTheSystemRefusesIsNotOwed() throws {
		answer = { $0.call == .session ? .give(1) : .goOn }
		try ask()
		XCTAssertEqual(prompts, 0); XCTAssertEqual(guests, 0)
		XCTAssertEqual(try desk.poll(), "unavailable")
		XCTAssertTrue(desk.operation.retired())
	}

	/// The system cannot tell once who the helper is, before it runs: it is ended, and never asked about.
	func testAHelperTheSystemCannotTellIsRefused() throws {
		for look in 1...3 {
			var births = 0
			answer = { [unowned self] question in
				guard isBirth(question) else { return .goOn }
				births += 1
				return births == look ? .refuse(EMFILE) : .goOn
			}
			try ask()
			XCTAssertGreaterThanOrEqual(births, look)
			XCTAssertEqual(guests, 0, "\(look)"); XCTAssertEqual(prompts, 0, "\(look)")
			XCTAssertEqual(try desk.poll(), "unavailable", "\(look)")
			try renew()
		}
	}

	/// The process under the helper's number was not born when the helper was: it is another one, and is not let go on.
	func testAProcessBornAtAnotherMomentIsNotTheHelper() throws {
		let second = sysconf(Int32(_SC_CLK_TCK))
		for (name, change) in [("another second", { $0 + second }), ("another part of the second", { $0 % second == 0 ? $0 + 1 : $0 - 1 })] as [(String, (Int) -> Int)] {
			var births = 0
			answer = { [unowned self] question in
				guard isBirth(question) else { return .goOn }
				births += 1
				return births == 3 ? question.answered(in: desk.fixture.root) { fields in
					if let birth = Int(fields[19]) { fields[19] = String(change(birth)) }
				} : .goOn
			}
			try ask()
			XCTAssertGreaterThanOrEqual(births, 3, name)
			XCTAssertEqual(guests, 0, name); XCTAssertEqual(prompts, 0, name)
			XCTAssertEqual(try desk.poll(), "unavailable", name)
			try renew()
		}
	}
	/// Whether the system is asked about a process other than this one.
	private func isBirth(_ question: Gate.Question) -> Bool {
		let path = question.path
		return question.call == .open && path.hasPrefix("/proc/") && path.hasSuffix("/stat") && path != "/proc/stat" && path != "/proc/\(getpid())/stat"
	}

	/// It could not be let go on, nor ended at once: nobody asks again who it is.
	func testAHelperThatCannotGoOnIsNotAskedAboutAgain() throws {
		var helper: pid_t?, ending = false
		answer = { question in
			guard question.call == .signal, !ending, helper == nil || question.words[1] == Int(SIGKILL) else { return .goOn }
			guard helper == nil else { return .give(0) }
			helper = pid_t(question.words[0])
			return .refuse(EPERM)
		}
		// Whoever really ends it comes when the launcher waits for that.
		time = {
			guard let helper else { return }
			ending = true
			Darwin.kill(helper, SIGKILL)
			ending = false
		}
		try ask()
		XCTAssertNotNil(helper)
		XCTAssertEqual(guests, 1); XCTAssertEqual(prompts, 0)
		XCTAssertEqual(try desk.poll(), "unavailable")
	}

	/// Nothing ends it, not even the system's last word: the launcher waits two seconds for that, then says that it is still there.
	func testAHelperNothingEndsIsWaitedForSomeTimeOnly() throws {
		try desk.fixture.writeHelper("exec sleep 60")
		var helper: pid_t?, ending = false, late = false, asked = Set<Int>()
		answer = { question in
			guard question.call == .signal, !ending else { return .goOn }
			if question.words[1] == Int(SIGCONT) { helper = pid_t(question.words[0]); return .goOn }
			asked.insert(question.words[1])
			return .give(0)
		}
		time = { [unowned self] in if helper != nil, !late { late = true; desk.fixture.wait(seconds: 3) } }
		let began = ProcessInfo.processInfo.systemUptime
		try ask()
		let lasted = ProcessInfo.processInfo.systemUptime - began, child = try XCTUnwrap(helper)
		ending = true
		defer { Darwin.kill(child, SIGKILL); var status: Int32 = 0; waitpid(child, &status, 0) }
		XCTAssertGreaterThanOrEqual(lasted, 2); XCTAssertLessThan(lasted, 10)
		XCTAssertEqual(asked, [Int(SIGTERM), Int(SIGKILL)])
		XCTAssertEqual(prompts, 0)
		XCTAssertEqual(try desk.poll(), "cleanupPending")
		XCTAssertFalse(desk.retire())
	}
}
#endif
