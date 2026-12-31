// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageLifeSystemAnswerTests.swift

// ==============================================================================
// MODULE: Suspended Image Life System Answer Tests
// DESCRIPTION:
// The guardian of the local AI engine once its request is admitted, when the system
// refuses it something: an engine it cannot start, release or collect, a caller it
// no longer hears, files that do not close, and words of the engine it cannot keep.
// ==============================================================================

#if os(Linux) && ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageLifeSystemAnswerTests: XCTestCase {
	private var scene: SuspendedImageGuardianScene!
	private let killed = suspendedImageRetired(128 + SIGKILL)

	override func setUpWithError() throws { scene = try SuspendedImageGuardianScene(workerBytes: SuspendedImageGuardianScene.shortWorker) }
	override func tearDownWithError() throws { try scene.remove() }

	private func isMonitor(_ asked: SystemSubject) -> Bool { asked.place.hasPrefix("anon_inode:") }
	/// A look at the engine's end, not the wait of the start.
	private func isLook(_ asked: SystemSubject) -> Bool { asked.size == Int(WNOHANG) }

	// ===============================
	// ===== 1.1) Its engine =====
	// ===============================

	func testAnEngineThatCannotBePreparedIsRefusedWithItsReason() throws {
		for (call, turn, error) in [(AnsweredCall.duplicateText, 1, ENOMEM), (.duplicateText, 3, ENOMEM), (.actionsInit, 1, ENOMEM), (.attributesSetMask, 1, EPERM)] {
			let ended = try scene.inside(prepare: { $0.give(call, at: turn...turn, .error(error)) })
			XCTAssertEqual(ended.said, ["V1 REFUSED \(error)"], "\(call)")
			XCTAssertEqual(ended.exit, 0)
			XCTAssertTrue(ended.isClean, "\(call): \(ended.wrongCloses) \(ended.leftOpen)")
		}
	}

	/// The texts passed to an engine are given back, though it could not start.
	func testTheTextsOfTheStartAreGivenBack() throws {
		// A home named by a long way round, for texts long enough to be missed.
		let step = String(repeating: "n", count: 200)
		XCTAssertEqual(symlink(".", scene.home.path + "/" + step), 0)
		let far = scene.home.path + String(repeating: "/" + step, count: 17)
		for key in ["executable", "session_path", "home", "bootstrap_path"] {
			scene.request[key] = (scene.request[key] as? String)?.replacingOccurrences(of: scene.home.path, with: far)
		}
		func start(_ turn: Int) throws { _ = try scene.inside(prepare: { $0.give(.duplicateText, at: turn...turn, .error(ENOMEM)) }) }
		func start() throws { _ = try scene.inside(prepare: { $0.give(.actionsInit, .error(ENOMEM)) }) }
		XCTAssertEqual(try scene.inside(prepare: { $0.give(.actionsInit, .error(ENOMEM)) }).said, ["V1 REFUSED \(ENOMEM)"])
		for _ in 0..<20 { try start(3) }
		var before = SystemAnswer.memoryInUse
		for _ in 0..<200 { try start(3) }
		XCTAssertLessThan(SystemAnswer.memoryInUse - before, 400_000, "the names")
		scene.request["store_mode"] = "environment"
		scene.request["models_path"] = String(repeating: "m", count: 40_000)
		for _ in 0..<20 { try start() }
		before = SystemAnswer.memoryInUse
		for _ in 0..<30 { try start() }
		XCTAssertLessThan(SystemAnswer.memoryInUse - before, 400_000, "the environment")
	}

	/// The image is looked at once more at the release: another file under the held one is not let go.
	func testAnImageChangedAtTheReleaseIsNotLetGo() throws {
		let engine = scene.engine
		var isReleased = false
		let ended = try scene.inside(react: { said in
			let answer = self.scene.activate(said)
			if answer != nil { isReleased = true }
			return answer
		}) { $0.give(.fstat, when: { $0.place == engine && isReleased }, .status { $0.st_ino += 1 }) }
		XCTAssertTrue(ended.isReady)
		XCTAssertEqual(ended.told, killed)
	}

	/// An engine the system does not let go, or whose release cannot be told, is ended.
	func testAReleaseThatFailsEndsTheEngine() throws {
		let marker = scene.home.path + "/lived"
		try scene.serve("sleep 1; echo x > '\(marker)'; exit 5")
		let ended = try scene.inside(react: scene.activate) { $0.give(.kill, when: { $0.size == Int(SIGCONT) }, .error(EPERM)) }
		XCTAssertTrue(ended.isReady)
		XCTAssertEqual(ended.told, killed)
		XCTAssertFalse(FileManager.default.fileExists(atPath: marker))

		try scene.write("", scene.session); try scene.write("", scene.network)
		let unheard = try scene.inside(react: scene.activate) { $0.give(.write, at: 2...Int.max, when: { $0.number == STDOUT_FILENO }, .error(EPIPE)) }
		XCTAssertEqual(unheard.said.count, 1)
		XCTAssertEqual(unheard.exit, 74)
		XCTAssertFalse(FileManager.default.fileExists(atPath: marker), "nobody knows that it was let go")
	}

	/// Once its caller cannot be told anything, a guardian says nothing more.
	func testAGuardianThatIsNotHeardFallsSilent() throws {
		var words = 0
		let ended = try scene.inside(prepare: { answers in
			answers.give(.write, when: { $0.number == STDOUT_FILENO }, .before { _ in words += 1 })
			answers.give(.write, when: { $0.number == STDOUT_FILENO }, .error(EPIPE))
		})
		XCTAssertEqual(words, 1)
		XCTAssertEqual(ended.exit, 74)
	}

	// ==============================
	// ===== 1.2) Its caller =====
	// ==============================

	/// Runs a guardian whose engine is collected only at the fifth look, and tells what it read and waited for.
	private func watched(_ react: @escaping (String) -> String?) throws -> (end: SuspendedImageGuardianEnd, readsAfter: Int, waitsAfter: [Int32], waitsBefore: [Int32], longest: Int) {
		var isOver = false, readsAfter = 0, waitsAfter: [Int32] = [], waitsBefore: [Int32] = [], longest = 0, taken = -(try scene.line().utf8.count)
		let ended = try scene.inside(react: react) { answers in
			answers.give(.waitpid, at: 1...4, when: self.isLook, .value(0))
			answers.give(.read, when: { $0.number == STDIN_FILENO }, .before { _ in if isOver { readsAfter += 1 } })
			answers.give(.read, when: { $0.number == STDIN_FILENO }, .after { _, count in
				if count > 0 { taken += count }
				if count == 0 || taken > 65_537 { isOver = true }
			})
			answers.give(.poll, .before { asked in
				guard let caller = asked.events.first else { return }
				longest = max(longest, asked.size)
				if isOver { waitsAfter.append(caller.fd) } else { waitsBefore.append(caller.fd) }
			})
		}
		return (ended, readsAfter, waitsAfter, waitsBefore, longest)
	}
	/// A second order ends the engine at once, without reading its worker again first.
	func testASecondOrderIsNotLookedInto() throws {
		try scene.serve("exec sleep 5")
		var isOrdered = false, looks = 0
		let ended = try scene.inside(react: { said in
			if said.hasSuffix("V1 ACTIVE\n") { isOrdered = true; return "ACTIVATE\n" }
			return self.scene.activate(said)
		}, prepare: { answers in answers.give(.lseek, .before { _ in if isOrdered { looks += 1 } }) })
		XCTAssertTrue(isOrdered)
		XCTAssertEqual(ended.told, ["V1 ACTIVE"] + suspendedImageRetired(128 + SIGTERM))
		XCTAssertEqual(looks, 0)
	}
	/// A request comes alone: whatever follows it in the same breath refuses it, at the edge of one read too.
	func testARequestIsTheOnlyLineOfItsBreath() throws {
		let request = try scene.line()
		for size in [4097, 4098] {
			let padded = String(repeating: " ", count: size - request.utf8.count) + request
			let ended = try scene.inside(padded + "CANCEL\n")
			XCTAssertEqual(ended.said, ["V1 REFUSED \(EINVAL)"], "\(size)")
		}
	}
	/// Its caller is waited for while it is there, and neither read nor waited for once it is gone or said too much.
	func testACallerIsHeardUntilItsEnd() throws {
		let flood = String(repeating: "a", count: 90_000)
		for (name, last) in [("gone", ""), ("too much", flood)] {
			let seen = try watched { self.scene.cancel($0) == nil ? nil : last }
			XCTAssertEqual(seen.end.told, killed, name)
			XCTAssertEqual(seen.readsAfter, 0, name)
			XCTAssertGreaterThanOrEqual(seen.waitsAfter.count, 4, name)
			XCTAssertEqual(Set(seen.waitsAfter), [-1], name)
			XCTAssertTrue(Set(seen.waitsBefore).isSubset(of: [STDIN_FILENO]), name)
			XCTAssertLessThanOrEqual(seen.longest, 20, name)
		}
		let long = try watched { said in
			guard self.scene.cancel(said) != nil else { return nil }
			usleep(LauncherTimings.testGuardianSettle.microseconds)
			return "CANCEL\n"
		}
		XCTAssertEqual(Set(long.waitsBefore), [STDIN_FILENO], "it is waited for")
	}
	/// It says once that its engine is not gone yet, and why.
	func testAnEndThatTakesTimeIsSaidOnce() throws {
		let slow = try watched { self.scene.cancel($0) }.end
		// Its end may be seen just before its number is given back, which is asked again.
		XCTAssertTrue(["V1 PENDING 0", "V1 PENDING \(EAGAIN)"].contains(slow.said.dropFirst().first ?? ""), "\(slow.said)")
		XCTAssertEqual(slow.said.dropFirst(2), killed[...])
		// An end that cannot be read is one more reason to end the engine, and to go on looking.
		let troubled = try scene.inside(react: scene.activate) { $0.give(.waitpid, at: 1...1, when: self.isLook, .error(ECHILD)) }
		XCTAssertEqual(troubled.said.dropFirst(), ["V1 ACTIVE", "V1 PENDING \(ECHILD)"] + suspendedImageRetired(5))
		XCTAssertEqual(troubled.exit, 0)
	}

	// ==========================================
	// ===== 1.3) What it cannot give back =====
	// ==========================================

	/// Each file that does not close is said with its reason, and is never closed again.
	func testEachRefusedCloseIsSaid() throws {
		let folder = URL(fileURLWithPath: scene.session).deletingLastPathComponent().path
		let places = [scene.network, scene.worker, scene.engine, scene.session, folder]
		for (error, told) in [(EDQUOT, EDQUOT), (0, EIO)] {
			for refused in places.indices {
				var closes = 0
				let ended = try scene.inside(react: scene.cancel) { answers in
					answers.give(.close, when: { $0.place == places[refused] }, .before { _ in closes += 1 })
					answers.give(.close, when: { $0.place == places[refused] }, .doneButRefused(error))
				}
				let codes = places.indices.map { $0 == refused ? told : 0 }
				XCTAssertEqual(ended.told, ["V1 BOOTSTRAP_CLOSED \(codes[0])", "V1 OUTGOING_CLOSED \(codes[1])", "V1 RETIRED \(128 + SIGKILL) 1 1 0 \(codes[2]) \(codes[3]) \(codes[4])"])
				XCTAssertEqual(ended.exit, 74, places[refused])
				XCTAssertEqual(closes, 1, places[refused])
				XCTAssertTrue(ended.isClean, "\(ended.wrongCloses) \(ended.leftOpen)")
			}
		}
	}
	/// Its engine's end is not proven while the monitor of it does not close: nothing is given back.
	func testAnEngineThatCannotBeGivenBackIsNeverSaidRetired() throws {
		var waits = -1
		let ended = try scene.inside(react: scene.activate, leavesWhen: { waits >= 3 }) { answers in
			answers.give(.close, when: { self.isMonitor($0) }, .before { _ in waits = 0 })
			answers.give(.close, when: self.isMonitor, .doneButRefused(EIO))
			answers.give(.poll, .before { _ in if waits >= 0 { waits += 1 } })
		}
		XCTAssertEqual(ended.said.dropFirst(), ["V1 ACTIVE", "V1 PENDING 0"])
	}

	/// An engine that died before its start, whose log does not close: an order that comes late looks into nothing.
	func testALateOrderIsNotLookedInto() throws {
		scene.request["log_directory"] = scene.logs
		var isOrdered = false, looks = 0, waits = 0
		let isEngine = "V1 IMAGE_READY "
		let ended = try scene.inside(react: { said in
			if said.contains("V1 PENDING ") { return "ACTIVATE\n" }
			if let offer = said.split(separator: "\n").first(where: { $0.hasPrefix(isEngine) }), said.hasSuffix("\n"), let engine = pid_t(offer.split(separator: " ")[2]) {
				try? self.scene.release()
				kill(engine, SIGKILL)
			}
			return nil
		}, leavesWhen: { waits >= 3 }, prepare: { answers in
			answers.give(.close, when: { $0.place == self.scene.logs }, .doneButRefused(EIO))
			answers.give(.fstat, when: { isOrdered && $0.place == self.scene.worker }, .before { _ in looks += 1 })
			answers.give(.read, when: { $0.number == STDIN_FILENO }, .after { _, count in if count == 9 { isOrdered = true } })
			answers.give(.poll, .before { _ in if isOrdered { waits += 1 } })
		})
		XCTAssertEqual(Array(ended.said.dropFirst()), ["V1 PENDING \(EIO)"])
		XCTAssertEqual(looks, 0)
	}

	// ==============================
	// ===== 1.4) Its waits =====
	// ==============================

	/// How often it looked at anything while it had to wait, a fiftieth of a second at most at a time.
	private func looks(_ call: AnsweredCall, hangsUp: Bool = false, react: @escaping (String) -> String? = { _ in nil },
		_ prepare: @escaping (SystemAnswer) -> Void = { _ in }) throws -> (end: SuspendedImageGuardianEnd, count: Int) {
		let ended = try scene.inside(hangsUp: hangsUp, react: react, prepare: prepare)
		return (ended, ended.answers.count(call))
	}
	func testARelayIsWaitedForWithoutBurningTheProcessor() throws {
		try scene.addRelay("sleep 0.5; " + scene.relayLine + "; cat; sleep 0.5")
		let slow = try looks(.waitpid, react: scene.cancel)
		XCTAssertEqual(slow.end.told, ["V1 RELAY 4321 \(scene.token)", "V1 RELAY_CLOSED 0"] + killed)
		XCTAssertLessThan(slow.count, 200)
		XCTAssertLessThan(slow.end.answers.count(.clock), 300)
	}
	/// A refusal waits for the last words of a relay it had started, its caller's end read once.
	func testARefusalWaitsForTheLastWordsWithoutBurningTheProcessor() throws {
		scene.request["log_directory"] = scene.logs
		try scene.addRelay(scene.relayLine + "; cat; (sleep 0.6; echo late >&2) &")
		for hangsUp in [false, true] {
			let unheard = try looks(.read, hangsUp: hangsUp, { $0.give(.write, when: { $0.number == STDOUT_FILENO }, .error(EPIPE)) })
			XCTAssertEqual(unheard.end.said, [])
			XCTAssertLessThan(unheard.count, 2000, "\(hangsUp)")
			XCTAssertLessThan(unheard.end.answers.count(.poll), 2000, "\(hangsUp)")
		}
		XCTAssertEqual(try scene.logged(), ["late", "late"])
	}
	/// Its engine is gone but a helper still holds the log: the wait is one, and the log's pipes are part of it.
	func testTheLastWordsOfTheEngineAreWaitedForWithoutBurningTheProcessor() throws {
		scene.request["log_directory"] = scene.logs
		try scene.serve("(sleep 0.6; echo late) & exit 5")
		var watched: Set<Int> = []
		let late = try looks(.read, react: scene.activate) { answers in
			answers.give(.poll, .before { asked in watched.insert(asked.events.filter { SystemSubject($0.fd).place.hasPrefix("pipe:") && $0.events == Int16(POLLIN) }.count) })
		}
		XCTAssertEqual(late.end.told, ["V1 ACTIVE", "V1 LOGS_CLOSED 0"] + suspendedImageRetired(5))
		XCTAssertLessThan(late.count, 5_000)
		XCTAssertTrue(watched.contains(2), "\(watched)")
		XCTAssertEqual(try scene.logged(), ["late"])
	}
	/// The same when the helper left the engine's group: the engine is retired, and only its log is still awaited.
	func testAHelperThatLeftTheGroupIsAwaitedWithoutBurningTheProcessor() throws {
		scene.request["log_directory"] = scene.logs
		try scene.serve("setsid sh -c 'sleep 0.6; echo later' & sleep 0.2; exit 5")
		let late = try looks(.poll, react: scene.activate)
		XCTAssertEqual(late.end.told.last, suspendedImageRetired(5).last)
		XCTAssertTrue(late.end.said.contains("V1 PENDING \(EIO)"), "\(late.end.said)")
		XCTAssertLessThan(late.end.answers.count(.read), 2_000)
		XCTAssertEqual(try scene.logged(), ["later"])
	}
}

