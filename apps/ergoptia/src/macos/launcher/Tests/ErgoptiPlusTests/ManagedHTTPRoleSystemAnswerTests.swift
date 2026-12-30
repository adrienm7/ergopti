// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedHTTPRoleSystemAnswerTests.swift

// ==============================================================================
// MODULE: Managed HTTP Role System Answer Tests
// DESCRIPTION:
// The transfer's own program when its parent leaves, when its time ends to the
// very instant, and when the last byte of its answer waits for a second write.
// ==============================================================================

#if os(Linux)
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedHTTPRoleSystemAnswerTests: XCTestCase {
	private var saved: (input: Int32, output: Int32) = (-1, -1)
	private var ends: [Int32] = []

	override func setUp() {
		fflush(nil)
		saved = (dup(STDIN_FILENO), dup(STDOUT_FILENO))
	}
	override func tearDown() {
		dup2(saved.input, STDIN_FILENO); dup2(saved.output, STDOUT_FILENO)
		([saved.input, saved.output] + ends).forEach { Darwin.close($0) }
		ends = []
	}

	private func makePipe() -> (read: Int32, write: Int32) {
		var made: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&made), 0)
		ends += made
		return (made[0], made[1])
	}
	private func role(budget: String) -> Int32 { ManagedHTTPWorker.run(arguments: ["launcher", ManagedHTTPWorker.flag, "5", budget]) }

	/// Runs the role on an input that stays open until the program asked to end; gives the status it asked for.
	private func end(budget: String, _ prepare: (SystemAnswer) -> Void) -> Int32? {
		let input = makePipe(), asked = ManagedLocked<Int32?>(nil)
		dup2(input.read, STDIN_FILENO)
		let ended = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			// So that a role that never asks to end is seen, not waited for.
			_ = ended.wait(timeout: .now() + 5)
			_ = Darwin.write(input.write, "{}", 2)
			Darwin.close(input.write)
		}
		SystemAnswer.during({ answers in
			answers.watchEveryThread(for: .exit)
			answers.give(.exit, .before { subject in
				asked.change { $0 = $0 ?? subject.number }
				ended.signal()
			})
			answers.give(.exit, .value(0))
			prepare(answers)
		}) { _ in XCTAssertEqual(role(budget: budget), 64, "the input was no request") }
		ends.removeAll { $0 == input.write }
		return asked.value
	}

	/// Nobody reads the answer of a role whose parent has left.
	func testARoleWhoseParentLeftEnds() {
		let status = end(budget: "none") { answers in
			answers.watchEveryThread(for: .parent)
			answers.give(.parent, at: 2...Int.max, .value(Int(Darwin.getppid()) + 1))
		}
		XCTAssertEqual(status, 74)
	}

	/// Its time is over at the instant of its budget, not after it.
	func testARoleEndsAtTheInstantOfItsBudget() {
		// The role notes its start on its own thread, and its watchdog looks at the time on another.
		let role = pthread_self()
		let status = end(budget: "8") { answers in
			answers.watchEveryThread(for: .clock)
			answers.pass { _ in pthread_equal(role, pthread_self()) != 0 ? 1_000 : 1_008 }
		}
		XCTAssertEqual(status, 75)
	}

	/// An answer cut before its last byte is still whole.
	func testTheLastByteOfAnAnswerWaitsForItsOwnWrite() throws {
		let whole = try writes(taking: nil)
		XCTAssertEqual(whole.count, 1)
		XCTAssertEqual(try writes(taking: whole[0] - 1), [whole[0], 1])
	}

	/// The sizes of the writes of a role that refuses, the first of which takes only `taken` bytes.
	private func writes(taking taken: Int?) throws -> [Int] {
		let input = makePipe(), output = makePipe()
		let request = try JSONSerialization.data(withJSONObject: ["version": 1, "url": "http://127.0.0.1:1/a", "method": "GET",
			"headers": [[String]](), "timeout": NSNull(), "idle_timeout": 5, "direct": true] as [String: Any])
		_ = request.withUnsafeBytes { Darwin.write(input.write, $0.baseAddress!, request.count) }
		dup2(input.read, STDIN_FILENO)
		Darwin.close(input.write)
		ends.removeAll { $0 == input.write }
		dup2(output.write, STDOUT_FILENO)
		var sizes: [Int] = []
		let status = SystemAnswer.during({ answers in
			answers.give(.write, when: { $0.number == STDOUT_FILENO }, .before { sizes.append($0.size) })
			if let taken { answers.give(.write, at: 1...1, when: { $0.number == STDOUT_FILENO }, .value(taken)) }
		}) { _ in role(budget: "none") }
		XCTAssertEqual(status, 78, "no policy lies beside a test program")
		return sizes
	}
}
#endif
