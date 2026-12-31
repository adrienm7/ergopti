// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedProgramGuardianSystemAnswerTests.swift

// ==============================================================================
// MODULE: Owned Program Guardian System Answer Tests
// DESCRIPTION:
// The guardian of a child program when the system refuses it something, and the
// configuration it reads when that file changes meanwhile.
// ==============================================================================

#if os(Linux)
import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedProgramGuardianSystemAnswerTests: XCTestCase {
	private var folder: URL!
	private let exit70: Int32 = 70

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("guarded " + UUID().uuidString).resolvingSymlinksInPath()
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		try Data("config".utf8).write(to: folder.appendingPathComponent("config"))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func request(_ script: String = "exit 0", filler: Int = 0) throws -> String {
		let hash = SHA256.hash(data: Data("config".utf8)).map { String(format: "%02x", $0) }.joined()
		let fields: [String: Any] = ["version": 1, "executable": "/bin/sh", "arguments": ["-c", script + String(repeating: " ", count: filler), folder.path],
			"source_path": path("config"), "source_sha256": hash]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
	}

	// ===================================
	// ===== 1.1) Its configuration =====
	// ===================================

	/// What was read is the file that is still there: any trace of a change refuses it.
	func testAConfigurationTouchedWhileItIsReadIsRefused() throws {
		let request = try XCTUnwrap(OwnedProgramRequest.parse(Data(try request().dropLast().utf8)))
		func isAdmitted(_ prepare: (SystemAnswer) -> Void = { _ in }) -> Bool {
			SystemAnswer.during(prepare) { _ in ownedProgramSourceAdmitted(request) { false } }
		}
		XCTAssertTrue(isAdmitted())
		let changes: [(String, (inout stat) -> Void)] = [("disk", { $0.st_dev += 1 }), ("file", { $0.st_ino += 1 }), ("size", { $0.st_size += 1 }),
			("written", { $0.st_mtim.tv_sec += 1 }), ("written by less than a second", { $0.st_mtim.tv_nsec ^= 1 }),
			("changed", { $0.st_ctim.tv_sec += 1 }), ("changed by less than a second", { $0.st_ctim.tv_nsec ^= 1 })]
		for (index, (name, change)) in changes.enumerated() {
			XCTAssertFalse(isAdmitted { answers in
				answers.give(.fstat, at: 2...2, .status(change))
				if index < 2 { answers.give(.stat, .status(change)) }
			}, name)
			if index < 2 { XCTAssertFalse(isAdmitted { $0.give(.stat, .status(change)) }, "another \(name) under its name") }
		}
		XCTAssertTrue(isAdmitted { $0.give(.read, at: 1...1, .error(EINTR)) })
		var sizes: [Int] = []
		XCTAssertTrue(isAdmitted { $0.give(.read, .before { sizes.append($0.size) }) })
		XCTAssertEqual(sizes, [6, 1])
	}

	// =====================================================
	// ===== 1.2) A guardian the system does not help =====
	// =====================================================

	/// Runs the guardian here, its session said to be its own, and gives its words, its status and its answers.
	private func guardian(_ words: String, hangsUp: Bool = false, react: @escaping (String) -> String? = { _ in nil },
		prepare: @escaping (SystemAnswer) -> Void = { _ in }) -> (said: [String], exit: Int32, answers: SystemAnswer?) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
		for end in ends { XCTAssertEqual(fcntl(end, F_SETFD, FD_CLOEXEC), 0) }
		_ = words.withCString { Darwin.write(ends[0], $0, strlen($0)) }
		if hangsUp { _ = Darwin.shutdown(ends[0], Int32(SHUT_WR)) }
		let said = ManagedLocked<Data>(Data())
		let done = DispatchSemaphore(value: 0), mine = ends[0]
		Thread.detachNewThread {
			var bytes = [UInt8](repeating: 0, count: 4096)
			while case let count = Darwin.read(mine, &bytes, bytes.count), count > 0 {
				said.change { $0.append(contentsOf: bytes.prefix(count)) }
				if let answer = react(String(decoding: said.value, as: UTF8.self)) { _ = answer.withCString { Darwin.write(mine, $0, strlen($0)) } }
			}
			done.signal()
		}
		var used: SystemAnswer?
		let former = fcntl(3, F_DUPFD_CLOEXEC, 10)
		XCTAssertEqual(dup2(ends[1], 3), 3)
		XCTAssertEqual(fcntl(3, F_SETFD, FD_CLOEXEC), 0)
		let status = SystemAnswer.during({ answers in
			answers.give(.setsid, .value(Int(getpid())))
			prepare(answers)
			answers.give(.getsid, .value(Int(getpid())))
		}) { answers -> Int32 in
			used = answers
			return OwnedProgramWorker.run(arguments: ["/bin/sh", "--owned-program-guardian"])
		}
		HeldDescriptor.replace(3, by: former)
		Darwin.close(ends[1])
		done.wait()
		Darwin.close(ends[0])
		return (String(decoding: said.value, as: UTF8.self).split(separator: "\n").map(String.init), status, used)
	}
	private func activated(_ said: String) -> String? { said.hasSuffix("V1 HELD\n") ? "ACTIVATE\n" : nil }

	/// The control of what follows: a whole life of a program, seen from inside.
	func testAGuardianRunHereDoesItsWork() throws {
		let result = guardian(try request("exit 5"), react: activated)
		XCTAssertEqual(result.said, ["V1 HELD", "V1 ACTIVE", "V1 RETIRED 5"])
		XCTAssertEqual(result.exit, 0)
	}

	func testAGuardianWithoutItsOwnSessionSaysWhy() throws {
		for (error, told) in [(EPERM, EPERM), (0, EIO), (EBADF, EBADF)] {
			let result = guardian(try request(), prepare: { $0.give(.control, at: 1...1, .error(error)) })
			XCTAssertEqual(result.said, ["V1 REFUSED \(told)"])
			XCTAssertEqual(result.exit, 0)
		}
	}

	func testAGuardianWithoutMemoryForTheTextsSaysSo() throws {
		// One text for the program, three for its arguments: the fifth is the first of its environment.
		for turn in [1, 4, 5] {
			let result = guardian(try request(), prepare: { $0.give(.duplicateText, at: turn...turn, .error(ENOMEM)) })
			XCTAssertEqual(result.said, ["V1 REFUSED \(ENOMEM)"], "\(turn)")
			XCTAssertEqual(result.exit, 0)
		}
	}

	/// A program that could not be started is refused with the reason of the system.
	func testAProgramThatCannotBePreparedIsRefused() throws {
		for (call, error) in [(AnsweredCall.actionsInit, ENOMEM), (.attributesInit, ENOMEM), (.attributesSetMask, EPERM)] {
			let result = guardian(try request(), prepare: { $0.give(call, .error(error)) })
			XCTAssertEqual(result.said, ["V1 REFUSED \(error)"])
			XCTAssertEqual(result.exit, 0)
		}
	}

	/// Once its driver cannot be told anything, a guardian says nothing more and ends its program.
	func testAGuardianThatIsNotHeardFallsSilent() throws {
		let marker = path("ran")
		let result = guardian(try request("sleep 5; touch '\(marker)'"), prepare: { $0.give(.write, .error(EPIPE)) })
		XCTAssertEqual(result.said, [])
		XCTAssertEqual(result.answers?.count(.write), 1, "a side that failed once is not written to again")
		XCTAssertFalse(FileManager.default.fileExists(atPath: marker))
	}

	/// Its monitor refuses to close: the end of the program is then not proven, and not said.
	func testAProgramWhoseOwnerCannotBeGivenBackIsNotSaidRetired() throws {
		let result = guardian(try request("exit 0"), react: activated) { $0.give(.close, when: { $0.place.hasPrefix("anon_inode:") }, .doneButRefused(EIO)) }
		XCTAssertEqual(result.said.last, "V1 ACTIVE")
		XCTAssertEqual(result.exit, exit70)
	}

	/// A program that started in a session that is not the guardian's is never offered, and its end is not a success.
	func testAProgramInAnotherSessionIsNeverHeld() throws {
		let marker = path("ran")
		let result = guardian(try request("touch '\(marker)'"), react: activated) { $0.give(.getsid, when: { $0.number > 0 }, .value(1)) }
		XCTAssertEqual(result.said.filter { !$0.hasPrefix("V1 PENDING ") }, ["V1 RETIRED \(128 + SIGKILL)"], "it is ended before it is offered")
		XCTAssertEqual(result.exit, 0)
		XCTAssertFalse(FileManager.default.fileExists(atPath: marker))
	}

	/// A held program the system does not let go is not said to be active.
	func testAProgramThatCannotBeLetGoIsNotSaidActive() throws {
		let marker = path("ran")
		let result = guardian(try request("touch '\(marker)'"), react: activated) { answers in
			answers.give(.kill, when: { $0.size == Int(SIGCONT) }, .error(EPERM))
			answers.give(.killpg, when: { $0.size == Int(SIGCONT) }, .error(EPERM))
		}
		XCTAssertEqual(result.said.first, "V1 HELD")
		XCTAssertFalse(result.said.contains("V1 ACTIVE"))
		XCTAssertFalse(FileManager.default.fileExists(atPath: marker))
	}

	/// An order that comes while the program could not be looked at does not start it, and nobody is told that it runs.
	func testAnOrderDuringATroubleStartsNothing() throws {
		var isHeld = false, wasBlind = false, isHeard = false
		// Its first word and its trouble may come in one piece.
		var isOrdered = false
		let orders: (String) -> String? = { said in
			if said.hasSuffix("V1 ACTIVE\n") { return "CANCEL\n" }
			defer { isOrdered = true }
			return isOrdered ? nil : "ACTIVATE\n"
		}
		let result = guardian(try request(), react: orders) { answers in
			answers.give(.write, when: { $0.number == 3 }, .before { _ in isHeld = true })
			answers.give(.read, when: { $0.number == 3 && isHeld && !wasBlind }, .error(EAGAIN))
			answers.give(.read, when: { $0.number == 3 && wasBlind }, .after { _, count in if count > 0 { isHeard = true } })
			answers.give(.open, when: { isHeld && !isHeard && $0.text.hasPrefix("/proc/") && $0.text.hasSuffix("/stat") }, .before { _ in wasBlind = true })
			answers.give(.open, when: { isHeld && !isHeard && $0.text.hasPrefix("/proc/") && $0.text.hasSuffix("/stat") }, .error(EACCES))
		}
		XCTAssertTrue(isHeard)
		XCTAssertEqual(result.said, ["V1 HELD", "V1 PENDING \(ESRCH)", "V1 RETIRED \(128 + SIGKILL)"])
	}

	/// While its driver is there, every wait is for its word.
	func testAGuardianWaitsForItsDriver() throws {
		var waits: Set<Int32> = []
		let result = guardian(try request("sleep 0.2"), react: activated) { answers in
			answers.give(.poll, when: { $0.events.count == 1 }, .before { waits.insert($0.events[0].fd) })
		}
		XCTAssertEqual(result.said.last, "V1 RETIRED 0")
		XCTAssertEqual(waits, [3])
	}

	/// A program that is given up but does not end at once is said to be awaited, though nothing fails any more.
	func testAProgramThatIsGivenUpIsSaidToBeAwaited() throws {
		let refusals: [(String, (SystemAnswer) -> Void)] = [
			("not let go", { $0.give(.kill, when: { $0.size == Int(SIGCONT) }, .error(EPERM)) }),
			("in another session", { $0.give(.getsid, when: { $0.number > 0 }, .value(1)) }),
		]
		for (name, refuse) in refusals {
			var program: pid_t = 0, waits = 0
			let result = guardian(try request("exit 0"), react: activated) { answers in
				refuse(answers)
				answers.give(.killpg, when: { $0.size == Int(SIGKILL) }, .before { program = $0.number })
				answers.give(.killpg, at: 1...1, when: { $0.size == Int(SIGKILL) }, .value(0))
				answers.give(.poll, .before { _ in
					waits += program > 0 ? 1 : 0
					if waits == 4 { _ = Darwin.killpg(program, SIGKILL) }
				})
			}
			XCTAssertEqual(result.said.suffix(2), ["V1 PENDING 0", "V1 RETIRED \(128 + SIGKILL)"], name)
		}
	}

	/// Once its driver hung up, it reads and waits for nothing on that side any more.
	func testAnEndIsReadOnce() throws {
		var reads = 0, isOver = false, waits: Set<Int32> = [], former: Set<Int32> = [], program: pid_t = 0, isEnded = false
		let result = guardian(try request("sleep 5"), hangsUp: true, prepare: { answers in
			answers.give(.read, when: { $0.number == 3 && $0.size == 4096 }, .after { _, count in
				reads += 1
				if count == 0 { isOver = true }
			})
			answers.give(.poll, .before { asked in
				guard asked.events.count == 1, let number = asked.events.first?.fd else { return }
				if isOver { waits.insert(number) } else { former.insert(number) }
				// Its end comes only once it is waited for.
				if program > 0 && !isEnded { isEnded = true; _ = Darwin.killpg(program, SIGKILL) }
			})
			answers.give(.killpg, when: { $0.size == Int(SIGKILL) }, .before { program = $0.number })
			answers.give(.killpg, at: 1...1, when: { $0.size == Int(SIGKILL) }, .value(0))
		})
		XCTAssertEqual(result.said.last?.hasPrefix("V1 RE"), true)
		XCTAssertEqual(reads, 2, "the request and the end")
		XCTAssertTrue(former.isSubset(of: [3]))
		XCTAssertTrue(waits.isSubset(of: [-1]), "\(waits)")
		XCTAssertFalse(waits.isEmpty)
	}
}
#endif
