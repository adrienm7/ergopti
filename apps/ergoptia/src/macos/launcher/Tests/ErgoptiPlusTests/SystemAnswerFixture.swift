// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SystemAnswerFixture.swift

// ==============================================================================
// MODULE: System Answer Fixture
// DESCRIPTION:
// Gives the launcher, for the time of one test, an answer of the system that no
// setting of a machine can order: a close that fails, no memory for a program's
// arguments, a file of another user, a file replaced between two looks, an hour
// that passes at once.
//
// FEATURES & RATIONALE:
// 1. A function defined in a Linux program stands before the one of the C library,
//    so the shipped code is run as it is, without a seam. On a Mac each library
//    keeps the function it was linked with: these tests are Linux's alone.
// 2. Only calls of the thread that asked are touched, and only while it asks:
//    everything else goes to the C library unchanged (SystemAnswerFunctions.swift).
// ==============================================================================

#if os(Linux)
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// A function of the system whose answer a test can choose.
enum AnsweredCall: String, CaseIterable {
	case actionsInit = "posix_spawn_file_actions_init", actionsDestroy = "posix_spawn_file_actions_destroy"
	case actionsAddDuplicate = "posix_spawn_file_actions_adddup2", actionsAddOpen = "posix_spawn_file_actions_addopen"
	case attributesInit = "posix_spawnattr_init", attributesDestroy = "posix_spawnattr_destroy"
	case attributesSetFlags = "posix_spawnattr_setflags", attributesSetMask = "posix_spawnattr_setsigmask"
	case attributesSetDefaults = "posix_spawnattr_setsigdefault"
	case duplicateText = "strdup", close, fsync, flock, openpty, setsid, sysconf, socketpair, bind, getsockname, socket, connect
	case receive = "recvfrom", send = "sendto"
	case read, write, pread, lseek, ftruncate, fstat, lstat, stat, fstatat, openat, fdopendir, waitpid, poll, mkdir, mkdtemp, unlink, unlinkat
	case rmdir, getsid, parent = "getppid", exit = "_exit", shutdown, kill, killpg, pipe, user = "geteuid", clock = "clock_gettime"
	case fork, trace = "ptrace", sleep = "usleep"
	/// The locks that Foundation takes, and what it reads.
	case lock = "pthread_mutex_lock", foundationRead = "read in Foundation"
	/// Every fcntl, open and setsockopt: the lane's own stand-ins pass them on through the general entry of the kernel.
	case control = "fcntl", open, setsockopt
}

/// What a function was asked about.
struct SystemSubject {
	/// The file, process or clock.
	var number: Int32 = -1
	/// The bytes asked for, the command of a control, the signal, or one for a clock that Foundation read.
	var size = 0
	fileprivate var words: UnsafePointer<CChar>?
	fileprivate var waits: UnsafeRawBufferPointer?
	/// Where a wait writes how a child ended.
	let status: UnsafeMutablePointer<Int32>?
	init(_ number: Int32 = -1, size: Int = 0, text: UnsafeRawPointer? = nil, waits: UnsafeRawBufferPointer? = nil, status: UnsafeMutablePointer<Int32>? = nil) {
		self.number = number; self.size = size; self.waits = waits; self.status = status
		words = text?.assumingMemoryBound(to: CChar.self)
	}

	/// Whom a connection is for.
	var address: sockaddr_in? { words.map { UnsafeRawPointer($0).loadUnaligned(as: sockaddr_in.self) } }
	/// The path or the text.
	var text: String { words.map { String(cString: $0) } ?? "" }
	/// What a poll waits for.
	var events: [pollfd] { waits.map { Array($0.bindMemory(to: pollfd.self)) } ?? [] }
	/// Where the file that is open under this number lies, or what it is.
	var place: String {
		var path = [CChar](repeating: 0, count: 4096)
		return readlink("/proc/self/fd/\(number)", &path, path.count - 1) > 0 ? String(cString: path) : ""
	}
	/// A terminal seen from outside, and from the program that runs in it.
	var isOuterTerminal: Bool { place.hasSuffix("/ptmx") }
	var isInnerTerminal: Bool { place.hasPrefix("/dev/pts/") && !isOuterTerminal }
}

/// The answers one test asks for, and how often each function was called meanwhile.
final class SystemAnswer {
	/// What a call meets instead of the system, or before or after it.
	enum Answer {
		case error(Int32), value(Int)
		/// The system's own answer about a file, changed.
		case status((inout stat) -> Void)
		/// The seconds of a clock, changed.
		case seconds((TimeInterval) -> TimeInterval)
		/// The very time of a clock, changed.
		case instant((inout timespec) -> Void)
		/// Runs just before the call, which then goes to the system.
		case before((SystemSubject) -> Void)
		/// Learns what the system answered.
		case after((SystemSubject, Int) -> Void)
		/// The call is made, then said to have failed: a close gives its number back whatever it answers.
		case doneButRefused(Int32)
	}

	private final class Rule {
		let call: AnsweredCall, turns: ClosedRange<Int>, concerns: (SystemSubject) -> Bool, answer: Answer
		var met = 0
		init(_ call: AnsweredCall, _ turns: ClosedRange<Int>, _ concerns: @escaping (SystemSubject) -> Bool, _ answer: Answer) {
			self.call = call; self.turns = turns; self.concerns = concerns; self.answer = answer
		}
	}
	/// Read at every call of the process, so what it names is never given back (see `kept`).
	private nonisolated(unsafe) static var current: SystemAnswer?
	private nonisolated(unsafe) static var kept: [SystemAnswer] = []

