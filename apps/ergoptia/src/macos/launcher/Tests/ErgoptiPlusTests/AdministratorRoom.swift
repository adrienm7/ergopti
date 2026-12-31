// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/AdministratorRoom.swift

// ==============================================================================
// MODULE: Administrator Room
// DESCRIPTION:
// Runs a part of a test as the administrator, with nothing of the computer in
// reach. A copy of the test process becomes user 0 of a room of its own, whose
// whole disk is one throwaway folder that belongs to it: what only root may do is
// then really done, by a real root, on real files. Only Linux gives such a room to
// an ordinary user; elsewhere the test says that it was skipped. It proves nothing
// about the root of a Mac, which also has flags, access lists and System Integrity
// Protection to answer to.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

#if os(Linux)
@_silgen_name("fork") private func copyOfThisProcess() -> pid_t
@_silgen_name("unshare") private func leaveTheComputer(_ parts: Int32) -> Int32
@_silgen_name("mount") private func show(_ source: UnsafePointer<CChar>, _ place: UnsafePointer<CChar>, _ kind: UnsafePointer<CChar>?,
	_ flags: UInt, _ data: UnsafeRawPointer?) -> Int32
#endif

struct AdministratorRoom {
	private let answers: Int32

	/// Notes what does not hold; XCTest's own checks are lost with the copy of the process.
	func check(_ holds: Bool, _ what: String, line: UInt = #line) {
		if !holds { say("line \(line): \(what)") }
	}
	func equal<Value: Equatable>(_ found: Value, _ expected: Value, _ what: String, line: UInt = #line) {
		check(found == expected, "\(what): \(found) instead of \(expected)", line: line)
	}
	/// What the work threw, or nil.
	func refusal<Value>(_ work: () throws -> Value) -> Error? { do { _ = try work(); return nil } catch { return error } }
	private func say(_ text: String) { _ = (text + "\n").withCString { Darwin.write(answers, $0, strlen($0)) } }

	/// Shows a file or folder of the system in place of one of the room. The system's own files belong to nobody
	/// here: they are how the room meets something that is not root's.
	func borrow(_ source: String, at place: String) {
		#if os(Linux)
		check(show(source, place, nil, 0x1000, nil) == 0, "\(source) shown at \(place)")
		#endif
	}

	enum Resident {
		/// User 0 of the room, whose disk is a folder of its own.
		case administrator
		/// The same user on the same disk: only the process is a copy, which ends with the test.
		case sameUser
	}

	/// Runs the work in a process that is number 1, as the one that starts every other: a first process of a room in
	/// this one, which only sees itself. Needs `.administrator`.
	func asFirstProcess(_ work: () throws -> Void) {
		#if os(Linux)
		check(leaveTheComputer(0x2000_0000) == 0, "numbers of its own")
		let copy = copyOfThisProcess()
		if copy == 0 {
			check(setpgid(0, 0) == 0 && show("proc", "/proc", "proc", 0, nil) == 0 && getpid() == 1, "the first process")
			do { try OwnedRuntimeFixtureCode.renew(); try work() } catch { say("threw \(error)") }
			_exit(0)
		}
		var status: Int32 = -1
		check(waitpid(copy, &status, 0) == copy && status == 0, "the first process ended by itself: \(status)")
		#endif
	}

