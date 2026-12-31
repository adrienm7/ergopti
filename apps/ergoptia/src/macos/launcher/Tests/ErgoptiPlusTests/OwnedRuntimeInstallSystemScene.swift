// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallSystemScene.swift

// ==============================================================================
// MODULE: Owned Runtime Install System Scene
// DESCRIPTION:
// Repeats one step of an install, and at each repetition lets one more of its
// system calls end otherwise: it fails, it does only a part of the work, or it
// shows a file that differs in one single thing.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// The one thing in which a look at a file answers something else.
enum OwnedRuntimeLookChange: CaseIterable {
	case volume, number, kind, rights, links, account, group, size, written, changed

	/// - Parameter look: The answer of the system, laid out as on this processor.
	fileprivate func apply(to look: UnsafeMutablePointer<stat>) {
		func later(_ offset: Int) {
			let second = UnsafeMutableRawPointer(look).advanced(by: offset)
			second.storeBytes(of: second.load(as: Int.self) + 1, as: Int.self)
		}
		switch self {
		case .volume: look.pointee.st_dev += 1
		case .number: look.pointee.st_ino += 1
		case .kind: look.pointee.st_mode ^= mode_t(S_IFDIR) ^ mode_t(S_IFREG)
		case .rights: look.pointee.st_mode ^= 0o002
		case .links: look.pointee.st_nlink += 1
		case .account: look.pointee.st_uid += 1
		case .group: look.pointee.st_gid += 1
		case .size: look.pointee.st_size += 1
		case .written: later(96)
		case .changed: later(112)
		}
	}
}

extension SystemCall {
	/// Reads or sets a limit of the process.
	static let limits = SystemCall(number: 302)
	/// Lists a folder.
	static let listing = SystemCall(number: 217)
}

final class OwnedRuntimeInstallSystemScene {
	typealias Step = () throws -> Void
	private let room: AdministratorRoom
	private var watched: Set<SystemCall> = [], count = 0, chosen: Int? = -1
	private var turn: (SystemCall, [Int]) -> SystemCall.Answer = { _, _ in .usual }
	private(set) var last: SystemCall?
	private static let calls: [SystemCall] = [.read, .write, .close, .lseek, .pread, .fcntl, .flock, .fsync, .fchmod, .fstat, .stat, .openat,
		.mkdirat, .unlinkat, .renameat2, .limits, .listing, .getuid, .geteuid]
	/// Every call a step may meet that can fail; giving a number back is apart.
	static let fallible = Set(calls).subtracting([.close, .limits, .listing, .getuid, .geteuid])

