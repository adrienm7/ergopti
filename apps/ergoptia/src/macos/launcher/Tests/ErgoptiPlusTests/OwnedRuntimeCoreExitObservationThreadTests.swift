// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreExitObservationThreadTests.swift

// ==============================================================================
// MODULE: Core Exit Observation Thread Tests
// DESCRIPTION:
// Two threads use one exit observation at the same moment: while one gives it
// back the other waits. A refusal once told stays.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreExitObservationThreadTests: XCTestCase {
	private typealias Observation = OwnedRuntimeCoreExitObservation
	private var process: pid_t = 0

	override func setUpWithError() throws {
		let arguments: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sleep"), strdup("60"), nil]
		let environment: [UnsafeMutablePointer<CChar>?] = [nil]
		defer { arguments.forEach { free($0) } }
		XCTAssertEqual(posix_spawn(&process, "/bin/sleep", nil, nil, arguments, environment), 0)
		XCTAssertGreaterThan(process, 0)
	}
	override func tearDown() {
		guard process > 0 else { return }
		kill(process, SIGKILL)
		var status: Int32 = 0
		while waitpid(process, &status, 0) == -1 && errno == EINTR {}
	}

	/// A connection full of words nobody reads: closing it lasts until the other end goes.
	private func slowToClose() throws -> (closing: Int32, reader: Int32) {
		let listener = Darwin.socket(AF_INET, SOCK_STREAM, 0), closing = Darwin.socket(AF_INET, SOCK_STREAM, 0)
		defer { Darwin.close(listener) }
		var address = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
		address.sin_family = sa_family_t(AF_INET)
		address.sin_addr.s_addr = inet_addr("127.0.0.1")
		try withUnsafeMutablePointer(to: &address) { place in
			try place.withMemoryRebound(to: sockaddr.self, capacity: 1) { any in
				guard Darwin.bind(listener, any, size) == 0, Darwin.listen(listener, 1) == 0, Darwin.getsockname(listener, any, &size) == 0,
					Darwin.connect(closing, any, size) == 0 else { throw POSIXError(.EIO) }
			}
		}
		let reader = Darwin.accept(listener, nil, nil), flags = fcntl(closing, F_GETFL)
		XCTAssertGreaterThanOrEqual(reader, 0)
		var patience = linger(l_onoff: 1, l_linger: 1000)
		XCTAssertEqual(Darwin.setsockopt(closing, SOL_SOCKET, SO_LINGER, &patience, socklen_t(MemoryLayout<linger>.size)), 0)
		XCTAssertEqual(fcntl(closing, F_SETFL, flags | O_NONBLOCK), 0)
		let words = [UInt8](repeating: 97, count: 65_536)
		while Darwin.write(closing, words, words.count) > 0 {}
		XCTAssertEqual(fcntl(closing, F_SETFL, flags), 0)
		return (closing, reader)
	}

	/// While one thread is giving it back, another one waits for the answer.
	func testAQuestionAskedWhileItIsGivenBackWaits() throws {
		let questions: [(String, (Observation) -> Void)] = [("give it back", { _ = $0.retire() }), ("observe", { _ = $0.observe() })]
		for (name, question) in questions {
			let number = Darwin.dup(STDIN_FILENO)
			XCTAssertEqual(Darwin.close(number), 0)
			let observation = try XCTUnwrap(Observation.attach(process: process)), slow = try slowToClose()
			XCTAssertEqual(Darwin.dup2(slow.closing, number), number)
			Darwin.close(slow.closing)
			let given = DispatchSemaphore(value: 0), answered = DispatchSemaphore(value: 0)
			Thread.detachNewThread { _ = observation.retire(); given.signal() }
			while fcntl(number, F_GETFD) != -1 { usleep(LauncherTimings.testFastPoll.microseconds) }
			Thread.detachNewThread { question(observation); answered.signal() }
			let early = answered.wait(timeout: .now() + 0.2) == .success
			XCTAssertEqual(given.wait(timeout: .now()), .timedOut, "\(name): closing still lasts")
			XCTAssertFalse(early, name)
			Darwin.close(slow.reader)
			given.wait()
			if !early { answered.wait() }
		}
	}

	/// A refusal once told is not taken back.
	func testARefusalStaysEvenWhenItsNumberCanBeReadAgain() throws {
		let number = Darwin.dup(STDIN_FILENO)
		XCTAssertEqual(Darwin.close(number), 0)
		let observation = try XCTUnwrap(Observation.attach(process: process))
		let saved = Darwin.dup(number), nothing = Darwin.open("/dev/null", O_RDONLY)
		defer { Darwin.close(saved); Darwin.close(nothing) }
		XCTAssertGreaterThan(saved, number, "the observation took the first free number")
		XCTAssertEqual(Darwin.dup2(nothing, number), number)
		XCTAssertEqual(observation.observe(), .refused)
		XCTAssertEqual(Darwin.dup2(saved, number), number)
		kill(process, SIGKILL)
		var information = siginfo_t()
		while waitid(P_PID, id_t(process), &information, WEXITED | WNOWAIT) < 0 && errno == EINTR {}
		XCTAssertEqual(observation.observe(), .refused, "the end could be read now")
	}
}
