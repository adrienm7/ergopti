// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportStageSystem.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report System
// DESCRIPTION:
// The system's answers to the administrator's helper, given by the test: one look
// that tells something else, one file opened in the place of another, one disk that
// did not keep the change. Each lasts as long as the test wants, so what happens
// between two calls is the same in every run.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportStageSystem {
	typealias Answer = SystemCall.Answer
	static let calls: [SystemCall] = [.stat, .fstat, .openat, .pread, .read, .fcntl, .fsync, .unlinkat, .getpid, listing]
	/// The call that lists a folder, which a Mac does not have.
	private static let listing = SystemCall(number: 217)
	/// The folders whose names were all told.
	private var told: Set<Int32> = []
	/// What a look at a file tells. The name is empty when the file is looked at by its number.
	var look: ((String, inout stat) -> Void)?
	/// The same, for the looks by number only.
	var lookAt: ((Int32, inout stat) -> Void)?
	/// How often a file without a name was asked for in a folder.
	private(set) var nameless = 0
	var open: ((String, Int32) -> Answer)?
	/// The number, how much is asked and from where.
	var read: ((Int32, Int, off_t) -> Answer)?
	/// A read of anything but a file of the stage: its number, where the text goes and its size.
	var hear: ((Int32, UnsafeMutableRawPointer, Int) -> Answer)?
	/// What a folder holds, asked by its number: the names to tell instead, or none for the system's answer.
	var list: ((Int32) -> [String]?)?
	var control: ((Int32, Int32, Int) -> Answer)?
	var keep: (() -> Answer)?
	/// Called once this name is removed.
	var removed: ((String) -> Void)?
	var process: (() -> Answer)?
	/// Every look answers, then says that it failed.
	var failing = false
	/// Every other call.
	var other: ((SystemCall, [Int]) -> Answer)?
	/// The calls of a connection, which `other` answers.
	static let connection: [SystemCall] = [.connect, .poll, .getsockopt, .write, .close, SystemCall(number: 41)]

	func answer(_ call: SystemCall, _ arguments: [Int]) -> Answer {
		let number = Int32(truncatingIfNeeded: arguments[0])
		let text = { (position: Int) in UnsafePointer<CChar>(bitPattern: arguments[position]).map { String(cString: $0) } ?? "" }
		switch call {
		case .stat, .fstat:
			if call == .stat && text(1).isEmpty { nameless += 1 }
			if look == nil && (failing || lookAt != nil && call == .fstat) { look = { _, _ in } }
			guard let look, let answer = UnsafeMutablePointer<stat>(bitPattern: arguments[call == .fstat ? 1 : 2]) else { return .usual }
			let named = call == .stat, name = named ? text(1) : ""
			let status = named ? fstatat(number, name, answer, Int32(truncatingIfNeeded: arguments[3])) : fstat(number, answer)
			if status != 0 { return .fails(errno) }
			look(name, &answer.pointee)
			if !named { lookAt?(number, &answer.pointee) }
			return failing ? .fails(EIO) : .gives(0)
		case .openat: return open?(text(1), Int32(truncatingIfNeeded: arguments[2])) ?? .usual
		case .pread: return read?(number, arguments[2], off_t(arguments[3])) ?? .usual
		case .read:
			guard let hear, let buffer = UnsafeMutableRawPointer(bitPattern: arguments[1]) else { return .usual }
			return hear(number, buffer, arguments[2])
		case .fcntl: return control?(number, Int32(truncatingIfNeeded: arguments[1]), arguments[2]) ?? .usual
		case .fsync: return keep?() ?? .usual
		case .getpid: return process?() ?? .usual
		case Self.listing:
			if told.remove(number) != nil { return .gives(0) }
			guard let names = list?(number), let buffer = UnsafeMutableRawPointer(bitPattern: arguments[1]) else { return .usual }
			told.insert(number)
			return .gives(Self.write(names, to: UnsafeMutableRawBufferPointer(start: buffer, count: arguments[2])))
		case .unlinkat:
			guard let removed else { return .usual }
			let name = text(1)
			if unlinkat(number, name, Int32(truncatingIfNeeded: arguments[2])) != 0 { return .fails(errno) }
			removed(name)
			return .gives(0)
		default: return other?(call, arguments) ?? .usual
		}
	}
	/// The names as the system writes them: a number, a place and the whole length, then the kind and the name.
	private static func write(_ names: [String], to buffer: UnsafeMutableRawBufferPointer) -> Int {
		var end = 0
		for name in names {
			let length = (19 + name.utf8.count + 1 + 7) / 8 * 8
			precondition(end + length <= buffer.count)
			for index in end..<end + length { buffer[index] = 0 }
			buffer.storeBytes(of: UInt64(1), toByteOffset: end, as: UInt64.self)
			buffer.storeBytes(of: UInt16(length), toByteOffset: end + 16, as: UInt16.self)
			for (index, byte) in name.utf8.enumerated() { buffer[end + 19 + index] = byte }
			end += length
		}
		return end
	}
	/// Every answer is the system's own again.
	func usual() {
		failing = false
		(look, lookAt, list, open, read, hear, control, keep, removed, process, other) = (nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil)
	}

	static func inode(_ number: Int32) -> ino_t { var value = stat(); return fstat(number, &value) == 0 ? value.st_ino : 0 }

	/// Runs the body in a copy of this process whose system is this one.
	static func run(also more: [SystemCall] = [], file: StaticString = #filePath, line: UInt = #line,
					_ body: @escaping (AdministratorRoom, VHIDReportStageSystem) throws -> Void) throws {
		try AdministratorRoom.run(as: .sameUser, file: file, line: line) { room in
			let system = VHIDReportStageSystem()
			room.answers(calls + more) { call, arguments in system.answer(call, arguments) }
			try body(room, system)
		}
	}
}
#endif
