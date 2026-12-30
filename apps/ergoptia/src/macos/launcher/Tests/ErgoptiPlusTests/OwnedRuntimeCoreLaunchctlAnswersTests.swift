// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreLaunchctlAnswersTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Launchctl Answers Tests
// DESCRIPTION:
// launchctl is run by a system that answers as the test says: a call cut short is
// asked again, a call that fails ends the program or never starts it, and what the
// program said is told as it was read. The program itself only exists in the
// answers, so nothing depends on how fast one runs.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreLaunchctlAnswersTests: XCTestCase {
	private typealias Failure = OwnedRuntimeInstallFailure
	private typealias Result = (status: Int32, bytes: Data, timedOut: Bool)

	/// What the system answers of a program that was never really started.
	private final class Imagined {
		/// One answer to a read of what the program says.
		enum Word { case says(Int), fills, saysLate, ends, fails(Int32) }
		/// One answer to the question whether the program has ended.
		enum Look { case runs, ended(Int32), fails(Int32) }
		static let number: pid_t = 4_000_000
		/// Each list is used up in its order; its last answer is given again and again.
		var words: [Word] = [.ends], looks: [Look] = [.ended(0)], lastLooks: [Look] = [.ended(0)], polls: [Int32] = [0]
		var timeout: TimeInterval = 20
		/// The call that fails while the program is made ready.
		var refused: SystemCall?
		/// Which question for the most open files gets no number at all for an answer.
		var narrow = -1
		private(set) var starts = 0, signals: [Int32] = [], reads = 0, looked = 0, polled: [[Int]] = []
		private var reading = -1, limits = 0

		private static func next<Item>(_ list: inout [Item]) -> Item { list.count > 1 ? list.removeFirst() : list[0] }

		func answer(_ call: SystemCall, _ arguments: [Int]) -> SystemCall.Answer {
			switch call {
			case .fcntl:
				if arguments[1] == Int(F_GETFL), refused == .fcntl { return .fails(EBADF) }
				if arguments[1] == Int(F_SETFL) { reading = arguments[0] }
			case .startsAProcess: starts += 1; return .gives(Int(Self.number))
			// Whoever starts a program holds every signal back meanwhile, the one these answers come by too.
			case .holdsSignals: return .gives(0)
			case .handlesASignal: return refused == call ? .fails(EINVAL) : .usual
			case .tellsALimit:
				guard reading >= 0, starts == 0, arguments[3] != 0 else { return .usual }
				defer { limits += 1 }
				guard limits == narrow else { return .usual }
				UnsafeMutablePointer<rlimit>(bitPattern: arguments[3])?.pointee = rlimit(rlim_cur: 0, rlim_max: 0)
				return .gives(0)
			case .read where arguments[0] == reading && starts > 0: return word(arguments)
			case .wait4 where arguments[0] == Int(Self.number): return look(arguments)
			case .poll where arguments[1] > 0:
				polled.append(arguments)
				let error = Self.next(&polls)
				return error == 0 ? .gives(0) : .fails(error)
			case .kill where arguments[0] == Int(Self.number): signals.append(Int32(arguments[1])); return .gives(0)
			default: break
			}
			return .usual
		}
		private func word(_ arguments: [Int]) -> SystemCall.Answer {
			reads += 1
			var count = 0
			switch Self.next(&words) {
			case .says(let some): count = some
			case .fills: count = arguments[2]
			case .saysLate:
				count = 1
				let end = ProcessInfo.processInfo.systemUptime + timeout
				while ProcessInfo.processInfo.systemUptime <= end { usleep(LauncherTimings.testFastPoll.microseconds) }
			case .ends: return .gives(0)
			case .fails(let error): return .fails(error)
			}
			if let buffer = UnsafeMutableRawPointer(bitPattern: arguments[1]) { memset(buffer, 97, count) }
			return .gives(count)
		}
		private func look(_ arguments: [Int]) -> SystemCall.Answer {
			looked += 1
			switch arguments[2] == 0 ? Self.next(&lastLooks) : Self.next(&looks) {
			case .runs: return .gives(0)
			case .fails(let error): return .fails(error)
			case .ended(let status):
				UnsafeMutablePointer<Int32>(bitPattern: arguments[1])?.pointee = status
				return .gives(Int(Self.number))
			}
		}
	}
	/// Runs one imagined program after the other in one room.
	private func imagine(_ body: @escaping (AdministratorRoom, _ run: @escaping (Imagined) -> (result: Result?, refusal: Failure?)) -> Void) throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let path = try OwnedRuntimeFixtureDirectory.create().appendingPathComponent("program").path
			room.check(FileManager.default.createFile(atPath: path, contents: Data()), "the program's file")
			var current: Imagined?
			let calls: [SystemCall] = [.fcntl, .startsAProcess, .handlesASignal, .holdsSignals, .tellsALimit, .read, .wait4, .poll, .kill]
			room.answers(calls) { call, arguments in current?.answer(call, arguments) ?? .usual }
			body(room) { program in
				current = program
				defer { current = nil }
				do { return (try OwnedRuntimeCoreLaunchctl.fixtureChild(path: path, arguments: [], timeout: program.timeout), nil) }
				catch { return (nil, error as? Failure) }
			}
		}
	}

	// ========================================
	// ===== 1.1) Calls that are cut short =====
	// ========================================

	func testACallCutShortIsAskedAgain() throws {
		try imagine { room, run in
			let program = Imagined()
			program.words = [.fails(EINTR), .says(2), .fails(EAGAIN), .says(3), .ends]
			program.looks = [.fails(EINTR), .runs, .ended(3 << 8)]
			program.polls = [EINTR]
			let answer = run(program).result
			room.equal(answer?.bytes.count, 5, "all it said")
			room.equal(answer?.status, 3, "its status")
			room.equal(answer?.timedOut, false, "it ended by itself")
			room.equal(program.signals, [], "nobody ended it")
			room.check(program.polled.allSatisfy { $0[1] == 1 }, "one number is asked about")
			room.check(program.polled.allSatisfy { (0...20).contains($0[2]) }, "a silent program is looked at again within 20 ms")
		}
	}

	func testWhatItSaidLastIsReadAfterItsEnd() throws {
		try imagine { room, run in
			let program = Imagined()
			program.words = [.fails(EAGAIN), .says(5), .ends]
			room.equal(run(program).result?.bytes.count, 5, "said between the reading and the end")
			let silent = Imagined()
			silent.words = [.ends, .fails(EIO)]
			silent.looks = [.runs, .ended(0)]
			room.equal(run(silent).result?.timedOut, false, "what has ended is read no more")
		}
	}

	// ===================================
	// ===== 1.2) Calls that fail =====
	// ===================================

	func testAFailedCallEndsTheProgram() throws {
		try imagine { room, run in
			for (name, words, polls) in [("read", [Imagined.Word.fails(EIO), .ends], [Int32(0)]), ("poll", [.fails(EAGAIN), .ends], [EINVAL, 0])] {
				let program = Imagined()
				program.words = words
				program.polls = polls
				program.looks = [.runs, .ended(6 << 8)]
				let answer = run(program).result
				room.equal(answer?.timedOut, true, name)
				room.equal(answer?.status, 6, name)
				room.equal(program.signals, [SIGTERM], name)
			}
			let lost = Imagined()
			lost.looks = [.fails(ECHILD)]
			room.equal(run(lost).refusal, .cleanupPending, "nobody knows whether it ended")
			room.equal(lost.signals, [], "a number that may be another's gets no signal")
		}
	}

	/// Its end is known when the reading fails: what is missing of its answer is told, never passed over.
	func testAnAnswerThatWasCutIsRefusedThoughTheProgramEndedWell() throws {
		try imagine { room, run in
			let full = Array(repeating: Imagined.Word.fills, count: 32)
			for (name, words) in [("a reading that failed", [Imagined.Word.fails(EIO), .ends]), ("one byte too many", full + [.says(1), .ends])] {
				let program = Imagined()
				program.words = words
				let answer = run(program)
				room.equal(answer.refusal, .source, name)
				room.check(answer.result == nil, "\(name): no answer")
				room.equal(program.signals, [], "\(name): it had ended by itself")
			}
			let whole = Imagined()
			whole.words = full + [.ends]
			room.equal(run(whole).result?.bytes.count, 131_072, "all that is allowed")
		}
	}

	func testAProgramThatCannotBeMadeReadyIsNeverStarted() throws {
		try imagine { room, run in
			for call in [SystemCall.fcntl, .handlesASignal] {
				let program = Imagined()
				program.refused = call
				room.equal(run(program).refusal, .source, "call \(call.number)")
				room.equal(program.starts, 0, "call \(call.number)")
			}
			// Three numbers it gets, each asked about with the one it takes, then four it must not keep.
			var refusals = 0
			while refusals < 20 {
				let program = Imagined()
				program.narrow = refusals
				guard run(program).refusal == .source, program.starts == 0 else { break }
				refusals += 1
			}
			room.equal(refusals, 3 * 2 + 4, "questions about its numbers, all of them heeded")
		}
	}

	/// Even a process without its first three files does not lend one of their numbers to the program's file.
	func testTheProgramsFileTakesTheFirstNumberAboveTheThreeEveryProgramHas() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let path = try OwnedRuntimeFixtureDirectory.create().appendingPathComponent("program").path
			room.check(FileManager.default.createFile(atPath: path, contents: Data()), "the program's file")
			// Kept busy until the program is opened: the folders above take numbers before.
			room.equal(Darwin.dup2(STDIN_FILENO, STDERR_FILENO + 1), STDERR_FILENO + 1, "the number is in use")
			room.answers([.openat]) { _, arguments in
				guard UnsafePointer<CChar>(bitPattern: arguments[1]).map({ String(cString: $0) }) == path else { return .usual }
				Darwin.close(STDIN_FILENO)
				Darwin.close(STDERR_FILENO + 1)
				return .usual
			}
			var held: Int32 = -1
			let refusal = room.refusal {
				try OwnedRuntimeCoreLaunchctl.fixtureChild(path: path, arguments: [], timeout: 1) { _, number in
					held = number
					throw Failure.signature
				}
			}
			room.equal(refusal as? Failure, .signature, "the program is refused here")
			room.equal(held, STDERR_FILENO + 1, "the number of its file")
		}
	}

	// ==================================
	// ===== 1.3) Too much, too late =====
	// ==================================

	func testAnEndlessAnswerIsKeptUpToTheLimit() throws {
		try imagine { room, run in
			let program = Imagined()
			program.words = [.fills]
			program.looks = [.runs, .ended(SIGTERM)]
			let answer = run(program).result
			room.equal(answer?.bytes.count, 131_072, "all that is allowed")
			room.equal(answer?.timedOut, true, "it was ended")
		}
	}

	func testNothingIsReadAfterTheTime() throws {
		try imagine { room, run in
			let program = Imagined()
			program.words = [.saysLate, .says(1), .says(1), .fails(EAGAIN)]
			program.timeout = 0.2
			program.looks = [.runs, .ended(SIGTERM)]
			room.equal(run(program).result?.timedOut, true, "late")
			room.check(program.reads <= 1, "read \(program.reads) times")
		}
	}

	func testAProgramAskedToEndIsWaitedFor() throws {
		try imagine { room, run in
			let program = Imagined()
			program.timeout = 0
			program.looks = [.fails(EINTR), .ended(5 << 8)]
			room.equal(run(program).result?.status, 5, "its status")
			room.equal(program.signals, [SIGTERM], "it was asked once")
			let lost = Imagined()
			lost.timeout = 0
			lost.looks = [.fails(ECHILD)]
			room.equal(run(lost).refusal, .cleanupPending, "nobody knows whether it ended")
			room.equal(lost.signals, [SIGTERM], "a number that may be another's gets no other signal")
		}
	}

	func testAProgramThatStaysIsKilledAndCollected() throws {
		try imagine { room, run in
			let program = Imagined()
			program.timeout = 0
			program.looks = [.runs]
			program.lastLooks = [.fails(EINTR), .ended(7 << 8)]
			let answer = run(program).result
			room.equal(answer?.status, 7, "it had ended by itself just before")
			room.equal(answer?.timedOut, true, "but too late")
			room.equal(program.signals, [SIGTERM, SIGKILL], "asked, then ended")
			// It rests between two looks: a slow computer looks less often, none more.
			let most = 250 / Int(LauncherTimings.ownedRuntimeChildReapPoll.microseconds / 1000) + 4
			room.check(program.looked <= most, "looked at \(program.looked) times")
			let lost = Imagined()
			lost.timeout = 0
			lost.looks = [.runs]
			lost.lastLooks = [.fails(ECHILD), .ended(0)]
			room.equal(run(lost).refusal, .cleanupPending, "nobody knows whether it ended")
		}
	}
}

private extension SystemCall {
	static let handlesASignal = SystemCall(number: 13), holdsSignals = SystemCall(number: 14)
	static let startsAProcess = SystemCall(number: 56), tellsALimit = SystemCall(number: 302)
}
#endif
