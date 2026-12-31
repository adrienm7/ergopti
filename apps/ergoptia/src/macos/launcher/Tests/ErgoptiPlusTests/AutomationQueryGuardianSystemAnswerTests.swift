// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/AutomationQueryGuardianSystemAnswerTests.swift

// ==============================================================================
// MODULE: Automation Query Guardian System Answer Tests
// DESCRIPTION:
// The guardian of a Shortcuts question when the system refuses it something: a
// pipe, memory for its texts, a word it cannot say or hear. It gives no list, it
// says why, and it keeps nothing open.
// ==============================================================================

#if os(Linux)
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class AutomationQueryGuardianSystemAnswerTests: XCTestCase {
	private typealias Ended = (said: [String], exit: Int32, answers: SystemAnswer?)
	private var folder: URL!
	private let refused: Int32 = 70, unheard: Int32 = 74
	private let answer = "Q1 DATA " + Data("x".utf8).base64EncodedString()
	private var whole: [String] { ["Q1 HELD", answer, "Q1 RETIRED 0"] }

	override func setUpWithError() throws { ignoreBrokenPipesAsARole(); folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func script(_ body: String) throws -> String {
		let program = path("role")
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + body + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		return program
	}

	/// Runs the guardian here, its session said to be its own; `isHeard` false lets nobody hear it.
	private func guardian(at program: String, _ words: String = "ACTIVATE\n", hangsUp: Bool = false, isHeard: Bool = true,
		prepare: @escaping (SystemAnswer) -> Void = { _ in }) -> Ended {
		var used: SystemAnswer?
		let ended = inProcessRole(words, hangsUp: hangsUp) {
			SystemAnswer.during({ answers in
				prepare(answers)
				for call in [AnsweredCall.setsid, .getsid] { answers.give(call, .value(Int(getpid()))) }
				if !isHeard { answers.give(.write, when: { $0.number == STDOUT_FILENO }, .error(EPIPE)) }
			}) { answers in
				used = answers
				return OwnedAutomationQueryWorker.run(arguments: [program, "--automation-query-guardian", "discover", "19"])
			}
		}
		return (ended.said, ended.exit, used)
	}
	private func guardian(_ body: String = "printf x", _ words: String = "ACTIVATE\n", hangsUp: Bool = false,
		prepare: @escaping (SystemAnswer) -> Void = { _ in }) throws -> Ended {
		guardian(at: try script(body), words, hangsUp: hangsUp, prepare: prepare)
	}
	/// Whether this is a read of what the question answers, or of its complaints.
	private func isAnswer(_ subject: SystemSubject) -> Bool { subject.number != STDIN_FILENO && subject.size == 4096 }

	func testAGuardianRunHereDoesItsWork() throws {
		let ended = try guardian()
		XCTAssertEqual(ended.said, whole)
		XCTAssertEqual(ended.exit, 0)
	}

	// ====================================================
	// ===== 1.1) A question that cannot be prepared =====
	// ====================================================

	/// Each refusal has its reason, leaves nothing open, and is a failure when nobody can hear it.
	func testWhatCannotBePreparedIsSaidAndGivenBack() throws {
		let program = try script("printf x")
		_ = guardian(at: program)
		// Two controls for its input, then four for each pipe; four texts for the program, then its environment.
		let pipes = [(AnsweredCall.pipe, 1), (.pipe, 2)] + (3...10).map { (AnsweredCall.control, $0) }
		let others: [(AnsweredCall, Int, Int32, Int32)] = [(.duplicateText, 1, ENOMEM, ESTALE), (.duplicateText, 4, ENOMEM, ESTALE),
			(.duplicateText, 5, ENOMEM, ENOMEM), (.attributesInit, 1, EPERM, EPERM), (.actionsInit, 1, ENOMEM, ENOMEM)]
		let files = steadyOpenFileCount()
		for (call, turn, error, told) in pipes.map({ ($0.0, $0.1, EMFILE, EIO) }) + others {
			for isHeard in [true, false] {
				let ended = guardian(at: program, isHeard: isHeard) { $0.give(call, at: turn...turn, .error(error)) }
				XCTAssertEqual(ended.said, isHeard ? ["Q1 REFUSED \(told)"] : [], "\(call) \(turn)")
				XCTAssertEqual(ended.exit, isHeard ? 0 : unheard, "\(call) \(turn)")
				assertOpenFiles(comeBackTo: files, "\(call) \(turn)")
			}
		}
		XCTAssertEqual(guardian(at: path("absent")).said, ["Q1 REFUSED \(ESTALE)"])
		assertOpenFiles(comeBackTo: files, "no program")
		XCTAssertEqual(guardian(at: program).said, whole)
		assertOpenFiles(comeBackTo: files, "a whole question")
	}

	/// Out of a session of its own, a hang-up of the caller's would end it with its question still running: it does not begin.
	func testAGuardianWithoutASessionOfItsOwnSaysWhy() throws {
		let program = try script("printf x")
		for (error, told) in [(EPERM, EPERM), (EACCES, EACCES), (0, EIO)] {
			func refuse(_ answers: SystemAnswer) {
				answers.give(.getsid, .value(Int(getppid())))
				if error == 0 { answers.give(.setsid, .before { _ in errno = 0 }) }
				answers.give(.setsid, error == 0 ? .value(0) : .error(error))
			}
			let ended = guardian(at: program, prepare: refuse)
			XCTAssertEqual(ended.said, ["Q1 REFUSED \(told)"])
			XCTAssertEqual(ended.exit, 0)
			XCTAssertEqual(guardian(at: program, isHeard: false, prepare: refuse).exit, unheard)
		}
	}

	/// Its texts are given back, started or not: a long name and a long environment would show after many of them.
	func testItsTextsAreGivenBack() throws {
		var deep = folder.path
		while deep.utf8.count < 3700 { deep += "/" + String(repeating: "n", count: 200) }
		try FileManager.default.createDirectory(atPath: deep, withIntermediateDirectories: true)
		let program = deep + "/role"
		XCTAssertEqual(symlink("/bin/true", program), 0)
		func grown(_ times: Int, _ prepare: @escaping (SystemAnswer) -> Void) -> Int {
			for _ in 0..<5 { _ = guardian(at: program, prepare: prepare) }
			let before = SystemAnswer.memoryInUse
			for _ in 0..<times { _ = guardian(at: program, prepare: prepare) }
			return SystemAnswer.memoryInUse - before
		}
		let last = ProcessInfo.processInfo.environment.count + 4
		XCTAssertLessThan(grown(600) { $0.give(.attributesInit, .error(ENOMEM)) }, 1_200_000, "the names")
		XCTAssertLessThan(grown(600) { $0.give(.duplicateText, at: last...last, .error(ENOMEM)) }, 1_200_000, "without an environment")
		setenv("ERGOPTI_TEST_LONG", String(repeating: "x", count: 100_000), 1)
		defer { unsetenv("ERGOPTI_TEST_LONG") }
		XCTAssertLessThan(grown(40) { $0.give(.attributesInit, .error(ENOMEM)) }, 1_500_000, "the environment")
	}

	/// What was prepared but is not in the guardian's own session is never offered.
	func testAQuestionInAnotherSessionIsNotOffered() throws {
		let ended = try guardian { $0.give(.getsid, when: { $0.number > 0 }, .value(1)) }
		XCTAssertFalse(ended.said.contains("Q1 HELD"), "\(ended.said)")
		XCTAssertEqual(ended.said.last, "Q1 RETIRED \(128 + SIGKILL)")
	}

	// =================================
	// ===== 1.2) What is said here =====
	// =================================

	/// A word goes out whole, in as many pieces as the system takes, or the guardian fails.
	func testAWordIsSaidWholeOrNotAtAll() throws {
		func refusal(_ prepare: @escaping (SystemAnswer) -> Void) throws -> Ended {
			try guardian { answers in answers.give(.pipe, .error(EMFILE)); prepare(answers) }
		}
		let word = "Q1 REFUSED \(EIO)", size = word.utf8.count + 1
		var sizes: [Int] = []
		let inPieces = try refusal { answers in
			answers.give(.write, .before { sizes.append($0.size) })
			answers.give(.write, at: 1...1, .value(1))
			answers.give(.write, at: 1...1, when: { $0.size == size - 1 }, .value(2))
		}
		XCTAssertEqual(inPieces.said, [String(word.dropFirst(3))])
		XCTAssertEqual(sizes, [size, size - 1, size - 3])
		XCTAssertEqual(inPieces.exit, 0)
		let interrupted = try refusal { $0.give(.write, at: 1...1, .error(EINTR)) }
		XCTAssertEqual(interrupted.said, [word])
		// Nothing taken is no progress, whatever the last error was.
		let stuck = try refusal { answers in
			answers.give(.write, .before { _ in errno = EINTR })
			answers.give(.write, at: 1...1, .value(0))
		}
		XCTAssertEqual(stuck.said, [])
		XCTAssertEqual(stuck.exit, unheard)
	}

	/// A trouble that passes is told; when nobody can hear it the question ends and its answer is dropped.
	func testATroubleNobodyHearsDropsTheAnswer() throws {
		func troubled(isHeard: Bool) throws -> Ended {
			try guardian { answers in
				answers.give(.waitpid, at: 1...1, when: { $0.size == Int(WNOHANG) }, .error(ECHILD))
				if !isHeard { answers.give(.write, at: 2...2, when: { $0.number == STDOUT_FILENO }, .error(EPIPE)) }
			}
		}
		XCTAssertEqual(try troubled(isHeard: true).said, ["Q1 HELD", "Q1 PENDING \(ECHILD)", answer, "Q1 RETIRED 0"])
		XCTAssertEqual(try troubled(isHeard: false).said, ["Q1 HELD", "Q1 RETIRED 0"])
	}

	// ==================================
	// ===== 1.3) What is heard here =====
	// ==================================

	/// The words of a caller that left, that says too much or that orders after it canceled start nothing.
	func testAQuestionThatIsNotOrderedNeverRuns() throws {
		for (name, words, hangsUp) in [("left", "", true), ("too long", "ACTIVATE\n" + String(repeating: "A", count: 24), false),
			("canceled first", "CANCEL\nACTIVATE\n", false)] {
			var looks = 0, late = 0.0, resumed = 0
			let ended = try guardian("touch ran; printf x", words, hangsUp: hangsUp) { answers in
				FoundationCalls.share()
				answers.give(.read, when: { $0.number == STDIN_FILENO }, .before { _ in errno = EAGAIN })
				answers.give(.poll, .before { _ in looks += 1; if looks == 50 { late = 100 } })
				answers.give(.clock, when: { $0.size == 1 }, .seconds { $0 + late })
				answers.give(.kill, when: { $0.size == Int(SIGCONT) }, .before { _ in resumed += 1 })
			}
			XCTAssertEqual(ended.said.first, "Q1 HELD", name)
			XCTAssertEqual(ended.said.last, "Q1 RETIRED \(128 + SIGKILL)", name)
			XCTAssertEqual(resumed, 0, name)
			XCTAssertLessThan(looks, 50, "\(name): at once, not at the end of its time")
		}
	}

	/// An interruption is no end, of the caller's words or of the answer; any other error is one.
	func testOnlyALastingErrorEndsTheQuestion() throws {
		for error in [EINTR, EAGAIN, EIO] {
			let isLasting = error == EIO
			let input = try guardian { $0.give(.read, at: 1...1, when: { $0.number == STDIN_FILENO }, .error(error)) }
			XCTAssertEqual(input.said.contains(answer), !isLasting, "input \(error)")
			let output = try guardian { $0.give(.read, at: 1...1, when: self.isAnswer, .error(error)) }
			XCTAssertEqual(output.said.contains(answer), !isLasting, "output \(error)")
		}
	}

	/// The system refuses to let the held program go: the guardian says that it waits for its end, once.
	func testAProgramThatIsNotLetGoIsPending() throws {
		let ended = try guardian { answers in
			answers.give(.kill, when: { $0.size == Int(SIGCONT) }, .error(EPERM))
			// The first stop is lost, so that its end is not immediate.
			answers.give(.killpg, at: 1...1, .value(0))
		}
		XCTAssertEqual(ended.said, ["Q1 HELD", "Q1 PENDING 0", "Q1 RETIRED \(128 + SIGKILL)"])
	}

	/// An order that comes while the program could not be looked at does not start it: the question ends there.
	func testAnOrderDuringATroubleEndsTheQuestion() throws {
		var isBlind = false, looks = 0, late = 0.0
		let ended = try guardian { answers in
			FoundationCalls.share()
			answers.give(.read, at: 1...1, when: { $0.number == STDIN_FILENO }, .before { _ in isBlind = true })
			answers.give(.read, at: 1...1, when: { $0.number == STDIN_FILENO }, .error(EAGAIN))
			answers.give(.read, when: { $0.number == STDIN_FILENO }, .after { _, count in if count > 0 { isBlind = false } })
			answers.give(.open, when: { isBlind && $0.text.hasPrefix("/proc/") && $0.text.hasSuffix("/stat") }, .error(EACCES))
			answers.give(.poll, .before { _ in looks += 1; if looks == 50 { late = 100 } })
			answers.give(.clock, when: { $0.size == 1 }, .seconds { $0 + late })
		}
		XCTAssertEqual(ended.said, ["Q1 HELD", "Q1 PENDING \(ESRCH)", "Q1 RETIRED \(128 + SIGKILL)"])
		XCTAssertLessThan(looks, 50, "at once, not at the end of its time")
	}

	/// Its twenty seconds are over at the twentieth, and not later.
	func testItsTimeIsOverAtTheTwentiethSecond() throws {
		for (seconds, isGiven) in [(19.99, true), (20.0, false)] {
			let start = ProcessInfo.processInfo.systemUptime.rounded(.down)
			var isHeld = false
			let ended = try guardian("sleep 0.2; printf x") { answers in
				FoundationCalls.share()
				answers.give(.write, when: { $0.number == STDOUT_FILENO }, .before { _ in isHeld = true })
				answers.give(.clock, when: { $0.size == 1 }, .seconds { _ in isHeld ? start + seconds : start })
			}
			XCTAssertEqual(ended.said.contains(answer), isGiven, "\(seconds): \(ended.said)")
		}
	}

	// =====================================
	// ===== 1.4) The end of a question =====
	// =====================================

	/// A complaint that is only read once the question ended still drops its answer; none leaves it whole.
	func testAComplaintReadAfterTheEndStillCounts() throws {
		for (body, isGiven) in [("printf x", true), ("printf x; printf e >&2", false)] {
			var isOver = false, first: Int32?
			let ended = try guardian(body) { answers in
				answers.give(.waitpid, when: { $0.size == Int(WNOHANG) }, .after { _, result in if result > 0 { isOver = true } })
				answers.give(.read, when: self.isAnswer, .before { if first == nil { first = $0.number } })
				answers.give(.read, when: { self.isAnswer($0) && $0.number != first && !isOver }, .error(EAGAIN))
			}
			XCTAssertEqual(ended.said.contains(answer), isGiven, body)
			XCTAssertEqual(ended.said.last, "Q1 RETIRED 0", body)
		}
	}

	/// The system does not say that its watch was given back: the end is not proven, and not said.
	func testAWatchThatIsNotGivenBackIsNoEnd() throws {
		let ended = try guardian { $0.give(.close, when: { $0.place.hasPrefix("anon_inode:") }, .doneButRefused(EIO)) }
		XCTAssertEqual(ended.said, ["Q1 HELD"])
		XCTAssertEqual(ended.exit, refused)
	}

	/// It waits for the answer alone, a fiftieth of a second at a time, and no longer for one that ended.
	func testItWaitsForTheAnswerUntilItEnded() throws {
		var waits: [[Int32]] = [], sizes: Set<Int> = [], ended: [Int32: Int] = [:], source: Int32?, pauses: Set<Int> = []
		let result = try guardian("printf x; exec >&- 2>&-; sleep 0.2") { answers in
			answers.give(.poll, .before { waits.append($0.events.flatMap { [$0.fd, Int32($0.events)] }); pauses.insert($0.size) })
			answers.give(.read, when: self.isAnswer, .before { if source == nil { source = $0.number } })
			answers.give(.read, when: { $0.size > 4 && $0.place.hasPrefix("pipe:") }, .before { subject in
				sizes.insert(subject.size)
				if let count = ended[subject.number] { ended[subject.number] = count + 1 }
			})
			answers.give(.read, when: { $0.size > 4 && $0.place.hasPrefix("pipe:") }, .after { subject, count in if count == 0 && ended[subject.number] == nil { ended[subject.number] = 0 } })
		}
		XCTAssertEqual(result.said, whole)
		XCTAssertEqual(Set(waits), [[try XCTUnwrap(source), Int32(POLLIN)], [-1, Int32(POLLIN)]])
		XCTAssertEqual(waits.last?.first, -1)
		XCTAssertEqual(pauses, [20])
		XCTAssertEqual(sizes, [64, 4096])
		XCTAssertEqual(ended.values.sorted(), [0, 0], "what ended is not read again")
	}
}
#endif
