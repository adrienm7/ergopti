// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageGuardianInside.swift

// ==============================================================================
// MODULE: Suspended Image Guardian Inside
// DESCRIPTION:
// Runs the guardian of the local AI engine in this very program, where a test can
// choose what the system answers it. Its input and output are this program's own
// for that time, as in the role.
// ==============================================================================

#if os(Linux) && ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// What a guardian that ran here left behind.
struct SuspendedImageGuardianEnd {
	var said: [String] = []
	var exit: Int32 = -1
	var answers: SystemAnswer!
	/// The descriptors it closed that were none of its own: a negative one, its input or output, one already closed.
	var wrongCloses: [Int32] = []
	/// The descriptors it left open.
	var leftOpen: Set<Int32> = []

	var isReady: Bool { said.contains { $0.hasPrefix("V1 IMAGE_READY ") } }
	/// Its words, apart from its first proof and from saying that it still waits.
	var told: [String] { said.filter { !$0.hasPrefix("V1 IMAGE_READY ") && !$0.hasPrefix("V1 PENDING ") } }
	var pending: [String] { said.filter { $0.hasPrefix("V1 PENDING ") } }
	var isClean: Bool { wrongCloses.isEmpty && leftOpen.isEmpty }
}

extension SuspendedImageGuardianScene {
	/// A worker short enough to be read at once.
	static let shortWorker = Data("#!/bin/sh\n".utf8)
	/// Ends the engine as soon as it is offered.
	func cancel(_ said: String) -> String? { said.hasSuffix("\n") && said.contains("V1 IMAGE_READY ") && said.split(separator: "\n").last!.hasPrefix("V1 IMAGE_READY ") ? "CANCEL\n" : nil }
	/// Gives the engine its secrets, then lets it run.
	func activate(_ said: String) -> String? {
		guard cancel(said) != nil else { return nil }
		try? release()
		return "ACTIVATE\n"
	}
	private static func openDescriptors() -> Set<Int32> { Set(possibleDescriptors().filter { fcntl($0, F_GETFD) >= 0 }) }

	/// Runs the guardian here, its session said to be its own.
	/// - Parameters:
	///   - words: What it is asked; the request of this scene when nil.
	///   - hangsUp: Whether its caller leaves once it has asked.
	///   - react: What its caller answers to all it has said so far; an empty text hangs up.
	///   - leavesWhen: Some debts are kept for ever: once this is true, the guardian is left where it waits, on a thread of its own.
	func inside(_ words: String? = nil, hangsUp: Bool = false, react: @escaping (String) -> String? = { _ in nil }, leavesWhen: (() -> Bool)? = nil,
		prepare: @escaping (SystemAnswer) -> Void = { _ in }) throws -> SuspendedImageGuardianEnd {
		var ended = SuspendedImageGuardianEnd()
		let before = Self.openDescriptors()
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
		for end in ends { XCTAssertEqual(fcntl(end, F_SETFD, FD_CLOEXEC), 0) }
		let mine = ends[0], order = try words ?? line()
		XCTAssertEqual(order.withCString { Darwin.write(mine, $0, strlen($0)) }, order.utf8.count)
		if hangsUp { _ = Darwin.shutdown(mine, Int32(SHUT_WR)) }
		let said = ManagedLocked<Data>(Data()), done = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			var bytes = [UInt8](repeating: 0, count: 4096)
			while case let count = Darwin.read(mine, &bytes, bytes.count), count > 0 {
				said.change { $0.append(contentsOf: bytes.prefix(count)) }
				guard let answer = react(String(decoding: said.value, as: UTF8.self)) else { continue }
				if answer.isEmpty { _ = Darwin.shutdown(mine, Int32(SHUT_WR)) } else { _ = answer.withCString { Darwin.write(mine, $0, strlen($0)) } }
			}
			done.signal()
		}
		fflush(stdout)
		let former = [STDIN_FILENO, STDOUT_FILENO].map { fcntl($0, F_DUPFD_CLOEXEC, 200) }
		let signals = [SIGTERM, SIGINT, SIGPIPE, SIGCHLD].map { ($0, Darwin.signal($0, SIG_DFL)) }
		XCTAssertEqual(dup2(ends[1], STDIN_FILENO), STDIN_FILENO)
		XCTAssertEqual(dup2(ends[1], STDOUT_FILENO), STDOUT_FILENO)
		Darwin.close(ends[1])
		if let leavesWhen {
			let isLeft = DispatchSemaphore(value: 0), result = ManagedLocked<SuspendedImageGuardianEnd>(ended)
			Thread.detachNewThread {
				let end = self.role { answers in
					answers.give(.poll, .before { _ in
						guard leavesWhen() else { return }
						SystemAnswer.leave()
						isLeft.signal()
						while true { _ = pause() }
					})
					prepare(answers)
				}
				result.change { $0 = end }
				isLeft.signal()
			}
			isLeft.wait()
			ended = result.value
		} else {
			ended = role(prepare)
		}
		for (kind, was) in signals { _ = Darwin.signal(kind, was) }
		for (number, copy) in zip([STDIN_FILENO, STDOUT_FILENO], former) { HeldDescriptor.replace(number, by: copy) }
		done.wait()
		Darwin.close(mine)
		ended.said = String(decoding: said.value, as: UTF8.self).split(separator: "\n").map(String.init)
		ended.leftOpen = Self.openDescriptors().subtracting(before)
		return ended
	}
	private func role(_ prepare: (SystemAnswer) -> Void) -> SuspendedImageGuardianEnd {
		var ended = SuspendedImageGuardianEnd()
		SystemAnswer.during({ answers in
			ended.answers = answers
			answers.give(.close, when: { $0.number <= STDOUT_FILENO }, .before { ended.wrongCloses.append($0.number) })
			prepare(answers)
			answers.give(.setsid, .value(Int(getpid())))
			answers.give(.getsid, .value(Int(getpid())))
			answers.give(.close, .after { asked, result in if result != 0 && asked.number > STDOUT_FILENO { ended.wrongCloses.append(asked.number) } })
		}) { _ in ended.exit = OwnedSuspendedImageGuardian.run(arguments: ["/bin/sh", OwnedSuspendedImageGuardian.flag]) }
		return ended
	}
}

/// A clock whose every reading a test chooses, for the thread that asks.
final class ChosenClock {
	/// The time it shows when no reading below says otherwise.
	var time: (seconds: Int, nanoseconds: Int)
	/// The time of some readings, counted from one.
	var readings: [Int: (seconds: Int, nanoseconds: Int)] = [:]
	private(set) var count = 0
	init(_ seconds: Int = 1000, _ nanoseconds: Int = 0, _ readings: [Int: (seconds: Int, nanoseconds: Int)] = [:]) {
		time = (seconds, nanoseconds); self.readings = readings
	}
	func serve(_ answers: SystemAnswer) {
		answers.give(.clock, when: { $0.number != 0 }, .instant { [self] value in
			count += 1
			let shown = readings[count] ?? time
			value.tv_sec = shown.seconds; value.tv_nsec = shown.nanoseconds
		})
	}
}
#endif
