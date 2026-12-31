// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeSystemRules.swift

// ==============================================================================
// MODULE: Owned Runtime System Rules
// DESCRIPTION:
// What the system answers to the helper inside a room, one rule at a time: the
// n-th call of a kind fails, or something happens just before a call. A whole step
// is then tried again with each of its calls failing in turn.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
@testable import ErgoptiPlus

final class OwnedRuntimeSystemRules {
	typealias Answer = SystemCall.Answer
	private let room: AdministratorRoom
	/// The answer to each call, until the next rule.
	var rule: (SystemCall, [Int]) -> Answer = { _, _ in .usual }

	init(_ room: AdministratorRoom, _ calls: [SystemCall]) {
		self.room = room
		room.answers(calls) { [self] in rule($0, $1) }
	}

	/// The name a call was given, when it takes one after its folder.
	static func name(_ arguments: [Int]) -> String { UnsafePointer<CChar>(bitPattern: arguments[1]).map { String(cString: $0) } ?? "" }
	/// Whether this number is open.
	static func isOpen(_ number: Int) -> Bool { fcntl(Int32(number), F_GETFD) != -1 }
	/// Answers the look at an open file as the system does, but on another volume.
	static func onAnotherVolume(_ arguments: [Int]) -> Answer {
		guard let value = UnsafeMutablePointer<stat>(bitPattern: arguments[1]), fstat(Int32(arguments[0]), value) == 0 else { return .fails(EFAULT) }
		value.pointee.st_dev += 1
		return .gives(0)
	}

	/// Runs the work while this call fails at this turn, and answers how many of it were made. A number that could
	/// not be closed is gone all the same, as on a disk that failed.
	func run(_ call: SystemCall, failingAt turn: Int?, _ work: () throws -> Void) rethrows -> Int {
		var made = 0
		rule = { asked, arguments in
			guard asked == call else { return .usual }
			defer { made += 1 }
			guard made == turn else { return .usual }
			if call == .close { Darwin.close(Int32(arguments[0])) }
			return .fails(EIO)
		}
		defer { rule = { _, _ in .usual } }
		try work()
		return made
	}
	/// Tries a step with each of its calls of this kind failing in turn: none may pass for a success.
	/// - Parameters:
	///   - calls: How many the step owes: fewer would leave something unasked. Nil when it is not told.
	///   - last: How many calls at the end are only the farewell of what was already done.
	///   - step: Makes the step anew, ready to be tried; it answers whether it succeeded.
	func everyFailure(of call: SystemCall, _ what: String, calls: Int? = nil, last: Int = 0, line: UInt = #line, step: () throws -> () -> Bool) throws {
		// The first time, a program may read what it needs only once: those calls are not the step's.
		var works = try step()()
		let good = try step(), made = run(call, failingAt: nil) { works = good() }
		room.check(works, "\(what) without any failure", line: line)
		room.check(made > last, "\(what): \(made) calls", line: line)
		if let calls { room.equal(made, calls, "\(what): calls", line: line) }
		for turn in 0..<max(made - last, 0) {
			let tried = try step()
			_ = run(call, failingAt: turn) { works = tried() }
			room.check(!works, "\(what): failure \(turn + 1) of \(made) passed for a success", line: line)
		}
	}
}
#endif
