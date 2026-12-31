// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreServicePlistAdministratorTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Service Plist Administrator Tests
// DESCRIPTION:
// The service file as the real administrator holds it: by default only root's own
// file in root's own folder is held, and another file shown under its name is not
// the one that was read.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreServicePlistAdministratorTests: XCTestCase {
	private typealias ServiceFile = OwnedRuntimeCoreServicePlist

	private static func file() throws -> URL {
		let file = URL(fileURLWithPath: "/Library/LaunchDaemons/service.plist")
		try OwnedRuntimeHelperFixture.write("service", to: file)
		return file
	}

	func testRootsOwnFileIsHeld() throws {
		try AdministratorRoom.run { room in
			let file = try Self.file()
			let held = try ServiceFile(file: file)
			room.equal(held.bytes, Data("service".utf8), "read")
			room.check(room.refusal { try held.verify() } == nil, "still the same")
			room.check(held.retire(), "given back")
		}
	}

	#if os(Linux)
	/// The same number, but on another volume: another file.
	func testAFileOfTheSameNumberOnAnotherVolumeIsNotTheOneRead() throws {
		try AdministratorRoom.run { room in
			let file = try Self.file()
			let held = try ServiceFile(file: file), other = try room.namesake(of: file.path)
			room.check(room.refusal { try held.verify() } == nil, "nothing has changed")
			room.check(room.lay(other, over: file.path), "laid over")
			room.equal(room.refusal { try held.verify() } as? OwnedRuntimeInstallFailure, .protection, "refused")
		}
	}

	/// The same bytes and the same dates, under its name and under its number: still another file.
	func testATwinIsNotTheOneRead() throws {
		for onAnotherVolume in [false, true] {
			try AdministratorRoom.run { room in
				let file = try Self.file()
				let twin = try room.twin(of: file.path, onAnotherVolume: onAnotherVolume)
				let held = try ServiceFile(file: file)
				var wanted = stat()
				room.equal(lstat(file.path, &wanted), 0, "lstat")
				let numbers = possibleDescriptors().filter { number in
					var value = stat()
					return fstat(number, &value) == 0 && value.st_ino == wanted.st_ino && value.st_dev == wanted.st_dev
				}
				room.equal(numbers.count, 1, "held once")
				let other = Darwin.open(twin, O_RDONLY)
				room.check(room.lay(twin, over: file.path), "laid over")
				room.equal(Darwin.dup2(other, numbers[0]), numbers[0], "dup2")
				room.equal(room.refusal { try held.verify() } as? OwnedRuntimeInstallFailure, .protection, "another volume: \(onAnotherVolume)")
			}
		}
	}
	#endif
}
#endif
