// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreServiceAnswersTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Service Answers Tests
// DESCRIPTION:
// The Core's service file and its process are looked at on a system that answers
// as the test says: each thing that tells one file from another counts alone, a
// protection that cannot be read is none, and only a process has a number.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreServiceAnswersTests: XCTestCase {
	private typealias ServiceFile = OwnedRuntimeCoreServicePlist
	private typealias Failure = OwnedRuntimeInstallFailure

	private static let changes: [(String, (inout stat) -> Void)] = [
		("its volume", { $0.st_dev += 1 }), ("its number", { $0.st_ino += 1 }), ("its size", { $0.st_size += 1 }),
		("the second it was written", { $0.st_mtimespec.tv_sec += 1 }), ("the moment it was written", { $0.st_mtimespec.tv_nsec ^= 1 }),
		("the second it changed", { $0.st_ctimespec.tv_sec += 1 }), ("the moment it changed", { $0.st_ctimespec.tv_nsec ^= 1 }),
		("its names", { $0.st_nlink = 2 }), ("its rights", { $0.st_mode |= 0o020 }),
		("its kind", { $0.st_mode = $0.st_mode & 0o7777 | mode_t(S_IFIFO) })
	]

	func testEachThingThatTellsAFileFromAnotherCountsAlone() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let file = try OwnedRuntimeFixtureDirectory.create().appendingPathComponent("service.plist")
			try Data("service".utf8).write(to: file)
			room.equal(chmod(file.path, 0o644), 0, "its rights")
			var number = -1, change: ((inout stat) -> Void)?, isUnreadable = false
			room.answers([.openat, .fstat, .fcntl]) { call, arguments in
				if call == .openat {
					guard let name = UnsafePointer<CChar>(bitPattern: arguments[1]).map({ String(cString: $0) }), name == "service.plist" else { return .usual }
					number = Int(Darwin.openat(Int32(truncatingIfNeeded: arguments[0]), name, Int32(truncatingIfNeeded: arguments[2])))
					return number < 0 ? .fails(errno) : .gives(number)
				}
				guard arguments[0] == number else { return .usual }
				if call == .fcntl { return isUnreadable && arguments[1] == Int(F_GETFD) ? .fails(EBADF) : .usual }
				var value = stat()
				guard let change, fstat(Int32(number), &value) == 0 else { return .usual }
				change(&value)
				UnsafeMutablePointer<stat>(bitPattern: arguments[1])?.pointee = value
				return .gives(0)
			}
			let held = try ServiceFile.fixture(file: file)
			for (what, one) in Self.changes {
				change = one
				room.equal(room.refusal { try held.verify() } as? Failure, .protection, what)
			}
			change = nil
			isUnreadable = true
			room.equal(room.refusal { try held.verify() } as? Failure, .protection, "its protection cannot be read")
			isUnreadable = false
			room.check(room.refusal { try held.verify() } == nil, "it is the same file again")
		}
	}

	/// 0 and -1 mean a group of processes elsewhere: the system is not even asked about them.
	func testOnlyANumberOfAProcessIsAskedAbout() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let opensAProcess = SystemCall(number: 434)
			var asked: [Int] = []
			room.answers([opensAProcess]) { _, arguments in
				asked.append(arguments[0])
				return .gives(Int(Darwin.open("/dev/null", O_RDONLY)))
			}
			for process in [pid_t(-1), 0, 1] {
				room.equal(OwnedRuntimeCoreExitObservation.attach(process: process) != nil, process == 1, "process \(process)")
			}
			room.equal(asked, [1], "asked about")
		}
	}
}
#endif
