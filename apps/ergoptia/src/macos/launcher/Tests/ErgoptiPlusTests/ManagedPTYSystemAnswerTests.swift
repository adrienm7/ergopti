// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYSystemAnswerTests.swift

// ==============================================================================
// MODULE: Managed PTY System Answer Tests
// DESCRIPTION:
// The guardian of an installer, run here, when the system refuses it a terminal,
// memory or a close, or when somebody changes its copy at the worst moment. It
// answers one exact line or fails: an installer never runs on a doubt.
// ==============================================================================

#if os(Linux)
import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYSystemAnswerTests: XCTestCase {
	private typealias Told = (end: String, shown: [String], exit: Int32, answers: SystemAnswer?)
	private var home: URL!, formerHome: String?
	/// When the driver of the last guardian says that it began, a whole second.
	private var started: TimeInterval = 0
	private let control: Int32 = 3, failed: Int32 = 74, noTerminal = "RETIRED 74 74 1 0 -1"
	/// The guardian looks for its installers beside the program that runs, which is this one.
	private let contents = programBundle().bundlePath + "/Contents"
	private var source: String { contents + "/Resources/" + LuaSourceSelection.driverSubpath + "/ai/engine/ensure-mlx-deps.sh" }

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		home = FileManager.default.temporaryDirectory.appendingPathComponent("answered " + UUID().uuidString).resolvingSymlinksInPath()
		for folder in [home.path, (source as NSString).deletingLastPathComponent] {
			try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		}
		formerHome = ProcessInfo.processInfo.environment["HOME"]
		setenv("HOME", home.path, 1)
	}
	override func tearDownWithError() throws {
		if let formerHome { setenv("HOME", formerHome, 1) }
		try FileManager.default.removeItem(at: home)
		try FileManager.default.removeItem(atPath: contents)
	}

	private func isCopy(_ subject: SystemSubject) -> Bool { subject.text.hasSuffix("/ensure-mlx-deps.sh") && subject.text != source }
	/// Closed twice: by who wrote it, then by who lent it.
	private func isHeldCopy(_ subject: SystemSubject) -> Bool { subject.place.hasSuffix("/ensure-mlx-deps.sh") && subject.place != source }
	private var ran: Bool { FileManager.default.fileExists(atPath: home.path + "/ran") }

	/// Runs the guardian in this process, its session said to be its own.
	/// - Parameter prepare: Also given what its driver says into its socket.
	private func guardian(_ script: String = "echo ran > \"$HOME/ran\"\n", milliseconds: Int = 20_000,
						  _ prepare: @escaping (SystemAnswer, @escaping (String) -> Void) -> Void = { _, _ in }) throws -> Told {
		unlink(home.path + "/ran")
		started = ProcessInfo.processInfo.systemUptime.rounded(.down)
		try script.write(toFile: source, atomically: true, encoding: .utf8)
		let hash = SHA256.hash(data: Data(script.utf8)).map { String(format: "%02x", $0) }.joined()
		let fields: [String: Any] = ["version": 1, "source_path": source, "source_sha256": hash, "environment": [["PROJECT_ROOT", home.path]],
			"timeout_ms": milliseconds, "receipt_path": home.path + "/receipt", "nonce": "a"]
		let words = String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n\(started)\n"
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
		XCTAssertEqual(fcntl(ends[0], F_SETFD, FD_CLOEXEC), 0)
		let driver = ends[0], former = fcntl(control, F_DUPFD_CLOEXEC, 10)
		XCTAssertEqual(dup2(ends[1], control), control)
		if ends[1] != control { Darwin.close(ends[1]) }
		func say(_ words: String) { _ = words.withCString { Darwin.write(driver, $0, strlen($0)) } }
		say(words)
		var used: SystemAnswer?
		let result = inProcessRole {
			SystemAnswer.during({ answers in
				prepare(answers, say)
				for call in [AnsweredCall.setsid, .getsid] { answers.give(call, .value(Int(getpid()))) }
			}) { answers in
				used = answers
				return ManagedPTYWorker.run(arguments: ["launcher", "--managed-pty-guardian", String(milliseconds)])
			}
		}
		HeldDescriptor.replace(control, by: former)
		var bytes = [UInt8](repeating: 0, count: 256)
		let count = Darwin.read(driver, &bytes, bytes.count)
		Darwin.close(driver)
		let copies = ManagedPTYSource.root(home: home.path)
		XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: copies)) ?? [], [], "no copy is left")
		return (String(decoding: bytes.prefix(max(0, count)), as: UTF8.self), result.said, result.exit, used)
	}
	private func assertSays(_ line: String, _ told: Told, _ message: String = "", at place: UInt = #line) {
		XCTAssertEqual(told.end, line + "\n", message, line: place)
		XCTAssertEqual(told.exit, 0, message, line: place)
	}
	private func assertFails(_ told: Told, _ message: String = "", at place: UInt = #line) {
		XCTAssertEqual(told.end, "", message, line: place)
		XCTAssertEqual(told.exit, failed, message, line: place)
	}

	/// The control of what follows.
	func testAGuardianRunHereDoesItsWork() throws {
		let told = try guardian("echo ran > \"$HOME/ran\"; echo shown; exit 5\n")
		XCTAssertEqual(told.end.hasPrefix("RETIRED 5 5 1 7 "), true, told.end)
		XCTAssertEqual(told.shown.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }, ["shown"])
		XCTAssertTrue(ran)
	}

	// ==============================================
	// ===== 1.1) Nothing to run an installer in =====
	// ==============================================

	/// Each refusal before the installer exists is said, once everything open was closed for sure, to a driver that hears it.
	func testWithoutATerminalOrMemoryTheInstallerIsToldNotStarted() throws {
		let refusals: [(String, (SystemAnswer) -> Void)] = [
			("no terminal", { $0.give(.openpty, .error(EMFILE)) }),
			("a terminal that would block", { $0.give(.control, when: { $0.isOuterTerminal }, .error(EPERM)) }),
			("no memory for the name of the shell", { $0.give(.duplicateText, when: { $0.text == "/bin/bash" }, .error(ENOMEM)) }),
			("no memory for the environment", { $0.give(.duplicateText, when: { $0.text.hasPrefix("ERGOPTI_BOOTSTRAP_TIMEOUT_MS=") }, .error(ENOMEM)) }),
			("nothing to start it with", { $0.give(.attributesSetMask, .error(EPERM)) }),
		]
		for (name, refuse) in refusals {
			assertSays(noTerminal, try guardian { answers, _ in refuse(answers) }, name)
			assertFails(try guardian { answers, _ in
				refuse(answers)
				answers.give(.close, at: 2...2, when: self.isHeldCopy, .doneButRefused(EIO))
			}, name + ", and its copy not surely closed")
			assertFails(try guardian { answers, _ in
				refuse(answers)
				answers.give(.write, when: { $0.number == self.control }, .error(EPIPE))
			}, name + ", and nobody to tell")
			XCTAssertFalse(ran, name)
		}
	}

	/// Every file of a guardian that gives up is closed again.
	func testATerminalThatIsNotUsedIsClosed() throws {
		_ = try guardian()
		let before = steadyOpenFileCount()
		_ = try guardian { answers, _ in answers.give(.control, when: { $0.isOuterTerminal }, .error(EPERM)) }
		assertOpenFiles(comeBackTo: before, "a terminal that would block")
		_ = try guardian { answers, _ in answers.give(.duplicateText, when: { $0.text == "/bin/bash" }, .error(ENOMEM)) }
		assertOpenFiles(comeBackTo: before, "no memory")
	}

	/// The outer side of a terminal nobody uses must be closed for sure as well.
	func testAnOuterTerminalThatIsNotSurelyClosedIsAFailure() throws {
		for refuse in [{ $0.give(.attributesSetMask, .error(EPERM)) }, { $0.give(.control, when: { $0.isOuterTerminal }, .error(EPERM)) },
					   { $0.give(.duplicateText, when: { $0.text == "/bin/bash" }, .error(ENOMEM)) }] as [(SystemAnswer) -> Void] {
			assertFails(try guardian { answers, _ in
				refuse(answers)
				answers.give(.close, when: { $0.isOuterTerminal }, .doneButRefused(EIO))
			})
		}
	}

	func testARefusedInstallerNobodyHearsOfIsAFailure() throws {
		unsetenv("HOME")
		defer { setenv("HOME", home.path, 1) }
		assertFails(try guardian { answers, _ in answers.give(.write, when: { $0.number == self.control }, .error(EPIPE)) }, "no home")
		setenv("HOME", home.path, 1)
		assertFails(try guardian { answers, _ in
			answers.give(.mkdtemp, .error(EDQUOT))
			answers.give(.write, when: { $0.number == self.control }, .error(EPIPE))
		}, "no copy")
	}

	// ===================================================
	// ===== 1.2) An installer that must not run =====
	// ===================================================

	/// The two files lent to the start are given back for sure, or nothing may run and nothing is said to be over.
	func testALentFileThatIsNotSurelyClosedStopsTheInstaller() throws {
		let inner: (SystemSubject) -> Bool = { $0.isInnerTerminal }
		for (name, turn, isLent) in [("the copy", 2, isHeldCopy), ("the terminal", 1, inner)] {
			assertFails(try guardian { answers, _ in answers.give(.close, at: turn...turn, when: isLent, .doneButRefused(EIO)) }, name)
			XCTAssertFalse(ran, name)
		}
	}

	/// The copy was changed between the start of the shell, held, and its release.
	func testACopyChangedAtTheLastMomentIsRefusedAsASource() throws {
		let changes: [(String, (inout stat) -> Void)] = [
			("another file", { $0.st_ino += 1 }), ("another disk", { $0.st_dev += 1 }), ("another owner", { $0.st_uid += 1 }),
			("another name of it", { $0.st_nlink = 2 }), ("written again", { $0.st_mtim.tv_nsec ^= 1 }),
		]
		for (name, change) in changes {
			// The copy was already looked at once, when it was made.
			let told = try guardian { answers, _ in answers.give(.lstat, at: 2...2, when: self.isCopy, .status(change)) }
			assertSays("RETIRED \(128 + SIGKILL) 64 0 0 -1", told, name)
			XCTAssertFalse(ran, name)
		}
	}

	/// A stop said while the shell is prepared is heard before it is released, not after.
	func testAStopDuringThePreparationKeepsTheInstallerFromRunning() throws {
		let told = try guardian { answers, say in answers.give(.close, when: { $0.isInnerTerminal }, .before { _ in say("CANCEL\n") }) }
		assertSays("RETIRED \(128 + SIGKILL) 130 1 0 -1", told)
		XCTAssertFalse(ran)
	}

	func testAnInstallerTheSystemDoesNotReleaseIsStopped() throws {
		let told = try guardian { answers, _ in answers.give(.kill, when: { $0.size == Int(SIGCONT) }, .error(EPERM)) }
		assertSays("RETIRED \(128 + SIGKILL) 130 1 0 -1", told)
		XCTAssertFalse(ran)
	}

	/// The shell exists, but not where it was asked: it is ended, and its end proven.
	func testAShellOutsideOfItsSessionIsStopped() throws {
		let told = try guardian { answers, _ in
			answers.give(.getsid, when: { $0.number != 0 }, .value(1))
		}
		XCTAssertFalse(ran)
		XCTAssertFalse(told.end.hasPrefix("RETIRED 0"), told.end)
	}

	// ==========================================
	// ===== 1.3) The end of an installer =====
	// ==========================================

	/// An end is proven by every file closed and the whole group collected, or not said.
	func testAnEndThatIsNotProvenIsNotSaid() throws {
		assertFails(try guardian { answers, _ in answers.give(.close, when: { $0.isOuterTerminal }, .doneButRefused(EIO)) }, "the terminal")
		assertFails(try guardian { answers, _ in answers.give(.close, when: { $0.place == "anon_inode:[pidfd]" }, .doneButRefused(EIO)) }, "the watch")
	}

	/// The terminal ends without an error, too.
	func testATerminalThatSimplyEndsIsAnEnd() throws {
		let told = try guardian("exit 3\n") { answers, _ in answers.give(.read, when: { $0.isOuterTerminal }, .value(0)) }
		XCTAssertTrue(told.end.hasPrefix("RETIRED 3 3 1 0 "), told.end)
	}

	/// An error that lasts stops the installer; one that passes does not.
	func testOnlyALastingErrorOfTheTerminalStopsTheInstaller() throws {
		for (error, isLasting) in [(ENXIO, true), (EBADF, true), (EINTR, false), (EAGAIN, false)] {
			let told = try guardian("sleep 0.2; exit 6\n") { answers, _ in answers.give(.read, at: 1...1, when: { $0.isOuterTerminal }, .error(error)) }
			XCTAssertEqual(told.end.split(separator: " ").dropFirst(2).first, isLasting ? "130" : "6", "\(error): \(told.end)")
		}
	}

	/// The driver's side answers with an error: it is gone when that error lasts.
	func testOnlyALastingErrorOfTheDriverStopsTheInstaller() throws {
		for (error, isLasting) in [(EIO, true), (EINTR, false), (EAGAIN, false)] {
			var isReleased = false
			let told = try guardian("sleep 0.2; exit 6\n") { answers, _ in
				answers.give(.kill, when: { $0.size == Int(SIGCONT) }, .before { _ in isReleased = true })
				answers.give(.read, at: 1...1, when: { $0.number == self.control && isReleased }, .error(error))
			}
			XCTAssertEqual(told.end.split(separator: " ").dropFirst(2).first, isLasting ? "130" : "6", "\(error): \(told.end)")
		}
	}

	/// 64 KiB of what the installer shows wait for its reader, to the last byte, and not one more.
	func testWhatWaitsForItsReaderIsBoundedToTheByte() throws {
		var held = 0, most = 0, late = 0
		let limit = Date(timeIntervalSinceNow: 5)
		let told = try guardian("head -c 200000 /dev/zero; exit 2\n") { answers, _ in
			answers.give(.read, when: { $0.isOuterTerminal }, .after { _, count in held += max(0, count); most = max(most, held) })
			// Its reader takes nothing until all the room is used, and for thirty looks more.
			answers.give(.write, when: { asked in
				guard asked.number == STDOUT_FILENO, late < 30, Date() < limit else { return false }
				late += most < 65_536 ? 0 : 1
				return true
			}, .error(EAGAIN))
			answers.give(.write, when: { $0.number == STDOUT_FILENO }, .after { _, count in held -= max(0, count) })
		}
		XCTAssertEqual(most, 65_536)
		XCTAssertTrue(told.end.hasPrefix("RETIRED 2 2 1 200000 "), told.end)
	}

	/// What the guardian waits for: words of its driver, its terminal while it lives, its reader when it has something.
	func testTheGuardianWaitsForWhatMayStillCome() throws {
		var waits: [[Int32]] = [], writes: [Int32] = []
		let told = try guardian("exec > /dev/null 2>&1 < /dev/null; sleep 0.2\n") { answers, _ in
			answers.give(.write, when: { [self.control, STDOUT_FILENO].contains($0.number) }, .before { writes.append($0.number) })
			answers.give(.poll, when: { $0.events.count == 3 }, .before { waits.append($0.events.map(\.fd)) })
		}
		XCTAssertTrue(told.end.hasPrefix("RETIRED 0 0 1 0 "), told.end)
		XCTAssertEqual(waits.last, [control, -1, -1])
		XCTAssertEqual(writes, [control], "nothing is written but the end")
		waits = []
		_ = try guardian("echo shown; sleep 0.2\n") { answers, _ in
			answers.give(.write, at: 1...1, when: { $0.number == STDOUT_FILENO }, .error(EAGAIN))
			answers.give(.poll, when: { $0.events.count == 3 }, .before { waits.append($0.events.map(\.fd)) })
		}
		XCTAssertTrue(waits.contains { $0.last == STDOUT_FILENO }, "a reader is awaited: \(waits)")
	}

	/// For its request it watches one descriptor: a second one would be whatever lies next in memory.
	func testTheGuardianWaitsForItsRequestAlone() throws {
		var watched: Set<Int> = []
		let told = try guardian { answers, _ in
			answers.give(.poll, when: { $0.events.count < 3 && $0.events.first?.fd == self.control }, .before { watched.insert($0.events.count) })
		}
		XCTAssertTrue(told.end.hasPrefix("RETIRED 0 0 1 "), told.end)
		XCTAssertEqual(watched, [1])
	}

	/// The end of the budget, to the thousandth: 20,000 of them are 20 seconds, and the time left is told to the installer.
	func testABudgetEndsWhenItIsOver() throws {
		for (seconds, status) in [(19.99, "6"), (20.0, "124")] {
			var isReleased = false, left: [String] = []
			let told = try guardian("sleep 0.2; exit 6\n") { answers, _ in
				answers.give(.duplicateText, when: { $0.text.hasPrefix("ERGOPTI_BOOTSTRAP_TIMEOUT_MS=") }, .before { left.append($0.text) })
				answers.give(.kill, when: { $0.size == Int(SIGCONT) }, .before { _ in isReleased = true })
				// The clock stands still but for that one step, so that a slow machine changes nothing.
				answers.pass { _ in isReleased ? self.started + seconds : self.started + 4 }
			}
			XCTAssertEqual(told.end.split(separator: " ").dropFirst(2).first.map(String.init), status, "\(seconds): \(told.end)")
			XCTAssertEqual(left, ["ERGOPTI_BOOTSTRAP_TIMEOUT_MS=16000"])
		}
	}

	/// An installer that starts within the last thousandth is told one, never none.
	func testTheLastThousandthIsToldAsOne() throws {
		var left: [String] = []
		_ = try guardian { answers, _ in
			answers.give(.duplicateText, when: { $0.text.hasPrefix("ERGOPTI_BOOTSTRAP_TIMEOUT_MS=") }, .before { left.append($0.text) })
			answers.pass { _ in self.started + 19.9995 }
		}
		XCTAssertEqual(left, ["ERGOPTI_BOOTSTRAP_TIMEOUT_MS=1"])
	}

	/// The time an installer lived, in thousandths of a second: none when none passed, as many as passed otherwise.
	func testTheLifeOfAnInstallerIsMeasuredToTheThousandth() throws {
		for (seconds, told) in [(0.0, "0"), (10.0, "10000")] {
			var began: TimeInterval?, isReleased = false
			let end = try guardian("exit 0\n") { answers, _ in
				answers.give(.waitpid, when: { $0.size == Int(WNOHANG) }, .before { _ in isReleased = true })
				answers.pass { now in
					began = began ?? now.rounded(.up)
					return isReleased ? (began ?? now) + seconds : (began ?? now)
				}
			}.end
			XCTAssertEqual(end, "RETIRED 0 0 1 0 \(told)\n")
		}
	}
}
#endif