// ============================================
// ============================================
// ======= 2/ The words of the engine =======
// ============================================
// ============================================

final class SuspendedImageLogCaptureSystemAnswerTests: XCTestCase {
	private var folder: URL!

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	func testAPipeThatIsNotMadeOrNotSetIsSaidWithItsReason() {
		for (call, turn) in [(AnsweredCall.pipe, 1), (.control, 1), (.control, 2), (.control, 5), (.control, 6)] {
			for (error, told) in [(EMFILE, EMFILE), (0, EIO)] {
				let value = SystemAnswer.during({ $0.give(call, at: turn...turn, .error(error)) }) { _ in SuspendedImageLogCapture(directory: folder.path) }
				XCTAssertEqual(value.setupError, told, "\(call) \(turn)")
				value.closeWriters()
				if call != .pipe { XCTAssertTrue(value.settleAfterRetirement(), "\(call) \(turn)") }
			}
		}
	}
	func testAReadingThatFailsWithoutAReasonIsAFailure() {
		for (error, told) in [(0, EIO), (EBADF, EBADF)] {
			let value = SuspendedImageLogCapture(directory: folder.path)
			let first = value.readDescriptors[0]
			SystemAnswer.during({ $0.give(.read, when: { $0.number == first }, .error(error)) }) { _ in value.drain() }
			XCTAssertEqual(value.writeError, told)
			value.closeWriters()
			XCTAssertTrue(value.settleAfterRetirement())
		}
	}
	/// A pipe on the first descriptor is closed like any other.
	func testTheFirstDescriptorIsClosedLikeAnyOther() {
		let former = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 200)
		var closed: [Int32] = []
		let value = SystemAnswer.during({ $0.give(.pipe, at: 1...1, .before { _ in Darwin.close(STDIN_FILENO) }) }) { _ in
			SuspendedImageLogCapture(directory: folder.path, closeOperation: { closed.append($0); return Darwin.close($0) })
		}
		let reads = value.readDescriptors
		value.closeWriters()
		let isSettled = value.settleAfterRetirement()
		HeldDescriptor.replace(STDIN_FILENO, by: former)
		XCTAssertTrue(isSettled)
		XCTAssertTrue(reads.contains(STDIN_FILENO), "\(reads)")
		XCTAssertTrue(closed.contains(STDIN_FILENO), "\(closed)")
	}
}
#endif