	/// Runs the body in a room of its own and reports each check that did not hold.
	/// - Parameters:
	///   - resident: Who does it.
	///   - file: The test's file.
	///   - line: The line of the test that asked.
	///   - body: What the administrator does. Its disk holds only `/tmp` and, where it always is, the folder of the
	///     running program: the launcher looks for its own code. The disk is removed afterwards.
	static func run(as resident: Resident = .administrator, file: StaticString = #filePath, line: UInt = #line, _ body: (AdministratorRoom) throws -> Void) throws {
		#if os(Linux)
		var template = Array((NSTemporaryDirectory() + "/administrator-room-XXXXXX").utf8CString)
		let disk = String(cString: try XCTUnwrap(mkdtemp(&template)))
		defer { try? FileManager.default.removeItem(atPath: disk) }
		XCTAssertEqual(Darwin.chmod(disk, 0o755), 0)
		for folder in ["tmp", "proc", "dev", ".new", ".work"] { XCTAssertEqual(Darwin.mkdir(disk + "/" + folder, 0o755), 0) }
		for device in devices { XCTAssertTrue(FileManager.default.createFile(atPath: disk + device, contents: nil)) }
		let bundle = URL(fileURLWithPath: try FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")).deletingLastPathComponent()
		let program = bundle.deletingLastPathComponent().path
		try FileManager.default.createDirectory(atPath: disk + program, withIntermediateDirectories: true)
		// What the launcher's code reads once for its whole process is read out here, by a first use of it: a room may
		// have nothing to read, or answer the reads itself.
		_ = OwnedRuntimePublisherRefusal.closedDetail(disk)
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(Darwin.pipe(&ends), 0)
		let user = getuid(), group = getgid(), copy = copyOfThisProcess()
		if copy == 0 {
			Darwin.close(ends[0])
			let room = AdministratorRoom(answers: ends[1])
			if resident == .sameUser ? Darwin.setenv("TMPDIR", disk, 1) == 0 : enter(disk, program: program, user: user, group: group) {
				do { try OwnedRuntimeFixtureCode.renew(); try body(room); room.say("done") } catch { room.say("threw \(error)") }
			} else { room.say("no room: \(String(cString: strerror(errno)))") }
			_exit(0)
		}
		Darwin.close(ends[1])
		let told = FileHandle(fileDescriptor: ends[0], closeOnDealloc: true).readDataToEndOfFile()
		var status: Int32 = 0
		while waitpid(copy, &status, 0) < 0 && errno == EINTR {}
		XCTAssertEqual(String(decoding: told, as: UTF8.self), "done\n", file: file, line: line)
		XCTAssertEqual(status, 0, "the administrator's copy of this process ended by itself", file: file, line: line)
		#else
		throw XCTSkip("only Linux gives an ordinary user a room where it is root, and a process its own system calls")
		#endif
	}

	#if os(Linux)
	/// Without a source of random numbers, every UUID of the room would be the same one.
	private static let devices = ["/dev/null", "/dev/urandom"]
	/// Leaves the parts of the computer for new ones, as user 0 of them.
	private static func takeRoom(_ parts: Int32, user: uid_t, group: gid_t) -> Bool {
		func tell(_ file: String, _ text: String) -> Bool {
			let opened = Darwin.open("/proc/self/" + file, O_WRONLY)
			defer { Darwin.close(opened) }
			return text.withCString { Darwin.write(opened, $0, strlen($0)) } == text.utf8.count
		}
		return leaveTheComputer(parts) == 0 && tell("setgroups", "deny") && tell("uid_map", "0 \(user) 1") && tell("gid_map", "0 \(group) 1")
	}
	/// Becomes user 0 of a new room, then takes the folder as its whole disk.
	private static func enter(_ disk: String, program: String, user: uid_t, group: gid_t) -> Bool {
		let newUser: Int32 = 0x1000_0000, newDisks: Int32 = 0x2_0000, sameWithAllBelow: UInt = 0x5000
		guard takeRoom(newUser | newDisks, user: user, group: group),
			// What the room writes there stays in the room: the next test starts from the same folder.
			show("overlay", disk + program, "overlay", 0, "lowerdir=\(program),upperdir=\(disk)/.new,workdir=\(disk)/.work") == 0,
			(["/proc"] + devices).allSatisfy({ show($0, disk + $0, nil, sameWithAllBelow, nil) == 0 }),
			Darwin.chroot(disk) == 0, Darwin.chdir("/") == 0 else { return false }
		umask(0o022)
		return setenv("TMPDIR", "/tmp", 1) == 0 && getuid() == 0 && geteuid() == 0
	}
	#endif
}