	private let owner = pthread_self()
	private var rules: [Rule] = [], counts: [AnsweredCall: Int] = [:]
	/// The calls whose answers are for every thread: a queue's own work is on none that a test could name.
	private var everywhere: Set<AnsweredCall> = []
	private let turn = DispatchSemaphore(value: 1)
	private var answering: pthread_t?

	/// Answers `call` at the turns of `turns`, counted from one among the calls that `concerns` accepts.
	func give(_ call: AnsweredCall, at turns: ClosedRange<Int> = 1...Int.max, when concerns: @escaping (SystemSubject) -> Bool = { _ in true }, _ answer: Answer) {
		if [.openat, .foundationRead].contains(call) { FoundationCalls.share() }
		rules.append(Rule(call, turns, concerns, answer))
	}
	/// Answers, or only counts, `call` on every thread of this process.
	func watchEveryThread(for call: AnsweredCall) { everywhere.insert(call) }
	func count(_ call: AnsweredCall) -> Int { counts[call] ?? 0 }
	/// Changes the time of the clocks that never go back.
	func pass(_ time: @escaping (TimeInterval) -> TimeInterval) {
		FoundationCalls.share()
		give(.clock, when: { $0.number != 0 }, .seconds(time))
	}

	/// How many times Foundation took a lock during `body`, on this thread.
	static func locks(_ body: () -> Void) -> Int {
		FoundationCalls.share()
		return during { answers in body(); return answers.count(.lock) }
	}

	/// The bytes of memory this process occupies, to see what a role forgot to give back.
	static var memoryInUse: Int {
		// What was given back and kept for later would hide what was not.
		_ = giveBackFreeMemory(0)
		let pages = (try? String(contentsOfFile: "/proc/self/statm", encoding: .utf8))?.split(separator: " ").dropFirst().first
		return (pages.flatMap { Int($0) } ?? 0) * Int(getpagesize())
	}

	/// The least the memory grew over up to three rounds of `times` calls, or the first growth below `limit`: what is
	/// never given back grows in every round, the reserves of the system only now and then.
	static func growth(of times: Int, below limit: Int, _ body: () throws -> Void) rethrows -> Int {
		var least = Int.max
		for _ in 0..<3 where least >= limit {
			let before = memoryInUse
			for _ in 0..<times { try body() }
			least = min(least, memoryInUse - before)
		}
		return least
	}

	/// The signal by which `body` stops its program, or zero, tried in a copy of this one.
	static func signalThatStops(_ body: () -> Void) -> Int32 {
		let child = systemFork()
		if child == 0 { body(); _exit(0) }
		var status: Int32 = 0
		return waitpid(child, &status, 0) == child ? status & 0x7f : 0
	}
	/// Whether `body` stops its program by a signal.
	static func stopsTheProgram(_ body: () -> Void) -> Bool { signalThatStops(body) != 0 }

	/// Runs `body` on this thread with the answers that `prepare` asks for.
	static func during<Value>(_ prepare: (SystemAnswer) -> Void = { _ in }, _ body: (SystemAnswer) throws -> Value) rethrows -> Value {
		precondition(current == nil, "one test asks at a time")
		// What the launcher reads once, at its first use, is read before any answer: the switch of a mutation
		// run is such a file, and a refused read would turn its mutant off.
		_ = OwnedProgramWorker.validReceipt("")
		let answers = SystemAnswer()
		kept.append(answers)
		prepare(answers)
		current = answers
		defer { current = nil }
		return try body(answers)
	}

	/// Ends the answers of a thread that a test leaves where it is, for good.
	static func leave() { current = nil }

	/// The answers of this thread, unless it is this fixture that calls the system.
	private static func asked(_ call: AnsweredCall) -> SystemAnswer? {
		guard let answers = current, answers.answering != pthread_self(),
			pthread_equal(answers.owner, pthread_self()) != 0 || answers.everywhere.contains(call) else { return nil }
		return answers
	}
	private func alone<Value>(_ body: () -> Value) -> Value {
		turn.wait()
		answering = pthread_self()
		defer { answering = nil; turn.signal() }
		return body()
	}
	static func answer(to call: AnsweredCall, _ subject: () -> SystemSubject) -> Answer? {
		guard let answers = asked(call) else { return nil }
		return answers.alone { answers.choose(call, subject) }
	}
	private func choose(_ call: AnsweredCall, _ subject: () -> SystemSubject) -> Answer? {
		counts[call, default: 0] += 1
		guard rules.contains(where: { $0.call == call }) else { return nil }
		let asked = subject()
		var chosen: Answer?
		for rule in rules where rule.call == call && rule.concerns(asked) {
			rule.met += 1
			guard chosen == nil, rule.turns.contains(rule.met) else { continue }
			if case .before(let action) = rule.answer { action(asked) } else { chosen = rule.answer }
		}
		return chosen
	}
	/// Tells a test the system's answer, its own calls left alone.
	static func tell(_ action: (SystemSubject, Int) -> Void, _ subject: SystemSubject, _ result: Int) {
		let error = errno
		current?.alone { action(subject, result) }
		errno = error
	}
}

@_silgen_name("fork") private func systemFork() -> pid_t
@_silgen_name("malloc_trim") private func giveBackFreeMemory(_ kept: Int) -> Int32
#endif
