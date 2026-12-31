// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SystemCalls.swift

// ==============================================================================
// MODULE: System Calls
// DESCRIPTION:
// Lets a copy of the test process answer the system's calls itself: a write to the
// disk that fails, a file that is replaced between two looks, a user who is another
// one the second time. What a race or a broken disk would do once in a million runs
// is then done at that very call, in every run. Only Linux hands a program its own
// calls, and never takes that back: so this lives in a room (AdministratorRoom), whose
// process ends with the test.
// ==============================================================================

import Darwin
import Foundation
import XCTest

/// One call of the system, by its number on this processor.
struct SystemCall: Hashable {
	let number: Int
	static let read = SystemCall(number: 0), write = SystemCall(number: 1), close = SystemCall(number: 3), poll = SystemCall(number: 7)
	static let lseek = SystemCall(number: 8), pread = SystemCall(number: 17), dup2 = SystemCall(number: 33), getpid = SystemCall(number: 39)
	static let connect = SystemCall(number: 42), accept = SystemCall(number: 43), sendto = SystemCall(number: 44), recvfrom = SystemCall(number: 45)
	static let sendmsg = SystemCall(number: 46), recvmsg = SystemCall(number: 47), bind = SystemCall(number: 49), listen = SystemCall(number: 50)
	static let getsockname = SystemCall(number: 51), getpeername = SystemCall(number: 52), setsockopt = SystemCall(number: 54)
	static let getsockopt = SystemCall(number: 55), wait4 = SystemCall(number: 61), kill = SystemCall(number: 62), fcntl = SystemCall(number: 72)
	static let flock = SystemCall(number: 73), fsync = SystemCall(number: 74), ftruncate = SystemCall(number: 77), rename = SystemCall(number: 82)
	static let mkdir = SystemCall(number: 83), rmdir = SystemCall(number: 84), unlink = SystemCall(number: 87), chmod = SystemCall(number: 90)
	static let fchmod = SystemCall(number: 91), fchown = SystemCall(number: 93), getuid = SystemCall(number: 102), geteuid = SystemCall(number: 107)
	static let waitid = SystemCall(number: 247), openat = SystemCall(number: 257), mkdirat = SystemCall(number: 258), fchownat = SystemCall(number: 260)
	/// The C library's look at an open file, then its look at a file by its name (stat, lstat and fstatat alike).
	static let fstat = SystemCall(number: 5), stat = SystemCall(number: 262)
	static let unlinkat = SystemCall(number: 263), renameat = SystemCall(number: 264), fchmodat = SystemCall(number: 268), accept4 = SystemCall(number: 288)
	static let renameat2 = SystemCall(number: 316)

	enum Answer {
		/// The system answers.
		case usual
		/// The call answers this, and the system never hears of it.
		case gives(Int)
		/// The call fails with this error number.
		case fails(Int32)
	}
}

#if os(Linux) && arch(x86_64)
/// A door to the system of this file's own, the only one left open: it answers what the kernel does, -number for an error.
private let door: UnsafeMutableRawPointer = {
	// The seven arguments of C go where the kernel wants them; then `syscall` and `ret`.
	let code: [UInt8] = [0x48, 0x89, 0xf8, 0x48, 0x89, 0xf7, 0x48, 0x89, 0xd6, 0x48, 0x89, 0xca, 0x4d, 0x89, 0xc2, 0x4d, 0x89, 0xc8,
		0x4c, 0x8b, 0x4c, 0x24, 0x08, 0x0f, 0x05, 0xc3]
	let page = mmap(nil, code.count, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0)!
	precondition(page != MAP_FAILED, "no page for the door: \(errno)")
	page.copyMemory(from: code, byteCount: code.count)
	return page
}()
/// Where the kernel says that a call through the door comes from: just after its `syscall`.
private let doorstep = UInt64(UInt(bitPattern: door)) + 25
private typealias Call = @convention(c) (Int, Int, Int, Int, Int, Int, Int) -> Int
private let call = unsafeBitCast(door, to: Call.self)

