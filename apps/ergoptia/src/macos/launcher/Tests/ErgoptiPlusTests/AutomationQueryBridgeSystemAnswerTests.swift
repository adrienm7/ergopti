// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/AutomationQueryBridgeSystemAnswerTests.swift

// ==============================================================================
// MODULE: Automation Query Bridge System Answer Tests
// DESCRIPTION:
// The bridge of a Shortcuts question when the system refuses it something: a
// text, a pipe, an end, or a word that only goes out in pieces. Whatever is not
// certain gives no list, and a guardian it no longer owns is never called ended.
// ==============================================================================

#if os(Linux)
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class AutomationQueryBridgeSystemAnswerTests: XCTestCase {
	private typealias Worker = OwnedAutomationQueryWorker
	private typealias Ended = (said: [String], exit: Int32, answers: SystemAnswer?)
	private var folder: URL!, system = OwnedAutomationQueryWorker.BridgeSystem()
	/// The two ends that the bridge keeps: where it hears its guardian, and where it speaks to it.
	private var hears: Int32 = -1, speaks: Int32 = -1
	private let refused: Int32 = 70, unheard: Int32 = 74
	private let data = "Q1 DATA " + Data("{\"nonce\":19,\"operation\":\"discover\",\"version\":1}".utf8).base64EncodedString()
	private var whole: [String] { ["Q1 HELD", data, "Q1 RETIRED 0"] }
	private var none: [String] { ["Q1 HELD", "Q1 RETIRED 0"] }
	private var answer: String { "printf '\(data)\\nQ1 RETIRED 0\\n'" }
	private var good: String { "echo 'Q1 HELD'; read -r word; \(answer)" }

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		folder = try OwnedRuntimeFixtureDirectory.create()
		system = .init()
		system.image = { _ in (current: { true }, matches: { _ in true }) }
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func text(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }
	private func script(_ body: String) throws -> String {
		let program = path("guardian")
		try ("#!/bin/bash\ncd \"$(dirname \"$0\")\"\nperl -e 'use Fcntl; fcntl(STDIN, F_SETFL, 0) or die'\n" + body + "\n")
			.write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		return program
	}
	private func bridge(at program: String, _ words: String = "ACTIVATE\n", operation: String = "discover", hangsUp: Bool = false,
		prepare: @escaping (SystemAnswer) -> Void = { _ in }) -> Ended {
		var used: SystemAnswer?
		(hears, speaks) = (-1, -1)
		let ended = inProcessRole(words, hangsUp: hangsUp) {
			SystemAnswer.during({ answers in
				answers.give(.actionsAddDuplicate, .before { [unowned self] given in
					let kept = self.otherEnd(of: given)
					if given.size == 0 { self.speaks = kept } else { self.hears = kept }
				})
				prepare(answers)
			}) { answers in
				used = answers
				return Worker.runBridge(arguments: [program, "--automation-query-worker", operation, "19"], self.system)
			}
		}
		XCTAssertEqual(waitpid(-1, nil, WNOHANG), -1, "no child is left")
		return (ended.said, ended.exit, used)
	}
	private func bridge(_ body: String, _ words: String = "ACTIVATE\n", operation: String = "discover", hangsUp: Bool = false,
		prepare: @escaping (SystemAnswer) -> Void = { _ in }) throws -> Ended {
		bridge(at: try script(body), words, operation: operation, hangsUp: hangsUp, prepare: prepare)
	}
	/// The end of a pipe that is not the one its guardian was given.
	private func otherEnd(of given: SystemSubject) -> Int32 {
		let place = given.place
		return (3..<min(getdtablesize(), 1024)).first { $0 != given.number && SystemSubject($0).place == place } ?? -1
	}

	// ====================================================
	// ===== 1.1) A guardian that cannot be prepared =====
	// ====================================================

	/// Each refusal before the guardian exists has its reason and leaves nothing open.
	func testWhatCannotBePreparedIsSaidAndGivenBack() throws {
		let program = try script(good)
		XCTAssertEqual(bridge(at: program).said, whole)
		let cases: [(AnsweredCall, Int, Int32)] = [(.actionsInit, 1, ENOMEM), (.attributesInit, 1, ENOMEM), (.attributesSetFlags, 1, EINVAL),
			(.actionsAddDuplicate, 1, EBADF), (.actionsAddDuplicate, 2, EBADF), (.actionsAddOpen, 1, ENOMEM), (.duplicateText, 1, ENOMEM), (.duplicateText, 5, ENOMEM), (.duplicateText, 6, ENOMEM)]
		let files = steadyOpenFileCount()
		for (call, turn, error) in cases {
			let ended = bridge(at: program) { $0.give(call, at: turn...turn, .error(error)) }
			XCTAssertEqual(ended.said, ["Q1 REFUSED \(error)"], "\(call) \(turn)")
			XCTAssertEqual(ended.exit, 0, "\(call) \(turn)")
			assertOpenFiles(comeBackTo: files, "\(call) \(turn)")
		}
		let unsaid = bridge(at: program) { answers in
			answers.give(.actionsInit, .error(ENOMEM))
			answers.give(.write, .error(EPIPE))
		}
		XCTAssertEqual(unsaid.exit, unheard)
		assertOpenFiles(comeBackTo: files, "nobody heard it")
	}

	/// No wait of the bridge may block: a file that cannot be set so ends a guardian that never ran.
	func testAWaitThatWouldBlockIsRefused() throws {
		let program = try script("touch ran; " + good)
		let asked = try XCTUnwrap(bridge(at: program).answers).count(.control)
		XCTAssertEqual(unlink(path("ran")), 0)
		for turn in 1...asked {
			let ended = bridge(at: program) { $0.give(.control, at: turn...turn, .error(EIO)) }
			XCTAssertEqual(ended.said.count, 1, "\(turn): \(ended.said)")
			XCTAssertEqual(ended.said.first?.hasPrefix("Q1 REFUSED "), true, "\(turn): \(ended.said)")
			XCTAssertNil(text("ran"), "\(turn)")
		}
	}

	func testAnEndThatCannotBeSetOnceItsGuardianIsHeldIsRefused() throws {
		var isStarted = false
		let ended = try bridge("touch ran; " + good) { answers in
			answers.give(.fork, .before { _ in isStarted = true })
			answers.give(.control, when: { isStarted && $0.number == self.speaks }, .error(EIO))
		}
		XCTAssertEqual(ended.said, ["Q1 REFUSED \(ESTALE)"])
		XCTAssertNil(text("ran"))
	}

	/// Neither the caller nor the guardian is read again once it ended.
	func testAnEndIsReadOnce() throws {
		var ends: [Int32: Int] = [:]
		let ended = try bridge("echo 'Q1 HELD'; read -r word; \(answer); exec >&-; sleep 0.3", hangsUp: true) { answers in
			answers.give(.read, when: { $0.number == STDIN_FILENO || $0.number == self.hears }, .after { asked, count in if count == 0 { ends[asked.number, default: 0] += 1 } })
		}
		XCTAssertEqual(ended.said.last, "Q1 RETIRED 0")
		XCTAssertEqual(ends.values.sorted(), [1, 1])
	}

	func testAGuardianThatIsNotLetGoIsRefusedEvenWithoutAnError() throws {
		system.guardian.signal = { child, number in
			if number == SIGKILL { return Darwin.kill(child, number) }
			errno = 0
			return -1
		}
		XCTAssertEqual(try bridge(good).said, ["Q1 REFUSED \(EIO)"])
	}

	func testWhatPreparesTheStartIsGivenBack() throws {
		let answers = try XCTUnwrap(bridge(good).answers)
		XCTAssertEqual(answers.count(.actionsDestroy), 1)
		XCTAssertEqual(answers.count(.attributesDestroy), 1)
		setenv("ERGOPTI_TEST_LONG", String(repeating: "x", count: 100_000), 1)
		defer { unsetenv("ERGOPTI_TEST_LONG") }
		// The first text of the environment is refused, or none: the guardian is then not one that may run.
		system.guardian.signal = { child, number in number == SIGKILL ? Darwin.kill(child, number) : -1 }
		// A name longer than any path starts nothing, but is copied like another.
		let own = try XCTUnwrap(LeaseExecutableIdentity.capture(at: "/bin/true"))
		system.guardian.identity = { _ in own }
		for (name, program, times) in [("the names", "/" + String(repeating: "n", count: 200_000), 15), ("the environment", "/bin/true", 15)] {
			func start() { _ = bridge(at: program) }
			for _ in 0..<5 { start() }
			let before = SystemAnswer.memoryInUse
			for _ in 0..<times { start() }
			XCTAssertLessThan(SystemAnswer.memoryInUse - before, 500_000, name)
		}
	}

	// ================================================
	// ===== 1.2) The order passed to its guardian =====
	// ================================================

	/// The order arrives whole, in as many pieces as the pipe takes; the bridge asks for room only while it waits for some.
	func testAnOrderPassesInPieces() throws {
		var sizes: [Int] = [], asked: Set<Int16> = []
		let ended = try bridge("echo 'Q1 HELD'; read -r word; printf '%s' \"$word\" > heard; \(answer)") { answers in
			let isOrder: (SystemSubject) -> Bool = { $0.number == self.speaks }
			answers.give(.write, when: isOrder, .before { sizes.append($0.size); errno = EPIPE })
			for (turn, error) in [(1, EAGAIN), (2, EINTR)] { answers.give(.write, at: turn...turn, when: isOrder, .error(error)) }
			answers.give(.write, at: 3...3, when: isOrder, .value(0))
			answers.give(.write, at: 4...4, when: isOrder, .value(1))
			answers.give(.write, at: 5...5, when: isOrder, .value(3))
			answers.give(.poll, .before { if $0.events.count == 3 { asked.insert($0.events[2].events) } })
		}
		XCTAssertEqual(text("heard"), "VATE", "what was said to be taken is not said again")
		XCTAssertEqual(ended.said, whole)
		XCTAssertEqual(sizes, [9, 9, 9, 9, 8, 5])
		XCTAssertEqual(asked, [0, Int16(POLLOUT)])
	}

	/// A guardian that takes no order any more, whose own words cannot be read: it is told so, and gives no list.
	func testABrokenPipeEndsTheQuestion() throws {
		for error in [EINTR, EAGAIN, EIO] {
			let isLasting = error == EIO, script = isLasting ? "echo 'Q1 HELD'; cat > /dev/null; touch told; \(answer)" : good
			for call in isLasting ? [AnsweredCall.write, .read] : [.read] {
				unlink(path("told"))
				var waits: [Int32] = []
				let ended = try bridge(script) { answers in
					answers.give(call, at: 1...1, when: { $0.number == (call == .write ? self.speaks : self.hears) }, .error(error))
					answers.give(.poll, .before { waits.append($0.events[0].fd) })
				}
				XCTAssertEqual(ended.exit, isLasting && call == .read ? refused : 0, "\(call) \(error)")
				XCTAssertEqual(ended.said, isLasting ? (call == .read ? ["Q1 HELD"] : none) : whole, "\(call) \(error)")
				XCTAssertEqual(text("told") != nil, isLasting, "\(call) \(error)")
				XCTAssertEqual(waits.last, isLasting ? -1 : STDIN_FILENO, "\(call) \(error): its caller is not listened to after a failure")
			}
		}
	}

	func testAnInterruptedReadOfTheCallerIsNoEnd() throws {
		let ended = try bridge(good) { $0.give(.read, at: 1...1, when: { $0.number == STDIN_FILENO }, .error(EINTR)) }
		XCTAssertEqual(ended.said, whole)
	}

	/// It waits for what is still open, and reads nothing that ended.
	func testItWaitsForWhatIsStillOpen() throws {
		var waits: Set<[Int32]> = [], pauses: Set<Int> = [], sizes: Set<Int> = [], after: [Int32: Int] = [:], strays = 0
		let ended = try bridge("echo 'Q1 HELD'; read -r word; sleep 0.1; \(answer); exec >&-; sleep 0.2", hangsUp: true) { answers in
			answers.give(.poll, .before { waits.insert($0.events.flatMap { [$0.fd, Int32($0.events)] }); pauses.insert($0.size) })
			answers.give(.read, when: { $0.size > 4 && $0.place.hasPrefix("pipe:") }, .before { subject in
				sizes.insert(subject.size)
				if let count = after[subject.number] { after[subject.number] = count + 1 }
			})
			answers.give(.read, when: { $0.size > 4 && $0.place.hasPrefix("pipe:") }, .after { subject, count in if count == 0 { after[subject.number] = 0 } })
			answers.give(.write, .before { if $0.number < 0 || $0.size == 0 { strays += 1 } })
			answers.give(.close, .before { if $0.number < 0 { strays += 1 } })
		}
		XCTAssertEqual(ended.said, none, "its caller left")
		let input = Int32(POLLIN)
		XCTAssertEqual(waits, [[STDIN_FILENO, input, hears, input, speaks, 0], [-1, input, hears, input, -1, 0], [-1, input, -1, input, -1, 0]])
		XCTAssertEqual(pauses, [20])
		XCTAssertEqual(sizes, [64, 4096])
		XCTAssertEqual(after, [STDIN_FILENO: 0, hears: 0], "what ended is not read again")
		XCTAssertEqual(strays, 0, "nothing is written nowhere, or closed twice")
	}

	/// The guardian says no more while the order still waits: there is nobody left to give it to.
	func testAnOrderForAGuardianThatLeftIsDropped() throws {
		var waits: Set<[Int32]> = [], strays = 0
		let ended = try bridge("echo 'Q1 HELD'; \(answer); exec >&-; sleep 0.2") { answers in
			answers.give(.write, when: { $0.number == self.speaks }, .error(EAGAIN))
			answers.give(.write, .before { if $0.number < 0 { strays += 1 } })
			answers.give(.poll, .before { waits.insert([$0.events[0].fd, $0.events[1].fd]) })
		}
		XCTAssertEqual(ended.said, none, "it was not ordered")
		XCTAssertEqual(waits, [[STDIN_FILENO, hears], [STDIN_FILENO, -1]])
		XCTAssertEqual(strays, 0)
	}

	// ==============================================
	// ===== 1.3) What the guardian may answer =====
	// ==============================================

	/// Ninety thousand bytes are heard to the last; one more ends the question at once.
	func testAnAnswerHasItsBound() throws {
		system.guardian.pause = { _ in false }
		for (extra, isRefused) in [(0, false), (1, true)] {
			unlink(path("told"))
			let script = "echo 'Q1 HELD'; read -r word; head -c \(90_000 - 8 + extra) /dev/zero | tr '\\0' x; if read -r -t 1 word; then :; elif [ $? -le 128 ]; then touch told; fi"
			let ended = try bridge(script)
			XCTAssertEqual(ended.said, ["Q1 HELD"], "\(extra)")
			XCTAssertEqual(ended.exit, refused, "\(extra)")
			XCTAssertEqual(text("told") != nil, isRefused, "\(extra)")
		}
	}

	/// What a guardian says of its start is passed on, or the question fails.
	func testTheFactsOfAStartArePassedOnOrItFails() throws {
		let fact = "Q1 SETUP getsid 1 1 1 1 1 0 0 1 1 1 1", script = "echo '\(fact)'; echo 'Q1 REFUSED 1'"
		XCTAssertEqual(try bridge(script, operation: "fixture").said, [fact, "Q1 REFUSED 1"])
		let unsaid = try bridge(script, operation: "fixture") { $0.give(.write, when: { $0.number == STDOUT_FILENO }, .error(EPIPE)) }
		XCTAssertEqual(unsaid.exit, unheard)
	}

	/// A list that comes at the very end of the twenty seconds is late.
	func testAListAtTheInstantOfTheEndIsLate() throws {
		for (seconds, said) in [(19.99, whole), (20.0, none)] {
			var hour = 1_000.0
			system.now = { hour }
			system.image = { _ in (current: { hour = 1_000 + seconds; return true }, matches: { _ in true }) }
			XCTAssertEqual(try bridge(good).said, said, "\(seconds)")
		}
	}

	/// The system does not say that the pipe of the orders was closed: nothing is said of an end.
	func testAPipeThatIsNotSurelyClosedIsNoEnd() throws {
		system.guardian.pause = { _ in false }
		let ended = try bridge(good) { $0.give(.close, when: { $0.number == self.speaks }, .doneButRefused(EIO)) }
		XCTAssertEqual(ended.said, ["Q1 HELD"])
		XCTAssertEqual(ended.exit, refused)
	}

	/// What comes after the last word counts too: beyond the limit, that word is no longer believed.
	func testTooMuchAfterTheLastWordIsRefused() throws {
		let packet = "{\"nonce\":19,\"operation\":\"discover\",\"version\":1}"
		let long = "Q1 DATA " + Data((packet + String(repeating: " ", count: 65_000)).utf8).base64EncodedString()
		try (long + "\nQ1 RETIRED 0\n").write(toFile: path("words"), atomically: true, encoding: .utf8)
		func after(_ count: Int) throws -> Ended {
			try bridge("echo 'Q1 HELD'; read -r word; cat words; sleep 0.3; head -c \(count) /dev/zero | tr '\\0' x")
		}
		XCTAssertEqual(try after(0).said, ["Q1 HELD", long, "Q1 RETIRED 0"])
		let ended = try after(4000)
		XCTAssertEqual(ended.said, ["Q1 HELD"])
		XCTAssertEqual(ended.exit, refused)
	}

	// ================================================
	// ===== 1.4) A guardian it no longer owns =====
	// ================================================

	/// The signal that stops `body` in a copy of this program: the clock's when it waits, the processor's when it does not.
	private func signalThatStops(_ body: () -> Void) -> Int32 {
		SystemAnswer.signalThatStops {
			_ = signal(SIGALRM, SIG_DFL); _ = signal(SIGPROF, SIG_DFL)
			var second = itimerval(it_interval: timeval(), it_value: timeval(tv_sec: 2, tv_usec: 0))
			setitimer(__itimer_which_t(ITIMER_REAL.rawValue), &second, nil)
			second.it_value = timeval(tv_sec: 0, tv_usec: 700_000)
			setitimer(__itimer_which_t(ITIMER_PROF.rawValue), &second, nil)
			body()
		}
	}

	/// Someone else took the end of its guardian: the bridge ends the question and never says that it is over.
	func testAGuardianLostToAnotherIsNeverSaidToHaveEnded() throws {
		let program = try script("echo 'Q1 HELD'; read -r word; read -r word || touch told; \(answer)")
		let words = Array("ACTIVATE\n".utf8)
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		defer { ends.forEach { Darwin.close($0) } }
		XCTAssertEqual(Darwin.write(ends[1], words, words.count), words.count)
		let stop = signalThatStops {
			dup2(ends[0], STDIN_FILENO)
			dup2(open("/dev/null", O_WRONLY), STDOUT_FILENO)
			SystemAnswer.during({ $0.give(.waitpid, at: 1...1, when: { $0.size == Int(WNOHANG) }, .error(ECHILD)) }) { _ in
				_ = Worker.runBridge(arguments: [program, "--automation-query-worker", "discover", "19"], self.system)
			}
		}
		XCTAssertEqual(stop, SIGALRM)
		XCTAssertNotNil(text("told"))
		let interrupted = try bridge(good) { $0.give(.waitpid, at: 1...1, when: { $0.size == Int(WNOHANG) }, .error(EINTR)) }
		XCTAssertEqual(interrupted.said, whole)
	}
}
#endif
