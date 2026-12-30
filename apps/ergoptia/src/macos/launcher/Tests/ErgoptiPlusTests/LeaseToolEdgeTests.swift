// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseToolEdgeTests.swift

// ==============================================================================
// MODULE: Lease Tool Edge Tests
// DESCRIPTION:
// The keyboard tool and the process that holds a session, at their edges: a
// launcher without standard input, a file that takes the number just given back,
// how often a running tool is looked at, what one read may hold, and what is left
// alone once a process was collected.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseToolEdgeTests: XCTestCase {
	private var stage: LeaseSessionStage!
	private let grace = LauncherTimings.processTerminationGrace.seconds

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		stage = try LeaseSessionStage()
	}
	override func tearDownWithError() throws { try stage.strike() }

	private func execute(_ program: String, timeout: TimeInterval = 20, _ interruption: () -> LeaseCLIInterruption = { .none }) -> LeaseCLIResult {
		PosixLeaseCLIExecutor().execute(cliPath: program, payload: "{}", timeout: timeout, interruption: interruption)
	}
	/// A tool that ignores the request to leave; it says when it does.
	private func stubborn() throws -> String { try stage.program("trap '' TERM; : > ready; while :; do sleep 0.05; done") }

	// ===== The tool =====

	func testAToolRunsForALauncherWithoutInput() throws {
		let tool = try stage.program("read line; [ -z \"$line\" ]")
		XCTAssertEqual(withoutInput { execute(tool) }, .success)
	}

	/// The run gives a number back as soon as the tool has started. Another file may take it: it is not the run's to close.
	func testAFileOpenedDuringARunStaysOpen() throws {
		let tool = try stage.program("while [ ! -e go ]; do sleep 0.01; done")
		var looks = 0, opened: [Int32] = []
		let result = execute(tool) {
			looks += 1
			if looks == 2 {
				for _ in 0..<4 { opened.append(Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)) }
				stage.make("go")
			}
			return .none
		}
		XCTAssertEqual(result, .success)
		XCTAssertEqual(opened.count, 4)
		for descriptor in opened { XCTAssertEqual(Darwin.close(descriptor), 0, "descriptor \(descriptor)") }
	}

	/// A silent tool costs one look per pause, not a processor.
	func testASilentToolIsLookedAtOncePerPause() throws {
		let tool = try stage.program("exec sleep 0.5"), began = ProcessInfo.processInfo.systemUptime
		var looks = 0
		XCTAssertEqual(execute(tool) { looks += 1; return .none }, .success)
		let elapsed = ProcessInfo.processInfo.systemUptime - began
		// One look before it starts, one at once, one when it ended.
		XCTAssertLessThanOrEqual(looks, Int(elapsed / LauncherTimings.leaseChildPoll.seconds) + 3)
		XCTAssertGreaterThan(looks, 2)
	}

	/// What an earlier call left as its error says nothing of this child: it is killed and collected all the same.
	func testAnOldErrorNeverHidesAToolThatStays() throws {
		for old in [ECHILD, EINTR] {
			let tool = try stubborn()
			defer { try? FileManager.default.removeItem(atPath: stage.path("ready")) }
			let result = execute(tool) {
				guard stage.has("ready") else { return .none }
				errno = old
				return .stop
			}
			XCTAssertEqual(result, .interrupted(.stop))
			XCTAssertEqual(waitpid(-1, nil, WNOHANG), -1, "error \(old)")
		}
	}

	func testTheTimeLeftToAToolIsSpentAsleep() throws {
		func spent() -> TimeInterval {
			var time = timespec()
			XCTAssertEqual(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time), 0)
			return TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1e9
		}
		let tool = try stubborn()
		var most: TimeInterval = 0
		for _ in 0..<5 {
			try? FileManager.default.removeItem(atPath: stage.path("ready"))
			var before: TimeInterval = 0
			let result = execute(tool) {
				guard stage.has("ready") else { return .none }
				before = spent()
				return .stop
			}
			most = max(most, spent() - before)
			XCTAssertEqual(result, .interrupted(.stop))
		}
		XCTAssertLessThan(most, grace / 3)
	}

	// ===== What one read holds =====

	func testOneReadHoldsFourThousandBytesOfLines() {
		let lines = [String](repeating: String(repeating: "x", count: 123), count: 32) + [String(repeating: "y", count: 128)]
		let text = lines.map { $0 + "\n" }.joined()
		XCTAssertEqual(text.utf8.count, 4_097)
		XCTAssertEqual(text.withCString { Darwin.write(stage.orders[1], $0, strlen($0)) }, 4_097)
		var decoder = BoundedLeaseLineDecoder(), read: [[String]] = []
		for _ in 0..<2 {
			guard case .lines(let some) = readLeaseLines(from: stage.orders[0], decoder: &decoder) else { return XCTFail("more lines than a read may hold") }
			read.append(some)
		}
		XCTAssertEqual(read, [Array(lines[..<32]), [lines[32]]])
	}

	func testOneTurnTakesSixtyFourThousandBytesOfAToolsWords() throws {
		try Data(count: 70_000).write(to: stage.folder.appendingPathComponent("words"))
		let words = Darwin.open(stage.path("words"), O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(words) }
		XCTAssertEqual("\(drainLeaseDiagnostics(from: words))", "progressed(65536)")
		XCTAssertEqual("\(drainLeaseDiagnostics(from: words))", "eof(4464)")
	}

	func testALookDuringARunNeverWaits() {
		var waits: [Int32] = []
		let channel = SocketLeaseInnerChannel(descriptor: stage.orders[0], poller: { _, timeout in waits.append(timeout); return 0 })
		XCTAssertEqual(channel.pollInterruption(), .none)
		XCTAssertEqual(waits, [0])
	}

	func testTheStatusOfAMissingGuardianIsTheOneTheDriverKnows() { XCTAssertEqual(LeaseWorkerExit.guardianUnavailable.rawValue, 75) }

	// ===== The last words, one message at a time =====

	/// An inner that left, whose socket now holds exactly these messages; an empty one is the end.
	private func holding(_ messages: [String]) throws -> (inner: SpawnedLeaseInner, sender: Int32) {
		let inner = try stage.inner("exit 0")
		inner.reapBlocking()
		var pair: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_DGRAM, 0, &pair), 0)
		XCTAssertEqual(dup2(pair[0], inner.descriptor), inner.descriptor)
		Darwin.close(pair[0])
		for message in messages { XCTAssertEqual(message.withCString { Darwin.send(pair[1], $0, strlen($0), 0) }, message.utf8.count) }
		return (inner, pair[1])
	}
	private func lastWords(_ messages: [String]) throws -> [String]? {
		let (inner, sender) = try holding(messages)
		defer { inner.closeSocket(); Darwin.close(sender) }
		return inner.readRemainingLinesAfterHangup()
	}

	func testTheLastWordsAreReadInAtMostEightTimes() throws {
		let words = (1...8).map { "WORD \($0)\n" }
		XCTAssertEqual(try lastWords(Array(words[..<7]) + [""]), (1...7).map { "WORD \($0)" })
		XCTAssertNil(try lastWords(words + [""]))
	}

	func testTooManyLastWordsAreRefusedWithoutWaitingForMore() throws {
		let (inner, sender) = try holding([String](repeating: String(repeating: "WORD\n", count: 20), count: 2))
		defer { inner.closeSocket(); Darwin.close(sender) }
		let reading = InterruptedThread { inner.readRemainingLinesAfterHangup() }
		LeaseGuardianFixture.until("it gave up") { reading.ended }
		// Lets a reader that still waits end.
		XCTAssertEqual(Darwin.send(sender, "", 0, 0), 0)
		XCTAssertNil(reading.result() ?? nil)
	}

	// ===== The process that holds the session =====

	/// Its caller tells the driver the error of the system: closing what was never opened must not replace it.
	func testASocketThatCannotBeMadeLeavesTheErrorOfTheSystem() {
		var limit = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &limit), 0)
		var none = limit
		none.rlim_cur = 0
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &none), 0)
		errno = 0
		let made = makeReservedLeaseSocketEndpoints() != nil, error = errno
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &limit), 0)
		XCTAssertFalse(made)
		XCTAssertEqual(error, EMFILE)
	}

	/// Its number and its group belong to anyone once it was collected.
	func testAGroupWhoseLeaderWasCollectedIsLeftAlone() throws {
		let inner = try stage.inner("sleep 30 & echo $! > child")
		inner.reapBlocking()
		inner.closeSocket()
		let child = try XCTUnwrap(pid_t(String(contentsOfFile: stage.path("child"), encoding: .utf8).trimmingCharacters(in: .newlines)))
		defer { kill(child, SIGKILL) }
		inner.terminateOwnedProcessGroupAndReap()
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		XCTAssertEqual(kill(child, 0), 0)
	}

	func testAnOldErrorNeverHidesALauncherThatWasReplaced() throws {
		let other = LeaseExecutableIdentity(device: "1", inode: "1")
		XCTAssertNil(PosixLeaseInnerSpawner(executablePath: try stage.program(": > ran"), expectedExecutableIdentity: other,
			executableIdentityReader: { _ in errno = EINTR; return other }).spawn(identity: LeaseSessionStage.identity))
		XCTAssertFalse(stage.has("ran"))
	}

	func testAGroupHasItsWholeTimeToLeave() throws {
		let inner = try stage.inner("exec sleep 30"), began = ProcessInfo.processInfo.systemUptime
		inner.terminateOwnedProcessGroupAndReap()
		XCTAssertGreaterThanOrEqual(ProcessInfo.processInfo.systemUptime - began, grace)
		inner.closeSocket()
	}

	private let streams = "for number in 0 1 2; do if [ -e /dev/fd/$number ]; then echo \"$number open\"; else echo \"$number closed\"; fi; done >&3"
	private func streamsOfTheInner() throws -> [String]? {
		let inner = try stage.inner(streams)
		inner.reapBlocking()
		defer { inner.closeSocket() }
		return inner.readRemainingLinesAfterHangup()
	}

	func testTheInnerOfALauncherWithoutInputHasItsThreeStreams() throws {
		XCTAssertEqual(try withoutInput { try streamsOfTheInner() }, ["0 open", "1 open", "2 open"])
	}

	func testTheInnerOfALauncherWithoutErrorOutputHasItsThreeStreams() throws {
		let saved = fcntl(STDERR_FILENO, F_DUPFD_CLOEXEC, 100)
		defer { Darwin.close(saved) }
		let program = try stage.program(streams)
		Darwin.close(STDERR_FILENO)
		let inner = PosixLeaseInnerSpawner(executablePath: program).spawn(identity: LeaseSessionStage.identity)
		XCTAssertEqual(dup2(saved, STDERR_FILENO), STDERR_FILENO)
		let started = try XCTUnwrap(inner)
		started.reapBlocking()
		defer { started.closeSocket() }
		XCTAssertEqual(started.readRemainingLinesAfterHangup(), ["0 open", "1 open", "2 open"])
	}
}
