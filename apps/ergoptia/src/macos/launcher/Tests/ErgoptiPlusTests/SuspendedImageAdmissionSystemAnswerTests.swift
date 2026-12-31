// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageAdmissionSystemAnswerTests.swift

// ==============================================================================
// MODULE: Suspended Image Admission System Answer Tests
// DESCRIPTION:
// What the guardian of the local AI engine admits: the time it has, read to the
// nanosecond, the outgoing worker it holds and reads, and the files that wait for
// the secrets, when any one of them is not what it was a moment before.
// ==============================================================================

#if os(Linux) && ERGOPTI_GUARDIAN_TEST_SUPPORT
import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageAdmissionSystemAnswerTests: XCTestCase {
	private var scene: SuspendedImageGuardianScene!
	private let refused = "V1 REFUSED "

	override func setUpWithError() throws { scene = try SuspendedImageGuardianScene(workerBytes: SuspendedImageGuardianScene.shortWorker) }
	override func tearDownWithError() throws { try scene.remove() }

	private func assertRefused(_ error: Int32, _ ended: SuspendedImageGuardianEnd, _ name: String = "", line: UInt = #line) {
		XCTAssertEqual(ended.said, [refused + "\(error)"], name, line: line)
		XCTAssertEqual(ended.exit, 0, name, line: line)
		XCTAssertTrue(ended.isClean, "\(name): \(ended.wrongCloses) \(ended.leftOpen)", line: line)
	}
	/// The control of every refusal: with the same answers but one, the engine is offered.
	private func assertOffered(_ ended: SuspendedImageGuardianEnd, _ name: String = "", line: UInt = #line) {
		XCTAssertTrue(ended.isReady, "\(name): \(ended.said)", line: line)
		XCTAssertEqual(ended.told, suspendedImageRetired(128 + SIGKILL), name, line: line)
		XCTAssertEqual(ended.exit, 0, name, line: line)
		XCTAssertTrue(ended.isClean, "\(name): \(ended.wrongCloses) \(ended.leftOpen)", line: line)
	}

	func testAGuardianRunHereDoesItsWork() throws {
		assertOffered(try scene.inside(react: scene.cancel))
		try scene.write("", scene.session); try scene.write("", scene.network)
		let whole = try scene.inside(react: scene.activate)
		XCTAssertEqual(whole.told, ["V1 ACTIVE"] + suspendedImageRetired(5))
		XCTAssertEqual(whole.exit, 0)
		XCTAssertTrue(whole.isClean, "\(whole.wrongCloses) \(whole.leftOpen)")
	}

	// ============================
	// ===== 1.1) Its session =====
	// ============================

	func testAGuardianWithoutItsOwnSessionOrStreamsEndsAtOnce() throws {
		let unusable: Int32 = 70
		for (name, call, turn) in [("session", AnsweredCall.setsid, 1), ("input read", .control, 1), ("input changed", .control, 2), ("output read", .control, 3)] {
			let ended = try scene.inside(prepare: { $0.give(call, at: turn...turn, .error(EPERM)) })
			XCTAssertEqual(ended.exit, unusable, name)
			XCTAssertEqual(ended.said, [], name)
		}
	}

	/// What cannot be read is not set from a guess, and a stream without a single flag is one like any other.
	func testAStreamIsSetFromWhatWasRead() throws {
		let unread = try scene.inside(prepare: { $0.give(.control, when: { $0.size == Int(F_GETFL) }, .error(EIO)) })
		XCTAssertEqual(unread.exit, 70)
		XCTAssertEqual(unread.answers.count(.control), 1, "nothing is set")
		assertOffered(try scene.inside(react: scene.cancel) { $0.give(.control, at: 1...2, when: { $0.size == Int(F_GETFL) }, .value(0)) })
	}

	// =========================
	// ===== 1.2) Its time =====
	// =========================

	/// - Parameter clock: The readings, in order: the start, the look after the request, its admission, that of the
	///   worker, the piece read of it, the end of its reading.
	private func timed(_ clock: ChosenClock, _ prepare: @escaping (SystemAnswer) -> Void = { _ in }) throws -> SuspendedImageGuardianEnd {
		try scene.inside(react: scene.cancel) { answers in clock.serve(answers); prepare(answers) }
	}
	func testAClockThatStandsStillGivesTheWholeTime() throws {
		for moment in [ChosenClock(), ChosenClock(0, 0), ChosenClock(18_446_744_073, 0)] { assertOffered(try timed(moment), "\(moment.time)") }
	}
	func testATimeThatCannotBeIsNotReckonedWith() throws {
		let unusable: Int32 = 70
		XCTAssertEqual(try scene.inside(prepare: { $0.give(.clock, when: { $0.number != 0 }, .error(EINVAL)) }).exit, unusable)
		for moment in [(-1, 0), (1, -1), (18_446_744_074, 0), (18_446_744_073, 999_999_999)] {
			let ended = try timed(ChosenClock(moment.0, moment.1))
			XCTAssertEqual(ended.exit, unusable, "\(moment)")
			XCTAssertEqual(ended.said, [], "\(moment)")
		}
	}
	func testARequestHasThirtySecondsToTheNanosecond() throws {
		assertRefused(ETIMEDOUT, try timed(ChosenClock(1000, 0, [2: (1030, 0)])), "at thirty seconds")
		assertRefused(ETIMEDOUT, try timed(ChosenClock(1000, 0, [2: (999, 0)])), "a clock that went back")
		assertOffered(try timed(ChosenClock(1000, 0, [2: (1029, 999_999_999)])), "just before")
	}
	func testTheAdmissionHasItsTimeToTheNanosecond() throws {
		assertRefused(ETIMEDOUT, try timed(ChosenClock(1000, 0, [3: (1020, 0)])), "at its end")
		assertRefused(ETIMEDOUT, try timed(ChosenClock(1000, 0, [3: (999, 0)])), "a clock that went back")
		assertOffered(try timed(ChosenClock(1000, 0, [3: (1019, 999_999_999)])), "just before")
		for (turn, name) in [(4, "before the worker"), (5, "at each piece of it"), (6, "after it")] {
			assertRefused(ESTALE, try timed(ChosenClock(1000, 0, [turn: (1020, 0)])), name)
			assertRefused(ESTALE, try timed(ChosenClock(1000, 0, [turn: (999, 0)])), name + ", back")
			assertOffered(try timed(ChosenClock(1000, 0, [turn: (1019, 999_999_999)])), name + ", in time")
		}
	}
	func testTheLogAndTheRelayAreAdmittedInTime() throws {
		scene.request["log_directory"] = scene.logs
		assertRefused(ETIMEDOUT, try timed(ChosenClock(1000, 0, [7: (1020, 0)])), "before the log")
		assertRefused(ETIMEDOUT, try timed(ChosenClock(1000, 0, [8: (1020, 0)])), "after the log")
		scene.request["log_directory"] = nil
		try scene.addRelay(scene.relayLine + "; cat")
		assertRefused(ETIMEDOUT, try timed(ChosenClock(1000, 0, [7: (1020, 0)])), "before the relay")
	}
	/// The engine is looked at with what is left of the time, a millisecond begun being a millisecond spent.
	func testTheEngineIsLookedAtWithTheTimeThatIsLeft() throws {
		func looked(at moment: (Int, Int), then later: (Int, Int)? = nil) throws -> SuspendedImageGuardianEnd {
			let clock = ChosenClock()
			return try timed(clock) { answers in
				// The fourth look at a file of secrets is the last thing before the engine.
				answers.give(.fstatat, at: 4...4, .before { _ in
					clock.time = moment
					if let later { clock.readings = [clock.count + 1: moment, clock.count + 2: moment]; clock.time = later }
				})
			}
		}
		assertOffered(try looked(at: (1019, 999_000_000)), "one millisecond is left")
		for (name, moment) in [("less than one", (1019, 999_000_001)), ("none", (1020, 0)), ("a clock that went back", (999, 0))] {
			let ended = try looked(at: moment)
			XCTAssertFalse(ended.isReady, name)
			XCTAssertEqual(ended.told, suspendedImageRetired(128 + SIGKILL), name)
		}
		XCTAssertFalse(try looked(at: (1010, 0), then: (1025, 0)).isReady, "fifteen seconds, where ten were left")
	}
	/// Nobody releases it: it ends when less than a millisecond is left, not after.
	func testAnEngineNeverReleasedEndsWithItsTime() throws {
		let clock = ChosenClock()
		var waits = 0
		let late = DispatchSemaphore(value: 0)
		let ended = try scene.inside(react: { said in
			guard self.scene.cancel(said) != nil else { return nil }
			clock.time = (1019, 999_500_000)
			_ = late.wait(timeout: .now() + 2)
			return ""
		}) { answers in
			clock.serve(answers)
			answers.give(.poll, .before { _ in waits += 1; if waits > 50 { late.signal() } })
		}
		XCTAssertEqual(ended.told, suspendedImageRetired(128 + SIGKILL))
		XCTAssertLessThan(waits, 50)
	}

	// =======================================
	// ===== 1.3) The worker that leaves =====
	// =======================================

	private var isWorker: (SystemSubject) -> Bool { { [path = scene.worker] in $0.place == path } }
	private var namesWorker: (SystemSubject) -> Bool { { [path = scene.worker] in $0.text == path } }
	private func offered(_ prepare: @escaping (SystemAnswer) -> Void) throws -> SuspendedImageGuardianEnd { try scene.inside(react: scene.cancel, prepare: prepare) }

	func testAWorkerThatCannotBeHeldIsRefused() throws {
		assertRefused(EIO, try offered { $0.give(.open, when: self.namesWorker, .error(EACCES)) }, "not opened")
		assertRefused(EIO, try offered { $0.give(.fstat, at: 1...1, when: self.isWorker, .error(EIO)) }, "not looked at")
		// The first descriptor is one like any other: what it is open on is no worker, and it is given back.
		let first = try offered { $0.give(.open, when: self.namesWorker, .value(0)) }
		XCTAssertEqual(first.said, [refused + "\(ESTALE)"])
		XCTAssertEqual(first.wrongCloses, [0])
	}
	/// One trait that no admitted worker has, all others as they should be.
	func testEachTraitOfTheWorkerCounts() throws {
		let traits: [(String, (inout stat) -> Void, (inout stat) -> Void)] = [
			("a folder that is held", { $0.st_mode = S_IFDIR | 0o755 }, { _ in }), ("a link that is named", { _ in }, { $0.st_mode = S_IFLNK | 0o755 }),
			("somebody else's", { $0.st_uid = 12_345 }, { _ in }), ("one that others change", { $0.st_mode |= 0o020 }, { _ in }), ("no program", { $0.st_mode = S_IFREG | 0o644 }, { _ in }),
		]
		for (name, held, named) in traits {
			assertRefused(ESTALE, try offered { answers in
				answers.give(.fstat, when: self.isWorker, .status(held))
				answers.give(.lstat, when: self.namesWorker, .status(named))
			}, name)
		}
		assertOffered(try offered { $0.give(.fstat, when: self.isWorker, .status { $0.st_uid = 0 }) }, "one of the system")
		XCTAssertEqual(chmod(scene.worker, 0o605), 0)
		assertOffered(try offered { _ in }, "one that only others may run")
	}
	/// It is looked at before, between and after: a change seen by one look alone refuses it.
	func testAWorkerReplacedMeanwhileIsRefused() throws {
		for turn in 2...4 {
			assertRefused(ESTALE, try offered { $0.give(.fstat, at: turn...turn, when: self.isWorker, .status { $0.st_ino += 1 }) }, "look \(turn)")
		}
	}
	func testAWorkerIsReadToItsEnd() throws {
		let length = SuspendedImageGuardianScene.shortWorker.count
		func read(_ turn: Int, _ answer: SystemAnswer.Answer, stale: Int32 = 0) throws -> SuspendedImageGuardianEnd {
			try offered { answers in
				answers.give(.read, at: turn...turn, when: self.isWorker, .before { _ in errno = stale })
				answers.give(.read, at: turn...turn, when: self.isWorker, answer)
			}
		}
		assertOffered(try read(1, .error(EINTR)), "an interrupted reading is made again")
		assertRefused(ESTALE, try read(1, .error(EIO)), "one that fails is not")
		assertRefused(ESTALE, try read(1, .value(0)), "shorter than it was")
		assertRefused(ESTALE, try read(1, .value(0), stale: EINTR), "shorter, after another interruption")
		assertOffered(try read(1, .before { _ in errno = EINTR }), "a former interruption is none of this reading")
		assertRefused(ESTALE, try read(2, .value(1)), "longer than it was")
		var sizes: [Int] = []
		assertOffered(try offered { $0.give(.read, when: self.isWorker, .before { sizes.append($0.size) }) })
		XCTAssertEqual(sizes, [length, 1], "its end is asked for one byte, in the room of one")
	}
	func testAWorkerOfOneByteIsOneAndAnEmptyOneIsNone() throws {
		for (bytes, isOne) in [(Data([35]), true), (Data(), false)] {
			try scene.remove()
			scene = try SuspendedImageGuardianScene(workerBytes: bytes)
			let ended = try offered { _ in }
			if isOne { assertOffered(ended) } else { assertRefused(ESTALE, ended) }
		}
	}

	// ===========================================
	// ===== 1.4) The files of the secrets =====
	// ===========================================

	private func holds(_ path: String) -> (SystemSubject) -> Bool { { $0.place == path } }
	private var folder: String { URL(fileURLWithPath: scene.session).deletingLastPathComponent().path }

	func testEachTraitOfTheirFolderAndOfEachCounts() throws {
		let foreign: (inout stat) -> Void = { $0.st_uid = 12_345 }, twice: (inout stat) -> Void = { $0.st_nlink = 2 }
		let pipe: (inout stat) -> Void = { $0.st_mode = S_IFIFO | 0o600 }, link: (inout stat) -> Void = { $0.st_mode = S_IFLNK | 0o600 }
		for (name, path, change) in [("a file for a folder", folder, { $0.st_mode = S_IFREG | 0o700 }), ("somebody else's folder", folder, foreign),
			("a pipe for the session", scene.session, pipe), ("somebody else's session", scene.session, foreign), ("a session of two names", scene.session, twice),
			("a pipe for the network", scene.network, pipe), ("somebody else's network", scene.network, foreign), ("a network of two names", scene.network, twice)] as [(String, String, (inout stat) -> Void)] {
			assertRefused(ESTALE, try offered { $0.give(.fstat, when: self.holds(path), .status(change)) }, name)
		}
		let network = URL(fileURLWithPath: scene.network).lastPathComponent
		assertRefused(ESTALE, try offered { $0.give(.fstatat, when: { $0.text == network }, .status(link)) }, "a link for the network")
		assertRefused(ESTALE, try offered { $0.give(.fstat, at: 1...1, when: self.holds(self.folder), .error(EIO)) }, "a folder not looked at")
		assertRefused(ESTALE, try offered { $0.give(.fstat, at: 1...1, when: self.holds(self.scene.session), .error(EIO)) }, "a session not looked at")
		assertRefused(EIO, try offered { $0.give(.fstat, at: 1...1, when: self.holds(self.scene.network), .error(EIO)) }, "a network not looked at")
	}
	/// What was opened before a refusal is given back, whichever of the others is missing.
	func testWhatWasOpenedIsGivenBack() throws {
		let engine = scene.engine, session = URL(fileURLWithPath: scene.session).lastPathComponent, network = URL(fileURLWithPath: scene.network).lastPathComponent
		assertRefused(EIO, try offered { $0.give(.open, when: { $0.text == engine }, .error(EACCES)) }, "no engine")
		assertRefused(EIO, try offered { $0.give(.open, when: { $0.text == self.folder }, .error(EACCES)) }, "no folder")
		assertRefused(EIO, try offered { $0.give(.openat, when: { $0.text == session }, .error(EACCES)) }, "no session")
		assertRefused(EIO, try offered { $0.give(.openat, when: { $0.text == network }, .error(EACCES)) }, "no network")
	}
	/// The first descriptor is one like any other: it is looked at, found to be something else, and given back.
	func testTheFirstDescriptorIsOneLikeAnyOther() throws {
		let engine = scene.engine, folder = self.folder
		let session = URL(fileURLWithPath: scene.session).lastPathComponent, network = URL(fileURLWithPath: scene.network).lastPathComponent
		typealias Change = (SystemAnswer) -> Void
		let isEngine: Change = { $0.give(.open, when: { $0.text == engine }, .value(0)) }, noEngine: Change = { $0.give(.open, when: { $0.text == engine }, .error(EACCES)) }
		let isFolder: Change = { $0.give(.open, when: { $0.text == folder }, .value(0)) }
		let isSession: Change = { $0.give(.openat, when: { $0.text == session }, .value(0)) }, noSession: Change = { $0.give(.openat, when: { $0.text == session }, .error(EACCES)) }
		let isNetwork: Change = { $0.give(.openat, when: { $0.text == network }, .value(0)) }
		for (name, changes, error, closes) in [("the session", [isSession], ESTALE, 1), ("the engine, before another refusal", [isEngine, isSession], ESTALE, 2),
			("the folder", [isFolder, isSession], ESTALE, 2), ("the engine, without a session", [isEngine, noSession], EIO, 1), ("the session, without an engine", [noEngine, isSession], EIO, 1),
			("the folder, without a session", [isFolder], EIO, 1), ("the network", [isNetwork], ESTALE, 1),
			("the network, not looked at", [isNetwork, { $0.give(.fstat, when: { $0.number == 0 }, .error(EIO)) }], EIO, 1)] as [(String, [Change], Int32, Int)] {
			let ended = try offered { answers in changes.forEach { $0(answers) } }
			XCTAssertEqual(ended.said, [refused + "\(error)"], name)
			XCTAssertEqual(ended.wrongCloses, [Int32](repeating: 0, count: closes), name)
			XCTAssertEqual(ended.leftOpen, [], name)
		}
		var asked = 0
		_ = try offered { answers in isFolder(answers); answers.give(.openat, when: { $0.text == session && $0.number == 0 }, .before { _ in asked += 1 }) }
		XCTAssertEqual(asked, 1, "the session is looked for in it")
		// An engine or a network under that number goes as far as the engine's own inspection.
		let late = try offered(isEngine)
		XCTAssertFalse(late.isReady)
		XCTAssertEqual(late.told, suspendedImageRetired(128 + SIGKILL))
		XCTAssertEqual(late.wrongCloses, [0])
		var real = stat()
		XCTAssertEqual(lstat(scene.network, &real), 0)
		let held = try offered { answers in isNetwork(answers); answers.give(.fstat, when: { $0.number == 0 }, .status { $0 = real }) }
		XCTAssertTrue(held.isReady)
		XCTAssertEqual(held.told, suspendedImageRetired(128 + SIGKILL))
		XCTAssertEqual(held.wrongCloses, [0])
	}
	/// Secrets of one byte and of the longest size are secrets.
	func testTheSecretsHaveTheirBounds() throws {
		for (session, network) in [(1, 1), (4096, ManagedNetworkBootstrapPolicy.maximumMetadataBytes)] {
			let paths = [(scene.session, session), (scene.network, network)]
			for (path, _) in paths { try scene.write("", path) }
			let ended = try scene.inside(react: { said in
				guard self.scene.cancel(said) != nil else { return nil }
				for (path, size) in paths { _ = truncate(path, off_t(size)) }
				return "ACTIVATE\n"
			})
			XCTAssertEqual(ended.told, ["V1 ACTIVE"] + suspendedImageRetired(5), "\(session) \(network)")
		}
	}

	func testARequestIsLookedAtAtOnce() throws {
		var waits = -1
		assertOffered(try offered { answers in answers.give(.open, when: self.namesWorker, .before { _ in waits = answers.count(.poll) }) })
		XCTAssertEqual(waits, 0)
	}
	func testAHomeIsAPlace() throws {
		for (home, isOne) in [("/somewhere", true), ("", false)] {
			let support = home + "/" + kMacOSSupportHomeRelativePath, mark = String(repeating: "0", count: 32)
			let fields: [String: Any] = ["version": 1, "executable": support + "/ollama-native-http/.ergopti-image-" + mark, "arguments": ["serve"], "device": "1", "inode": "2",
				"session_path": support + "/ollama-native-sessions/daemon-\(mark).json", "remaining_ms": 30_000, "home": home, "models_path": "",
				"network_policy": home + "/policy.json", "host": "127.0.0.1:11434", "proxy_url": ""]
			XCTAssertEqual(OwnedSuspendedImageRequest.parse(try JSONSerialization.data(withJSONObject: fields), launcher: "/bin/ls") != nil, isOne, home)
		}
	}
}
#endif
