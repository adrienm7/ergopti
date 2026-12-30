// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageRelaySystemAnswerTests.swift

// ==============================================================================
// MODULE: Suspended Image Relay System Answer Tests
// DESCRIPTION:
// The sign-in relay when the system refuses one step of its start, answers a wait
// or a close badly, or shows a program that belongs to somebody else.
// ==============================================================================

#if os(Linux)
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageRelaySystemAnswerTests: XCTestCase {
	private typealias Relay = SuspendedImageProxyRelay
	private var folder: URL!
	private var program: String { folder.appendingPathComponent(Relay.executableName).path }
	private let token = String(repeating: "9f", count: 32), unavailable = Relay.Outcome.refused("relay_unavailable")
	private var route: Relay.Outcome { .route(port: 4321, token: token) }
	private var serving: String { "echo '{\"schema\":1,\"port\":4321,\"token\":\"\(token)\"}'; cat" }

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		folder = try OwnedRuntimeFixtureDirectory.create()
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func pause() { usleep(LauncherTimings.testPoll.microseconds) }
	private func write(_ script: String) throws {
		try Data("#!/bin/sh\n\(script)\n".utf8).write(to: URL(fileURLWithPath: program))
		XCTAssertEqual(chmod(program, 0o755), 0)
	}
	private func start(_ relay: Relay, errors: Int32 = -1, words: [String: String] = [:], remaining: (() -> Bool)? = nil) -> Relay.Outcome {
		let deadline = Date(timeIntervalSinceNow: 20)
		let request = ManagedProxyRelayRequest(upstream: "http://proxy:8080", dialMilliseconds: 11, handshakeMilliseconds: 22,
			idleMilliseconds: 33, environment: words)
		return relay.start(path: program, request: request, home: "/", errorDescriptor: errors, remaining: remaining ?? { Date() < deadline },
			pause: pause, admission: { _ in true })
	}

	// ================================
	// ===== 1.1) Its admission =====
	// ================================

	/// The program is this account's or the system's, whoever may write to its folder.
	func testAProgramOfSomebodyElseIsRefused() throws {
		try write("")
		for (owner, isAdmitted) in [(geteuid(), true), (0, true), (geteuid() + 1, false)] {
			SystemAnswer.during({ $0.give(.lstat, when: { $0.text == self.program }, .status { $0.st_uid = owner }) }) { _ in
				XCTAssertEqual(Relay.admitted(program, signed: { _ in true }), isAdmitted, "\(owner)")
			}
		}
	}

	/// The program whose signature was read is the one that is started.
	func testAProgramReplacedWhileItsSignatureWasReadIsRefused() throws {
		try write("")
		let changes: [(inout stat) -> Void] = [{ $0.st_dev += 1 }, { $0.st_ino += 1 }]
		for (index, change) in changes.enumerated() {
			SystemAnswer.during({ $0.give(.lstat, at: 2...2, .status(change)) }) { _ in
				XCTAssertFalse(Relay.admitted(program, signed: { _ in true }), "\(index)")
			}
		}
		SystemAnswer.during({ $0.give(.lstat, at: 2...2, .error(EIO)) }) { _ in XCTAssertFalse(Relay.admitted(program, signed: { _ in true })) }
	}

	/// A program that is away while its signature is asked has none, though it is back a moment later.
	func testAProgramWithoutASignatureToReadIsRefused() throws {
		try write("")
		let away = program + ".away"
		SystemAnswer.during({ answers in
			answers.give(.stat, when: { $0.text == self.program }, .error(ENOENT))
			answers.give(.lstat, at: 1...1, .status { _ in rename(self.program, away) })
			answers.give(.lstat, at: 2...2, .before { _ in rename(away, self.program) })
		}) { _ in XCTAssertFalse(Relay.admitted(program)) }
	}

	// ============================
	// ===== 1.2) Its start =====
	// ============================

	/// A step the system refuses is told by its closed name, and leaves no file behind.
	func testEachRefusedStepOfTheStartIsTold() throws {
		try write(serving)
		let relay = Relay()
		XCTAssertEqual(start(relay), route)
		XCTAssertEqual(relay.stop(pause: pause), 0)
		let files = steadyOpenFileCount()
		let steps: [(String, (SystemAnswer) -> Void)] = [
			("flags of a pipe", { $0.give(.control, at: 1...1, when: { $0.size == Int(F_GETFD) }, .error(EBADF)) }),
			("a pipe kept from the program", { $0.give(.control, when: { $0.size == Int(F_SETFD) }, .error(EBADF)) }),
			("way of reading", { $0.give(.control, when: { $0.size == Int(F_GETFL) }, .error(EBADF)) }),
			("reading without waiting", { $0.give(.control, when: { $0.size == Int(F_SETFL) }, .error(EBADF)) }),
			("no signal for a closed pipe", { $0.give(.control, at: 3...3, when: { $0.size == Int(F_GETFD) }, .error(EBADF)) }),
			("actions", { $0.give(.actionsInit, .error(ENOMEM)) }),
			("input", { $0.give(.actionsAddDuplicate, at: 1...1, .error(ENOMEM)) }),
			("output", { $0.give(.actionsAddDuplicate, at: 2...2, .error(ENOMEM)) }),
			("complaints", { $0.give(.actionsAddDuplicate, at: 3...3, .error(ENOMEM)) }),
			("attributes", { $0.give(.attributesInit, .error(ENOMEM)) }),
			("signals given back", { $0.give(.attributesSetDefaults, .error(EINVAL)) }),
			("signals let in", { $0.give(.attributesSetMask, .error(EINVAL)) }),
			("flags", { $0.give(.attributesSetFlags, .error(EINVAL)) }),
			("words", { $0.give(.duplicateText, at: 1...1, .error(ENOMEM)) }),
			("environment", { $0.give(.duplicateText, when: { $0.text.hasPrefix("HOME=") }, .error(ENOMEM)) }),
		]
		for (name, refuse) in steps {
			let relay = Relay()
			SystemAnswer.during(refuse) { _ in XCTAssertEqual(start(relay), unavailable, name) }
			XCTAssertEqual(relay.stop(pause: pause), 0, name)
			assertOpenFiles(comeBackTo: files, name)
		}
	}

	func testTheStartGivesBackWhatItPrepared() throws {
		try write(serving)
		SystemAnswer.during { answers in
			let relay = Relay()
			XCTAssertEqual(start(relay, errors: 2), route)
			XCTAssertEqual(answers.count(.actionsDestroy), answers.count(.actionsInit))
			XCTAssertEqual(answers.count(.attributesDestroy), answers.count(.attributesInit))
			XCTAssertEqual(relay.stop(pause: pause), 0)
		}
	}

	/// With a place for its complaints, nothing else is opened for them.
	func testNothingIsOpenedForComplaintsThatHaveAPlace() throws {
		try write(serving)
		var opened = 0
		SystemAnswer.during({ $0.give(.open, when: { $0.text == "/dev/null" }, .before { _ in opened += 1 }) }) { _ in
			for (errors, expected) in [(Int32(2), 0), (-1, 1)] {
				let relay = Relay()
				opened = 0
				XCTAssertEqual(start(relay, errors: errors), route)
				XCTAssertEqual(opened, expected)
				XCTAssertEqual(relay.stop(pause: pause), 0)
			}
		}
	}

	/// The words of a relay are given back once it runs: a refused one started again and again must not grow the guardian.
	func testItsWordsAreGivenBack() throws {
		try write("exit 0")
		let long = String(repeating: "w", count: 100_000)
		for (name, words, home) in [("environment", ["HTTP_PROXY": long], "/"), ("argument", [:], "/")] {
			func again(_ times: Int) {
				for _ in 0..<times {
					let request = ManagedProxyRelayRequest(upstream: name == "argument" ? long : "http://proxy:8080", dialMilliseconds: 11,
						handshakeMilliseconds: 22, idleMilliseconds: 33, environment: words)
					_ = Relay().start(path: program, request: request, home: home, errorDescriptor: 2, remaining: { false }, pause: pause, admission: { _ in true })
				}
			}
			again(20)
			let before = SystemAnswer.memoryInUse
			again(200)
			XCTAssertLessThan(SystemAnswer.memoryInUse - before, 10_000_000, name)
		}
	}

	// ===========================
	// ===== 1.3) Its life =====
	// ===========================

	/// How a former relay ended says nothing about the next one, whose end nobody could learn.
	func testAFormerEndIsForgotten() throws {
		let relay = Relay()
		try write("exit 3")
		XCTAssertEqual(start(relay), .refused("relay_listen_failed"))
		try write("exit 0")
		var child: pid_t = -1
		SystemAnswer.during({ answers in
			answers.give(.waitpid, .before { child = $0.number })
			answers.give(.waitpid, when: { $0.number == child }, .error(ECHILD))
		}) { _ in XCTAssertEqual(start(relay), unavailable) }
		XCTAssertEqual(waitpid(child, nil, 0), child)
	}

	/// A pipe that cannot be read is given up at the first try; one that has nothing yet is not.
	func testAPipeThatCannotBeReadIsGivenUpAtOnce() throws {
		try write(serving)
		for (error, expected) in [(EIO, unavailable), (EINTR, route), (EAGAIN, route)] {
			let relay = Relay()
			var pipe: Int32 = -1, looks = 0
			SystemAnswer.during({ answers in
				answers.give(.control, when: { $0.size == Int(F_SETFL) }, .before { pipe = $0.number })
				answers.give(.read, at: error == EIO ? 1...Int.max : 1...3, when: { $0.number == pipe }, .error(error))
			}) { _ in
				XCTAssertEqual(start(relay, remaining: { looks += 1; return looks < 1000 }), expected, "\(error)")
			}
			if error == EIO { XCTAssertEqual(looks, 1) }
			XCTAssertEqual(relay.stop(pause: pause), 0)
		}
	}

	/// An interrupted look at its end is made again at once.
	func testAnInterruptedLookAtItsEndIsMadeAgain() throws {
		try write(serving.replacingOccurrences(of: "; cat", with: ""))
		let relay = Relay()
		XCTAssertEqual(start(relay), route)
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		var waits = 0
		SystemAnswer.during({ $0.give(.waitpid, at: 1...1, .error(EINTR)) }) { _ in XCTAssertEqual(relay.stop(pause: { waits += 1; self.pause() }), 0) }
		XCTAssertEqual(waits, 0)
	}

	/// A close that failed is a failure, even one the system gave no reason for.
	func testACloseThatFailedIsTold() throws {
		try write(serving)
		for isInput in [true, false] {
			for (error, expected) in [(EIO, EIO), (EPERM, EPERM), (0, EIO)] {
				let relay = Relay()
				XCTAssertEqual(start(relay), route)
				SystemAnswer.during({ answers in
					answers.give(.close, when: { fcntl($0.number, F_GETFL) & O_ACCMODE == (isInput ? O_WRONLY : O_RDONLY) && $0.place.hasPrefix("pipe:") },
						.doneButRefused(error))
				}) { _ in XCTAssertEqual(relay.stop(pause: pause), expected, "input: \(isInput), \(error)") }
			}
		}
	}
}
#endif