	init(_ room: AdministratorRoom) {
		self.room = room
		room.answers(Self.calls) { [self] call, arguments in
			// The owners look by name from a folder they hold; a whole path is a question of Foundation's own.
			guard watched.contains(call), call != .stat || Int32(truncatingIfNeeded: arguments[0]) != AT_FDCWD else { return .usual }
			defer { count += 1 }
			guard chosen == nil || count == chosen else { return .usual }
			last = call
			return turn(call, arguments)
		}
	}
	/// Runs one step while its chosen call, counted among these, ends otherwise; all of them without an index.
	/// - Returns: How the step ended, and whether it came as far as that call.
	func run(_ calls: Set<SystemCall>, at index: Int? = nil, _ step: Step, turn: @escaping (SystemCall, [Int]) -> SystemCall.Answer)
		-> (cause: String, met: Bool) {
		(count, chosen, last, self.turn) = (0, index, nil, turn)
		watched = calls
		let cause = installCause(step)
		watched = []
		return (cause, count > index ?? 0)
	}
	/// How many of these calls a piece of work makes.
	func number(of calls: Set<SystemCall>, in work: Step) -> Int {
		_ = run(calls, at: -1, work) { _, _ in .usual }
		return count
	}
	/// Repeats a step, one call further each time, until it is through.
	/// - Parameters:
	///   - leaves: Whether a refused step may leave more or fewer files open than before.
	///   - last: How many calls are followed; all of them without it.
	///   - prepare: Makes everything anew, and answers the step.
	private func each(_ calls: Set<SystemCall>, _ what: String, leaves: Bool = true, upTo last: Int? = nil, _ prepare: () throws -> Step,
		turn: @escaping (SystemCall, [Int]) -> SystemCall.Answer, _ judge: (Int, String) -> Void) throws {
		// What is made once in a process is made now.
		_ = run(calls, at: -1, try prepare()) { _, _ in .usual }
		for index in 0..<(last ?? 5_000) {
			let step = try prepare(), files = openFiles()
			let (cause, met) = run(calls, at: index, step, turn: turn)
			guard met else {
				room.equal(cause, "accepted", "\(what) with the usual answers")
				return room.check(index > 0, "\(what) asks something")
			}
			if !leaves { room.equal(openFiles(), files, "\(what) \(index): files left open") }
			judge(index, cause)
		}
		room.check(last != nil, "\(what) does not end")
	}
	/// Whatever the system refuses, the step says so and closes what it opened.
	/// - Parameter leaves: The owner of the step keeps or gives back files of its own.
	/// - Returns: The causes told, in the order of the calls.
	@discardableResult
	func refusesEveryFailure(_ what: String, leaves: Bool = false, _ prepare: () throws -> Step) throws -> [String] {
		var causes: [String] = []
		try each(Self.fallible, what, leaves: leaves, prepare, turn: { _, _ in .fails(EIO) }) { index, cause in
			causes.append(cause)
			room.check(cause != "accepted", "\(what): \(String(describing: last)) failed unnoticed, call \(index)")
		}
		return causes
	}
	/// How a step ends when a file is closed just after a look at it by its number, for each of these looks.
	func closingAfterEachLook(_ what: String, _ prepare: () throws -> Step) throws -> [String] {
		var causes: [String] = []
		try each([.fstat], what, prepare, turn: { _, arguments in
			guard let look = UnsafeMutablePointer<stat>(bitPattern: arguments[1]), fstat(Int32(arguments[0]), look) == 0 else { return .fails(errno) }
			Darwin.close(Int32(arguments[0]))
			return .gives(0)
		}) { _, cause in causes.append(cause) }
		return causes
	}
	/// The name a call was given, where it takes a folder and a name.
	static func name(_ arguments: [Int]) -> String { UnsafePointer<CChar>(bitPattern: arguments[1]).map { String(cString: $0) } ?? "" }
	/// Standard input is given back just before each opening in turn: number 0 is one like the others.
	func takesNumberZero(_ what: String, _ prepare: () throws -> Step) throws {
		let null = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(null) }
		try each([.openat], what, { dup2(null, 0); return try prepare() }, turn: { _, _ in Darwin.close(0); return .usual }) { index, cause in
			room.equal(cause, "accepted", "\(what): opening \(index)")
		}
	}
	/// Which looks at a file may show this change without a refusal, from the first one.
	/// - Parameter last: How many looks are followed; all of them without it.
	func overlooked(_ change: OwnedRuntimeLookChange, _ what: String, upTo last: Int? = nil, _ prepare: () throws -> Step) throws -> [Int] {
		var missed: [Int] = []
		try each([.fstat, .stat], "\(what) \(change)", upTo: last, prepare, turn: Self.showing(change)) { index, cause in
			if cause == "accepted" { missed.append(index) }
		}
		return missed
	}
	/// How a step ends when one of its looks shows this change.
	func changing(_ change: OwnedRuntimeLookChange, at index: Int, _ step: Step) -> String {
		run([.fstat, .stat], at: index, step, turn: Self.showing(change)).cause
	}
	/// The answer to a look that shows this change.
	static func showing(_ change: OwnedRuntimeLookChange) -> (SystemCall, [Int]) -> SystemCall.Answer {
		{ call, arguments in looking(call, arguments, change.apply(to:)) }
	}
	/// The system's own answer to a look, by number or by name, with something changed in it.
	static func looking(_ call: SystemCall, _ arguments: [Int], _ edit: (UnsafeMutablePointer<stat>) -> Void) -> SystemCall.Answer {
		let byName = call == .stat
		guard let look = UnsafeMutablePointer<stat>(bitPattern: arguments[byName ? 2 : 1]) else { return .usual }
		let answer = byName ? fstatat(Int32(truncatingIfNeeded: arguments[0]), UnsafePointer<CChar>(bitPattern: arguments[1])!, look,
			Int32(arguments[3])) : fstat(Int32(arguments[0]), look)
		guard answer == 0 else { return .fails(errno) }
		edit(look)
		return .gives(0)
	}
	/// How many of the first numbers are open.
	private func openFiles() -> Int { (0..<400).filter { fcntl($0, F_GETFD) != -1 }.count }
}
#endif
