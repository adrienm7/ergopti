// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeLifecycleLockSystemTests.swift

// ==============================================================================
// MODULE: Owned Runtime Lifecycle Lock System Tests
// DESCRIPTION:
// The lifecycle lock when the system itself answers otherwise: a disk that cannot
// keep the new file, a file whose account changes, a journal that cannot be looked
// at, a helper that is root by one of its two users only.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeLifecycleLockSystemTests: XCTestCase {
	private typealias Lock = OwnedRuntimeServiceLifecycleLock
	private let lockName = ".runtime-service-lifecycle-lock"

	/// The lock is only taken once the disk says it kept the file and its folder's list.
	func testALockTheDiskDidNotKeepIsRefused() throws {
		for failing in 0..<3 {
			try AdministratorRoom.run(as: .sameUser) { room in
				let folder = try OwnedRuntimeFixtureDirectory.create()
				var asked = 0
				room.answers([.fsync]) { _, _ in
					defer { asked += 1 }
					return asked == failing ? .fails(EIO) : .usual
				}
				let refusal = room.refusal { try Lock.fixtureAcquire(parent: folder, exclusive: true, create: true) }
				room.equal(refusal as? OwnedRuntimeInstallFailure, failing < 2 ? .cleanupPending : nil, "failure \(failing)")
				room.equal(asked, min(failing + 1, 2), "asked")
			}
		}
	}

	/// The same file in another account's hands is not the lock any more.
	func testALockThatChangesHandsIsRefused() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let folder = try OwnedRuntimeFixtureDirectory.create()
			let held = try Lock.fixtureAcquire(parent: folder, exclusive: true, create: true)
			var lock = stat(), given = false
			room.equal(lstat(folder.path + "/" + self.lockName, &lock), 0, "looked at")
			room.answers([.fstat, .stat]) { call, arguments in
				guard given, let answer = UnsafeMutablePointer<stat>(bitPattern: arguments[call == .fstat ? 1 : 2]) else { return .usual }
				let looked = call == .fstat ? fstat(Int32(arguments[0]), answer)
					: fstatat(Int32(truncatingIfNeeded: arguments[0]), UnsafePointer(bitPattern: arguments[1])!, answer, Int32(arguments[3]))
				if looked == 0 && answer.pointee.st_ino == lock.st_ino { answer.pointee.st_uid += 1 }
				return looked == 0 ? .gives(0) : .fails(errno)
			}
			room.check(held.current(), "held")
			given = true
			room.check(!held.current(), "another account's now, under its number and its name")
			given = false
			room.check(held.current(), "given back")
		}
	}

	/// A file whose access list cannot be read is not known to have none.
	func testALockWhoseAccessListCannotBeReadIsRefused() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let folder = try OwnedRuntimeFixtureDirectory.create()
			let held = try Lock.fixtureAcquire(parent: folder, exclusive: true, create: true)
			let number = Mirror(reflecting: held).children.first { $0.label == "descriptor" }?.value as? Int32
			var unreadable = false
			// The list is asked for with this look at the number: this system has no other list to give.
			room.answers([.fcntl]) { _, arguments in
				unreadable && Int32(arguments[0]) == number && Int32(arguments[1]) == F_GETFD ? .fails(EIO) : .usual
			}
			room.check(held.current(), "no list")
			unreadable = true
			room.check(!held.current(), "an unknown list")
			unreadable = false
			room.check(held.current(), "no list again")
		}
	}

	/// Before its rights are set, a new lock is its owner's alone, whatever the process hides from its files.
	func testANewLockIsItsOwnersAloneUntilItsRightsAreSet() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let folder = try OwnedRuntimeFixtureDirectory.create()
			umask(0)
			var before: [mode_t] = []
			room.answers([.fchmod]) { _, arguments in
				var file = stat()
				if fstat(Int32(arguments[0]), &file) == 0 { before.append(file.st_mode & 0o7777) }
				return .usual
			}
			room.check(try Lock.fixtureAcquire(parent: folder, exclusive: true, create: true).current(), "held")
			room.equal(before, [0o600], "its first rights")
		}
	}

	/// A journal that cannot be looked at may be there: nothing is permitted.
	func testAJournalThatCannotBeLookedAtForbidsTheImages() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let folder = try OwnedRuntimeFixtureDirectory.create()
			let held = try Lock.fixtureAcquire(parent: folder, exclusive: true, create: true)
			var error = EACCES
			room.answers([.stat]) { _, arguments in
				let path = UnsafePointer<CChar>(bitPattern: arguments[1]).map { String(cString: $0) }
				return path == ".runtime-install-journal" ? .fails(error) : .usual
			}
			room.check(!held.permitsInstalledImages(), "no image")
			room.check(!held.permitsServiceProvision(), "no service")
			error = ENOENT
			room.check(held.permitsInstalledImages(), "no journal")
			room.check(held.permitsServiceProvision(), "no journal")
		}
	}

	/// Only root by both its users, on a folder of root's, may lend its lock to remove the stage.
	func testOnlyRootOnItsOwnFolderRemovesItsStage() throws {
		try AdministratorRoom.run { room in
			let helper = try OwnedRuntimeLifecycleLockAdministratorTests.Helper()
			guard let held = Lock.acquireExclusive(helper.site) else { return room.check(false, "root takes the lock") }
			let folder = URL(fileURLWithPath: "/tmp/locks")
			room.equal(Darwin.mkdir(folder.path, 0o755), 0, "mkdir")
			let ordinary = try Lock.fixtureAcquire(parent: folder, exclusive: true, create: true)
			room.equal(room.refusal { try ordinary.withBootstrapStageRemoval { _ in } } as? OwnedRuntimeInstallFailure, .principal, "not a folder of root's")
			var other: SystemCall?, asked: [SystemCall] = []
			room.answers([.getuid, .geteuid]) { call, _ in
				asked.append(call)
				guard call == other else { return .usual }
				return .gives(501)
			}
			for user in [SystemCall.getuid, .geteuid] {
				other = user; asked = []
				room.equal(room.refusal { try held.withBootstrapStageRemoval { _ in } } as? OwnedRuntimeInstallFailure, .principal, "\(user) when asked")
				room.equal(asked, user == .getuid ? [.getuid] : [.getuid, .geteuid], "refused by the first look at its users, before the helper is judged again")
				other = nil
				let removed = try held.withBootstrapStageRemoval { allowed -> [Bool] in
					let before = allowed()
					other = user
					let during = allowed()
					other = nil
					return [before, during, allowed()]
				}
				room.equal(removed, [true, false, true], "\(user) during the removal")
			}
		}
	}

	/// Another thread gives a number back just before the program is opened: number 0 is one like the others.
	func testNumberZeroIsANumber() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let fixture = try OwnedRuntimeInstalledPeerFixture()
			let peer = fixture.acquire()
			let program = OwnedRuntimeInstalledPeerOwner.Image.cli.name
			var free = false, refused = false
			room.answers([.openat, .fstat]) { call, arguments in
				if call != .fstat {
					let path = UnsafePointer<CChar>(bitPattern: arguments[1]).map { String(cString: $0) } ?? ""
					guard path == program || path == fixture.launcher.program.path else { return .usual }
					free = Darwin.close(0) == 0
					return .usual
				}
				return refused && arguments[0] == 0 ? .fails(EIO) : .usual
			}
			let lease = peer?.acquireCLIImage()
			room.check(free, "the program was opened under number 0")
			room.check(lease?.current() == true, "and leased")
			lease?.requestRetirement()
			room.check(fcntl(0, F_GETFD) == -1, "then closed")
			refused = true
			_ = Darwin.open("/dev/null", O_RDONLY)
			room.check(peer?.acquireCLIImage() == nil, "refused once it cannot be looked at")
			room.check(fcntl(0, F_GETFD) == -1, "closed all the same")
			_ = Darwin.open("/dev/null", O_RDONLY)
			let failure = OwnedRuntimePublisherIdentity.acquireLauncher(in: fixture.launcher.surroundings())
			guard case .failure(.executableRefused(let why)) = failure else { return room.check(false, "\(failure)") }
			room.equal(why, "fstat-errno-\(EIO)", "the reason")
			room.check(fcntl(0, F_GETFD) == -1, "the executable is closed")
			refused = false
			_ = Darwin.open("/dev/null", O_RDONLY)
			let owner = try OwnedRuntimePublisherIdentity.acquireLauncher(in: fixture.launcher.surroundings()).get()
			room.check(owner.current(), "the launcher under number 0")
		}
	}
}
#endif