private struct Rule { var code: UInt16, whenTrue: UInt8, whenFalse: UInt8, value: UInt32 }
private struct Rules { var count: UInt16, first: UnsafePointer<Rule> }

private var answer: ((SystemCall, [Int]) -> SystemCall.Answer)?
private var isAnswering = false

/// The signal of a call that the rules hold back: the answer takes the place of the system's.
private let hear: @convention(c) (Int32, UnsafeMutablePointer<siginfo_t>?, UnsafeMutableRawPointer?) -> Void = { _, _, context in
	let error = errno
	// The registers of the program at its call, in the order of the kernel's own list.
	let registers = (context! + MemoryLayout<ucontext_t>.offset(of: \.uc_mcontext)!).assumingMemoryBound(to: Int.self)
	let result = 13, arguments = [8, 9, 12, 2, 0, 1].map { registers[$0] }, number = registers[result]
	var given = SystemCall.Answer.usual
	if !isAnswering, let answer {
		isAnswering = true
		given = answer(SystemCall(number: number), arguments)
		isAnswering = false
	}
	switch given {
	case .gives(let value): registers[result] = value
	case .fails(let code): registers[result] = -Int(code)
	case .usual: registers[result] = call(number, arguments[0], arguments[1], arguments[2], arguments[3], arguments[4], arguments[5])
	}
	errno = error
}
#endif

extension AdministratorRoom {
	/// From here to its end, this process answers these calls itself. What the answer calls goes to the system.
	/// - Parameters:
	///   - calls: The calls to answer; asked once in the life of a room.
	///   - given: Told the call and its arguments as the kernel gets them; it may change the world before `.usual`.
	func answers(_ calls: [SystemCall], _ given: @escaping (SystemCall, [Int]) -> SystemCall.Answer) {
		#if os(Linux) && arch(x86_64)
		answer = given
		var action = sigaction()
		action.__sigaction_handler.sa_sigaction = hear
		// A call made while answering comes here too.
		action.sa_flags = Int32(SA_SIGINFO) | Int32(SA_NODEFER)
		check(sigaction(SIGSYS, &action, nil) == 0, "the signal is heard")
		let load: UInt16 = 0x20, equals: UInt16 = 0x15, end: UInt16 = 0x06
		let allowed: UInt32 = 0x7fff_0000, held: UInt32 = 0x0003_0000, count = UInt8(calls.count)
		var rules = [Rule(code: load, whenTrue: 0, whenFalse: 0, value: 0)]
		for (index, one) in calls.enumerated() {
			rules.append(Rule(code: equals, whenTrue: count - UInt8(index), whenFalse: 0, value: UInt32(one.number)))
		}
		rules += [
			Rule(code: end, whenTrue: 0, whenFalse: 0, value: allowed),
			Rule(code: load, whenTrue: 0, whenFalse: 0, value: 12),
			Rule(code: equals, whenTrue: 0, whenFalse: 3, value: UInt32(doorstep >> 32)),
			Rule(code: load, whenTrue: 0, whenFalse: 0, value: 8),
			Rule(code: equals, whenTrue: 0, whenFalse: 1, value: UInt32(truncatingIfNeeded: doorstep)),
			Rule(code: end, whenTrue: 0, whenFalse: 0, value: allowed),
			Rule(code: end, whenTrue: 0, whenFalse: 0, value: held)
		]
		let control = 157, giveUpRights = 38, filter = 22
		let set = rules.withUnsafeBufferPointer { list -> [Int] in
			var all = Rules(count: UInt16(list.count), first: list.baseAddress!)
			return withUnsafePointer(to: &all) { [call(control, giveUpRights, 1, 0, 0, 0, 0), call(control, filter, 2, Int(bitPattern: $0), 0, 0, 0)] }
		}
		equal(set, [0, 0], "the calls are held back")
		#endif
	}
}
