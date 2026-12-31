// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedProgramSystemAnswerTests.swift

// ==============================================================================
// MODULE: Owned Program System Answer Tests
// DESCRIPTION:
// The bridge and the guardian of a child program when the system refuses them
// something: what they say, what they give back, and what they never start.
// ==============================================================================

#if os(Linux)
import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedProgramSystemAnswerTests: XCTestCase {
	private let bridgeFlag = "--owned-program-worker", guardianFlag = "--owned-program-guardian"
	private var folder: URL!
	private let exit70: Int32 = 70

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("answers " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		try Data("config".utf8).write(to: folder.appendingPathComponent("config"))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func script(_ body: String) throws -> String {
		let program = path("guardian")
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + body + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		return program
	}
	private func request(_ script: String = "exit 0", filler: Int = 0) throws -> String {
		let hash = SHA256.hash(data: Data("config".utf8)).map { String(format: "%02x", $0) }.joined()
		let fields: [String: Any] = ["version": 1, "executable": "/bin/sh", "arguments": ["-c", script + String(repeating: " ", count: filler), folder.path],
			"source_path": path("config"), "source_sha256": hash]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
	}

	// ================================================
	// ===== 1.1) A bridge that cannot be prepared =====
	// ================================================

	private func bridge(_ program: String, _ words: String = "", hangsUp: Bool = true, limit: Int = 4096,
						_ prepare: @escaping (SystemAnswer) -> Void) -> (said: [String], exit: Int32, answers: SystemAnswer?) {
		var used: SystemAnswer?
		let result = inProcessRole(words, hangsUp: hangsUp) {
			SystemAnswer.during(prepare) { answers in
				used = answers
				return OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: limit)
			}
		}
		return (result.said, result.exit, used)
	}

	/// Whatever is refused before the guardian exists is said with its own error, and nothing stays open.
	func testEachRefusalBeforeTheGuardianIsSaidAndGivenBack() throws {
		let program = try script("printf 'V1 HELD\\n' >&3")
		_ = bridge(program) { _ in }
		let cases: [(AnsweredCall, Int, Int32)] = [
			(.socketpair, 1, EPERM), (.socketpair, 1, EMFILE), (.actionsInit, 1, ENOMEM), (.attributesInit, 1, ENOMEM), (.attributesSetFlags, 1, EINVAL),
			(.actionsAddDuplicate, 1, EBADF), (.actionsAddOpen, 1, ENOMEM), (.actionsAddOpen, 2, ENOMEM), (.actionsAddOpen, 3, ENOMEM),
			(.duplicateText, 1, ENOMEM), (.duplicateText, 2, ENOMEM), (.duplicateText, 3, ENOMEM),
		]
		let before = steadyOpenFileCount()
		for (call, turn, error) in cases {
			let result = bridge(program) { $0.give(call, at: turn...turn, .error(error)) }
			XCTAssertEqual(result.said, ["V1 REFUSED \(error)"], "\(call) \(turn)")
			XCTAssertEqual(result.exit, 0, "\(call) \(turn)")
			assertOpenFiles(comeBackTo: before, "\(call) \(turn)")
		}
	}

	/// The same without memory for the name of the guardian, its word or its environment.
	func testAGuardianWithoutMemoryForItsTextsIsRefused() throws {
		let program = try script("printf 'V1 HELD\\n' >&3")
		_ = bridge(program) { _ in }
		let before = steadyOpenFileCount()
		let texts: [(String, (SystemSubject) -> Bool)] = [("name", { $0.text == program }), ("word", { $0.text == self.guardianFlag }), ("environment", { $0.text.hasPrefix("PATH=") })]
		for (name, isText) in texts {
			let result = bridge(program) { $0.give(.duplicateText, when: isText, .error(ENOMEM)) }
			XCTAssertEqual(result.said, ["V1 REFUSED \(ENOMEM)"], name)
			XCTAssertEqual(result.exit, 0, name)
			assertOpenFiles(comeBackTo: before, name)
			let lost = bridge(program) { answers in
				answers.give(.duplicateText, when: isText, .error(ENOMEM))
				answers.give(.write, .error(EPIPE))
			}
			XCTAssertEqual(lost.exit, 74, name)
		}
	}

	/// The name of the guardian is given back: one longer than any path would show after a few starts.
	func testTheNameOfAGuardianIsGivenBack() throws {
		let name = "/" + String(repeating: "n", count: 200_000), own = try XCTUnwrap(LeaseExecutableIdentity.capture(at: "/bin/true"))
		var system = StoppedGuardianSystem()
		system.identity = { _ in own }
		func start() -> String { inProcessRole { OwnedProgramWorker.runBridge(executable: name, maximumRequestBytes: 4096, system) }.said.joined() }
		for _ in 0..<5 { XCTAssertTrue(start().hasPrefix("V1 REFUSED ")) }
		let before = SystemAnswer.memoryInUse
		for _ in 0..<20 { _ = start() }
		XCTAssertLessThan(SystemAnswer.memoryInUse - before, 1_500_000)
	}

	/// What was made for the start is given back, whether the guardian was started or not.
	func testWhatPreparesTheStartIsGivenBack() throws {
		let program = try script("printf 'V1 REFUSED 1\\n' >&3")
		let started = try XCTUnwrap(bridge(program) { _ in }.answers)
		XCTAssertEqual(started.count(.actionsDestroy), 1)
		XCTAssertEqual(started.count(.attributesDestroy), 1)
		let refused = try XCTUnwrap(bridge(program) { $0.give(.attributesInit, .error(ENOMEM)) }.answers)
		XCTAssertEqual(refused.count(.actionsDestroy), 1)
		XCTAssertEqual(refused.count(.attributesDestroy), 0)
	}

	/// Its texts are given back too: an environment of a hundred thousand bytes would show after a few starts.
	func testTheTextsOfAStartAreGivenBack() throws {
		let program = path("a name " + String(repeating: "n", count: 200))
		try FileManager.default.copyItem(atPath: script("printf 'V1 REFUSED 1\\n' >&3"), toPath: program)
		setenv("ERGOPTI_TEST_LONG", String(repeating: "x", count: 100_000), 1)
		defer { unsetenv("ERGOPTI_TEST_LONG") }
		for _ in 0..<3 { _ = bridge(program) { _ in } }
		let before = SystemAnswer.memoryInUse
		for _ in 0..<20 { _ = bridge(program) { _ in } }
		XCTAssertLessThan(SystemAnswer.memoryInUse - before, 1_000_000)
	}

	/// The two waits that must not block, and all that comes before them: the first refusal is the one that is said.
	func testAControlThatCannotBeSetIsSaidWithItsError() throws {
		let program = try script("printf 'V1 REFUSED 9\\n' >&3")
		let asked = try XCTUnwrap(bridge(program) { _ in }.answers).count(.control)
		for (error, told) in [(EPERM, EPERM), (EBADF, EBADF), (0, EIO)] {
			var said: [Int: [String]] = [:]
			for turn in 1...asked { said[turn] = bridge(program) { $0.give(.control, at: turn...turn, .error(error)) }.said }
			let refused = said.filter { $0.value == ["V1 REFUSED \(told)"] }
			XCTAssertTrue(said.allSatisfy { refused[$0.key] != nil || $0.value == ["V1 REFUSED 9"] }, "\(error): \(said)")
			// Its two sockets, then its own side and its input, each read and changed.
			XCTAssertGreaterThanOrEqual(refused.count, 4, "\(error): \(said)")
		}
	}

	/// A limit nobody can compute with ends the role before anything is read.
	func testALimitThatCannotBeKnownIsRefused() throws {
		for limit in [-1, 0, Int.max] {
			let result = inProcessRole("BAD\n") {
				SystemAnswer.during({ $0.give(.sysconf, .value(limit)) }) { _ in OwnedProgramWorker.run(arguments: ["/bin/sh", bridgeFlag]) }
			}
			XCTAssertEqual(result.said, ["V1 REFUSED \(EOVERFLOW)"], "\(limit)")
			XCTAssertEqual(result.exit, 0)
		}
		let lost = inProcessRole {
			SystemAnswer.during({ $0.give(.sysconf, .value(-1)); $0.give(.write, .error(EPIPE)) }) { _ in
				OwnedProgramWorker.run(arguments: ["/bin/sh", bridgeFlag])
			}
		}
		XCTAssertEqual(lost.exit, 74)
	}

	/// The guardian says it on its own side: its standard output belongs to nobody.
	func testTheGuardianSaysItsLimitToItsBridge() {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
		let former = fcntl(3, F_DUPFD_CLOEXEC, 10)
		XCTAssertEqual(dup2(ends[1], 3), 3)
		let result = inProcessRole {
			SystemAnswer.during({ $0.give(.sysconf, .value(-1)) }) { _ in OwnedProgramWorker.run(arguments: ["/bin/sh", guardianFlag]) }
		}
		HeldDescriptor.replace(3, by: former)
		Darwin.close(ends[1])
		var bytes = [UInt8](repeating: 0, count: 64)
		let count = Darwin.read(ends[0], &bytes, bytes.count)
		Darwin.close(ends[0])
		XCTAssertEqual(String(decoding: bytes.prefix(max(0, count)), as: UTF8.self), "V1 REFUSED \(EOVERFLOW)\n")
		XCTAssertEqual(result.said, [])
		XCTAssertEqual(result.exit, 0)
	}

	// ===================================================
	// ===== 1.2) A bridge whose words do not pass =====
	// ===================================================

	/// A write that was only interrupted, or found no room, is made again; one that is refused ends the talk.
	func testAWriteIsMadeAgainOnlyWhenItMayPass() throws {
		let words = try request()
		for error in [EINTR, EAGAIN, EWOULDBLOCK] {
			let program = try script("cat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
			let result = bridge(program, words) { $0.give(.write, at: 1...1, .error(error)) }
			XCTAssertEqual(result.said, ["V1 REFUSED 1"])
			XCTAssertEqual(try String(contentsOfFile: path("heard"), encoding: .utf8), words, "\(error)")
		}
		// A side that takes nothing for once has not failed, whatever an earlier call left as its error.
		let program = try script("cat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
		_ = bridge(program, words) { answers in
			answers.give(.write, at: 1...1, .before { _ in errno = EIO })
			answers.give(.write, at: 1...1, .value(0))
		}
		XCTAssertEqual(try String(contentsOfFile: path("heard"), encoding: .utf8), words)
		for error in [EPIPE, EIO] {
			let program = try script("cat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
			let result = bridge(program, words, hangsUp: false) { $0.give(.write, at: 1...1, .error(error)) }
			XCTAssertEqual(result.said, ["V1 REFUSED 1"], "its guardian heard the end, not a pause")
			XCTAssertEqual(try String(contentsOfFile: path("heard"), encoding: .utf8), "", "\(error)")
			XCTAssertEqual(result.answers?.count(.shutdown), 1)
		}
	}

	/// The bridge no longer listens to a driver whose words cannot pass.
	func testADriverIsNotReadAfterARefusedWrite() throws {
		let program = try script("sleep 0.8; printf 'V1 REFUSED 1\\n' >&3"), words = try request()
		var reads: [Int] = []
		for refused in [false, true] {
			let result = bridge(program, words, hangsUp: false) { answers in
				if refused { answers.give(.write, at: 1...1, .error(EIO)) }
			}
			reads.append(try XCTUnwrap(result.answers).count(.read))
		}
		XCTAssertLessThan(reads[1], reads[0] * 3 / 4, "one side of two is read")
	}

	/// A guardian's side that cannot be read is told so: it must not wait for an order.
	func testAGuardianThatCannotBeReadIsHungUpOn() throws {
		let program = try script("cat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
		let result = bridge(program, hangsUp: false) { answers in
			answers.give(.read, .error(EIO))
		}
		XCTAssertEqual(result.exit, exit70)
		XCTAssertGreaterThanOrEqual(result.answers?.count(.shutdown) ?? 0, 2)
		// Its driver is still there: only the hang-up lets the guardian end.
		let alone = bridge(program, hangsUp: false) { $0.give(.read, when: { $0.number != STDIN_FILENO }, .error(EIO)) }
		XCTAssertEqual(alone.exit, exit70)
		XCTAssertEqual(alone.answers?.count(.shutdown), 1)
	}

	/// What waits for the guardian is bounded as a whole: the request and the order that follows it.
	func testWhatWaitsForTheGuardianIsBounded() throws {
		let words = try request()
		for room in [0, 1] {
			let program = try script("cat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
			let result = bridge(program, words + "ACTIVATE\n", limit: words.utf8.count + 8 + room) { _ in }
			XCTAssertEqual(result.said, ["V1 REFUSED 1"])
			XCTAssertEqual(try String(contentsOfFile: path("heard"), encoding: .utf8), room == 0 ? "" : words + "ACTIVATE\n", "\(room)")
			if room == 0 { XCTAssertEqual(result.answers?.count(.write), 1, "only its own word goes to the driver") }
		}
	}

	/// The same when the order comes while the whole request still waits: both count, with their two ends of line.
	func testAnOrderCountsWithTheRequestThatWaits() throws {
		let words = try request()
		for room in [0, 1] {
			let hears = room == 0 ? "cat" : "head -c \(words.utf8.count + 9)"
			let program = try script("printf 'V1 HELD\\n' >&3; \(hears) <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
			var hasOrder = false, reads = 0, writes = 0
			let isGuardian: (SystemSubject) -> Bool = { $0.number != STDOUT_FILENO }
			_ = inProcessRole(words, react: { $0 == "V1 HELD\n" ? "ACTIVATE\n" : nil }) {
				SystemAnswer.during({ answers in
					answers.give(.read, when: { $0.number == STDIN_FILENO }, .before { _ in if hasOrder { reads += 1 } })
					answers.give(.read, when: { $0.number == STDIN_FILENO }, .after { _, count in if count == 9 { hasOrder = true } })
					answers.give(.write, when: isGuardian, .before { _ in if hasOrder { writes += 1 } })
					answers.give(.write, when: { isGuardian($0) && !hasOrder }, .error(EAGAIN))
				}) { _ in OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: words.utf8.count + 8 + room) }
			}
			XCTAssertEqual(try String(contentsOfFile: path("heard"), encoding: .utf8), room == 0 ? "" : words + "ACTIVATE\n", "\(room)")
			if room == 0 {
				XCTAssertEqual(reads, 0, "nothing more is read")
				XCTAssertEqual(writes, 0, "what waited is dropped")
			}
		}
	}

	/// An order that comes while the request is half written follows the half that waits, and what is gone no longer counts.
	func testAnOrderFollowsAHalfWrittenRequest() throws {
		let words = try request()
		for half in [1, 5] {
			let left = words.utf8.count - half + 9
			let program = try script("printf 'V1 HELD\\n' >&3; head -c \(left) <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
			var hasOrder = false, isWaiting = false
			_ = inProcessRole(words, react: { $0 == "V1 HELD\n" ? "ACTIVATE\n" : nil }) {
				SystemAnswer.during({ answers in
					answers.give(.read, when: { $0.number == STDIN_FILENO && $0.size == 4096 }, .after { _, count in if count == 9 { hasOrder = true } })
					answers.give(.write, at: 1...1, when: { $0.number != STDOUT_FILENO }, .value(half))
					answers.give(.write, when: { $0.number != STDOUT_FILENO && !hasOrder }, .error(EAGAIN))
					answers.give(.poll, when: { $0.events.count == 2 && !hasOrder && $0.events[1].events & Int16(POLLOUT) != 0 }, .before { _ in isWaiting = true })
				}) { _ in OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: words.utf8.count + 9) }
			}
			XCTAssertTrue(isWaiting, "it waits for room as well")
			XCTAssertEqual(try String(contentsOfFile: path("heard"), encoding: .utf8), words.dropFirst(half) + "ACTIVATE\n", "\(half)")
		}
	}

	/// After a word that is none, or too many words, the driver is not read again and nothing more is sent.
	func testADriverThatSaysNonsenseIsNotReadAgain() throws {
		let words = try request(), long = String(repeating: "z", count: 9000)
		for (name, said, limit, reads) in [("no request", "BAD\n", 4096, 1), ("no order", words + "WRONG\n", 4096, 1), ("too much", words + long, 5000, 2)] {
			let program = try script("cat <&3 > heard; sleep 0.3; printf 'V1 REFUSED 1\\n' >&3")
			var asked = 0
			let result = bridge(program, said, hangsUp: false, limit: limit) { answers in
				answers.give(.read, when: { $0.number == STDIN_FILENO }, .before { _ in asked += 1 })
				answers.give(.write, at: 1...1, when: { $0.number != STDOUT_FILENO }, .error(EAGAIN))
			}
			XCTAssertEqual(result.said, ["V1 REFUSED 1"], name)
			XCTAssertEqual(asked, reads, name)
			if name == "too much" { XCTAssertEqual(result.answers?.count(.write), 2, "what waited is dropped") }
		}
	}

	/// A word of its own that the system takes by pieces is said whole; one it does not take at all is lost, and that is an end.
	func testItsOwnWordIsSaidPieceByPiece() {
		func refused(_ prepare: @escaping (SystemAnswer) -> Void) -> Int32 {
			inProcessRole {
				SystemAnswer.during({ $0.give(.sysconf, .value(-1)); prepare($0) }) { _ in OwnedProgramWorker.run(arguments: ["/bin/sh", bridgeFlag]) }
			}.exit
		}
		var sizes: [Int] = []
		let isWord: (SystemSubject) -> Bool = { $0.number == STDOUT_FILENO }
		XCTAssertEqual(refused { answers in
			answers.give(.write, when: isWord, .before { sizes.append($0.size) })
			answers.give(.write, at: 1...1, when: isWord, .value(1))
		}, 0)
		let whole = "V1 REFUSED \(EOVERFLOW)\n".utf8.count
		XCTAssertEqual(sizes, [whole, whole - 1])
		XCTAssertEqual(refused { $0.give(.write, at: 1...1, when: isWord, .value(0)) }, 74)
	}
}
#endif
