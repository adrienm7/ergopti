// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBootstrapStageAdministratorTests.swift

// ==============================================================================
// MODULE: Owned Runtime Bootstrap Stage Administrator Tests
// DESCRIPTION:
// The installer's own copy as the real administrator finds it: every file of it
// belongs to root, and one that belongs to somebody else is refused for that.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeBootstrapStageAdministratorTests: XCTestCase {
	private typealias Stage = OwnedRuntimeBootstrapStageOwner

	private func published(_ fixture: OwnedRuntimeHelperFixture) throws -> OwnedRuntimeFirstInstallOwner? {
		guard let install = OwnedRuntimeFirstInstallOwner.acquire(fixture.site.helper, place: fixture.place()) else { return nil }
		try offMainThread { try install.publishFirstInstallation() }
		return install
	}

	func testRootIsGivenItsOwnCopyAndRemovesIt() throws {
		try AdministratorRoom.run { room in
			let fixture = try room.administratorsHelper()
			guard let install = try self.published(fixture) else { return room.check(false, "root publishes") }
			let stage = Stage.acquire(afterPublication: install, fixture.site.helper)
			room.check(stage != nil, "every file is root's")
			room.equal(stage?.retire(), true, "removed")
			room.check(!FileManager.default.fileExists(atPath: fixture.stage.path), "gone")
		}
	}

	#if os(Linux)
	/// The file becomes the system's own `version`, which belongs to nobody here, while a larger one is read again.
	func testAFileOfAnotherUserInTheCopyIsRefusedForThat() throws {
		try AdministratorRoom.run { room in
			var seen: [String] = []
			for _ in 0..<10 where seen.last != "protection" {
				let fixture = try room.administratorsHelper()
				let large = fixture.helper.appendingPathComponent("Contents/y"), last = fixture.helper.appendingPathComponent("Contents/z")
				try OwnedRuntimeHelperFixture.write(String(repeating: "a", count: 1_000_000), to: large)
				try OwnedRuntimeHelperFixture.write("a", to: last)
				guard let install = try self.published(fixture) else { return room.check(false, "root publishes") }
				var wanted = stat()
				room.equal(lstat(large.path, &wanted), 0, "lstat")
				let held = { possibleDescriptors().filter { number in
					var value = stat()
					return fstat(number, &value) == 0 && value.st_ino == wanted.st_ino && value.st_dev == wanted.st_dev
				}.count }
				let before = held(), over = NSLock(), done = DispatchSemaphore(value: 0)
				over.lock()
				Thread.detachNewThread {
					while !over.try() {
						if held() == before + 2 { _ = room.lay("/proc/version", over: last.path); over.lock(); break }
					}
					over.unlock()
					done.signal()
				}
				OwnedRuntimeInstallTrail.clearLastRefusal()
				room.check(Stage.acquire(afterPublication: install, fixture.site.helper) == nil, "refused")
				seen.append(OwnedRuntimeInstallTrail.lastRefusal(or: POSIXError(.EPERM)))
				over.unlock()
				done.wait()
			}
			room.equal(seen.last, "protection", "\(seen)")
		}
	}
	#endif
}
#endif
