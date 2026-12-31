// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/AutomationQueryImageSystemAnswerTests.swift

// ==============================================================================
// MODULE: Automation Query Image System Answer Tests
// DESCRIPTION:
// The bridge of a Shortcuts question speaks only to the very program it runs from.
// Each look it takes at that file is changed alone here, and a child with a number
// that no child can have is never signaled.
// ==============================================================================

#if os(Linux)
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class AutomationQueryImageSystemAnswerTests: XCTestCase {
	private typealias Worker = OwnedAutomationQueryWorker
	private let system = OwnedAutomationQueryWorker.BridgeSystem()
	private var own = ""
	private let another: (inout stat) -> Void = { $0.st_ino += 1 }

	override func setUpWithError() throws { own = try FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe") }

	/// - Parameter looks: The looks at the file by its name and at the held one, counted from one, that show another file.
	private func looked<Value>(_ looks: [(AnsweredCall, Int)], _ body: () -> Value) -> Value {
		SystemAnswer.during({ answers in
			for (call, turn) in looks {
				answers.give(call, at: turn...turn, when: { [own] in call == .lstat ? $0.text == own : $0.place == own }, .status(another))
			}
		}) { _ in body() }
	}

	/// How often this program's own file is open: openFileCount leaves it out.
	private func openProgramCount() -> Int { (0..<min(getdtablesize(), 4096)).filter(isRunningProgram).count }

	/// One changed look, before, between or after the others, and the file is not this program's.
	func testEveryLookAtTheFileCounts() throws {
		let files = steadyOpenFileCount(), held = openProgramCount()
		XCTAssertTrue(looked([]) { system.image(own) != nil })
		for look in [(AnsweredCall.fstat, 1), (.lstat, 1), (.lstat, 2), (.fstat, 2), (.lstat, 3)] {
			XCTAssertTrue(looked([look]) { system.image(own) == nil }, "held at the look \(look)")
		}
		let image = try XCTUnwrap(system.image(own))
		XCTAssertTrue(looked([]) { image.current() })
		for look in [(AnsweredCall.fstat, 1), (.lstat, 1), (.lstat, 2), (.fstat, 2), (.lstat, 3)] {
			XCTAssertFalse(looked([look]) { image.current() }, "current at the look \(look)")
		}
		XCTAssertEqual(steadyOpenFileCount(), files)
		XCTAssertEqual(openProgramCount(), held + 1, "only the held one is open")
	}

	/// The same file with other bytes is not the same program.
	func testOtherBytesInTheSameFileAreAnotherProgram() throws {
		let image = try XCTUnwrap(system.image(own))
		var pieces: [Int] = []
		XCTAssertTrue(SystemAnswer.during({ [own] in $0.give(.foundationRead, when: { $0.place == own }, .before { pieces.append($0.size) }) }) { _ in image.current() })
		let first = try XCTUnwrap(pieces.first)
		XCTAssertFalse(SystemAnswer.during({ [own] in $0.give(.foundationRead, at: 1...1, when: { $0.place == own }, .value(first)) }) { _ in image.current() })
	}

	func testTheFirstDescriptorHoldsAnImageLikeAnyOther() {
		let former = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 100), file = open(own, O_RDONLY | O_CLOEXEC)
		HeldDescriptor.replace(STDIN_FILENO, by: file)
		let isHeld = SystemAnswer.during({ [own] in $0.give(.open, at: 1...1, when: { $0.text == own }, .value(0)) }) { _ in system.image(own) != nil }
		HeldDescriptor.replace(STDIN_FILENO, by: former)
		XCTAssertTrue(isHeld)
		var closed: [Int32] = []
		XCTAssertTrue(SystemAnswer.during({ answers in
			answers.give(.open, when: { [own] in $0.text == own }, .error(EACCES))
			answers.give(.close, when: { $0.number < 0 }, .before { closed.append($0.number) })
		}) { _ in system.image("/absent") == nil && system.image(own) == nil })
		XCTAssertEqual(closed, [])
	}

	// ===============================
	// ===== 1.1) A child's file =====
	// ===============================

	/// A copy of this program that waits, or another program.
	private func child(_ program: String? = nil) throws -> pid_t {
		var number: pid_t = 0
		var arguments: [UnsafeMutablePointer<CChar>?] = [strdup("sleep"), strdup("30"), nil]
		defer { arguments.forEach { free($0) } }
		if let program {
			XCTAssertEqual(posix_spawn(&number, program, nil, nil, &arguments, environ), 0)
		} else {
			number = copyOfThisProgram()
			if number == 0 { while true { _ = pause() } }
		}
		XCTAssertGreaterThan(number, 0)
		return number
	}
	private func end(_ child: pid_t) {
		XCTAssertEqual(kill(child, SIGKILL), 0)
		XCTAssertEqual(waitpid(child, nil, 0), child)
	}

	func testAChildIsThatProgramOrNone() throws {
		let image = try XCTUnwrap(system.image(own)), copy = try child(), other = try child("/bin/sleep")
		defer { end(copy); end(other) }
		// The file the child runs is looked at under its own name, between the looks at the held one.
		var names = 0
		XCTAssertTrue(SystemAnswer.during({ [own] in $0.give(.lstat, when: { $0.text == own }, .before { _ in names += 1 }) }) { _ in image.matches(copy) })
		XCTAssertEqual(names, 7, "three before, the child's, three after")
		XCTAssertFalse(image.matches(getpid()), "it is not its own child")
		XCTAssertFalse(image.matches(other))
		for number: pid_t in [-1, 0, 1] { XCTAssertFalse(image.matches(number), "\(number)") }
		// Three looks at the name before the child, one at the file it runs, three after.
		for look in [(AnsweredCall.fstat, 1), (.lstat, 1), (.lstat, 4), (.fstat, 3), (.lstat, 5)] {
			XCTAssertFalse(looked([look]) { image.matches(copy) }, "the look \(look)")
		}
		// Another program under the name and the marks of this one.
		var mine = stat()
		XCTAssertEqual(lstat(own, &mine), 0)
		let place = try FileManager.default.destinationOfSymbolicLink(atPath: "/proc/\(other)/exe")
		XCTAssertFalse(SystemAnswer.during({ $0.give(.lstat, when: { $0.text == place }, .status { $0 = mine }) }) { _ in image.matches(other) })
	}

	// ===================================
	// ===== 1.2) A child's number =====
	// ===================================

	/// Starts a bridge whose guardian is said to have this number. Whether it then waits for good, and what it signaled.
	private func started(_ number: pid_t) -> (waits: Bool, signaled: Bool) {
		var system = Worker.BridgeSystem(), signaled = false
		let isOver = DispatchSemaphore(value: 0)
		var waits = false
		system.image = { _ in (current: { true }, matches: { _ in false }) }
		system.guardian.signal = { _, _ in signaled = true; return 0 }
		system.guardian.wait = { $0 }
		Thread.detachNewThread {
			SystemAnswer.during({ answers in
				answers.give(.fork, .value(Int(number)))
				// What the start of a child that is held asks: its stop, seen, then given back to it.
				answers.give(.waitpid, .after { asked, _ in asked.status?.pointee = 0x057f })
				answers.give(.trace, .value(0))
				answers.give(.kill, .value(0))
				answers.give(.write, when: { $0.number == STDOUT_FILENO }, .value(16))
				answers.give(.sleep, .before { _ in
					waits = true
					SystemAnswer.leave()
					isOver.signal()
					while true { _ = pause() }
				})
			}) { _ in _ = Worker.runBridge(arguments: ["/bin/sh", "--automation-query-worker", "discover", "19"], system) }
			isOver.signal()
		}
		XCTAssertEqual(isOver.wait(timeout: .now() + 10), .success)
		return (waits, signaled)
	}
	func testANumberThatNoChildHasIsNeverSignaled() {
		for number in [1, getpid()] {
			let bridge = started(number)
			XCTAssertTrue(bridge.waits, "\(number)")
			XCTAssertFalse(bridge.signaled, "\(number)")
		}
		let real = started(2)
		XCTAssertFalse(real.waits)
		XCTAssertTrue(real.signaled, "a child that is not this program is ended")
	}
}

@_silgen_name("fork") private func copyOfThisProgram() -> pid_t
#endif
