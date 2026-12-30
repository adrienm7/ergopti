// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeProvisionAdministratorTests.swift

// ==============================================================================
// MODULE: Owned Runtime Provision Administrator Tests
// DESCRIPTION:
// What the helper writes for the system belongs to root, and so does what it finds
// there. A real root meets a service file, a data folder and a program of another
// account here, whose rights are otherwise exact.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeProvisionAdministratorTests: XCTestCase {
	private typealias Scene = OwnedRuntimeProvisionScene

	/// The borrowed file is empty, so the service file expected here is empty too.
	func testARepairAdoptsRootsServiceFileOnly() throws {
		try AdministratorRoom.run { room in
			let scene = try Scene(.virtualHID)
			var place = scene.place
			place.protected = true
			func adopt() throws -> OwnedRuntimeCorePlistCustody {
				guard let owner = scene.owner else { throw POSIXError(.EPERM) }
				return try .createProductionVirtualHID(owner: owner, at: place, bytes: Data(), adoptExisting: true)
			}
			try scene.writePlist(Data())
			let custody = try adopt()
			room.check(custody.current(), "root's own file is adopted")
			room.check(custody.rollbackUnregistered(), "and given back")
			room.borrow("/proc/sys/kernel/printk", at: scene.plist.path)
			var other = stat()
			room.equal(lstat(scene.plist.path, &other), 0, "looked at")
			room.check(other.st_uid != 0 && other.st_mode == mode_t(S_IFREG) | 0o644 && other.st_size == 0 && other.st_nlink == 1, "\(other)")
			room.equal(room.refusal(adopt) as? OwnedRuntimeInstallFailure, .protection, "another account's file")
			room.check(!FileManager.default.fileExists(atPath: scene.ledger.path), "no debt was written")
		}
	}

	/// The Core starts only on data folders that all belong to root.
	func testADataFolderOfAnotherAccountStopsTheStart() throws {
		try AdministratorRoom.run { room in
			for foreign in [false, true] {
				let scene = try Scene(protected: true)
				scene.fixture.instead = { $0[0] == "bootstrap" ? .init(status: 5, bytes: Data()) : nil }
				guard let owner = scene.owner else { return room.check(false, "root holds the installed runtime") }
				let folder = scene.fixture.support.appendingPathComponent("RemapRuntime/log")
				try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
				if foreign { room.borrow("/proc/sys/kernel", at: folder.path) }
				let refusal = room.refusal { try offMainThread { try owner.provisionAndStartCore() } } as? OwnedRuntimeInstallFailure
				room.equal(refusal, foreign ? .protection : .cleanupPending, "another account's: \(foreign)")
				room.equal(scene.fixture.asked.contains { $0.hasPrefix("bootstrap") }, !foreign, "launchd was asked")
			}
		}
	}

	func testTheKeyboardsProgramCountsWhenOnlyRootCanChangeIt() throws {
		try AdministratorRoom.run { room in
			let program = OwnedVirtualHIDDaemonReportReference.daemonExecutable
			func installed() -> Bool { OwnedRuntimeVirtualHIDProvisionOwner.daemonInstalled() }
			room.check(!installed(), "nothing there")
			try FileManager.default.createDirectory(atPath: (program as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			try Data("daemon".utf8).write(to: URL(fileURLWithPath: program))
			for (mode, expected) in [(0o755, true), (0o775, false), (0o757, false)] as [(mode_t, Bool)] {
				room.equal(chmod(program, mode), 0, "chmod")
				room.equal(installed(), expected, String(mode, radix: 8))
			}
		}
	}
}
#endif
