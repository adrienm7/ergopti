// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeLifecycleLockAdministratorTests.swift

// ==============================================================================
// MODULE: Owned Runtime Lifecycle Lock Administrator Tests
// DESCRIPTION:
// The lock the administrator's helper takes on the installed runtime, taken by a
// real root on a disk of its own, and the leave it gives to remove its own stage:
// only root has it, only while the helper's own process works, and only as long as
// the lock is what it was.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

@_silgen_name("fork") private func bornProcess() -> pid_t

final class OwnedRuntimeLifecycleLockAdministratorTests: XCTestCase {
	private typealias Lock = OwnedRuntimeServiceLifecycleLock

	/// The staged helper of this product, run by root from its own stage.
	final class Helper {
		let bundle: URL, program: URL, leaf = Data("one signer".utf8)
		var site = OwnedRuntimeHelperSite()
		init() throws {
			bundle = OwnedRuntimeHelperSite().support.appendingPathComponent(".runtime-installer-" + UUID().uuidString)
				.appendingPathComponent("Helper.app")
			program = bundle.appendingPathComponent("Contents/MacOS/\(Identifiers.App.name)-Runtime-Installer")
			try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
			try write("program")
			let fields = OwnedRuntimePublisherFixture.fields(Identifiers.SigningIds.runtimeInstaller, program: program)
			site.surroundings.bundle = { [bundle] in bundle }
			site.surroundings.identifier = { Identifiers.SigningIds.runtimeInstaller }
			site.surroundings.executable = { [program] in program }
			site.surroundings.path = { [bundle] _ in bundle }
			site.surroundings.principal = { var code: SecCode?; let answer = SecCodeCopySelf([], &code); return (answer, code) }
			site.surroundings.system.staticCode = { [program] _ in
				var code: SecStaticCode?
				let answer = SecStaticCodeCreateWithPath(program as CFURL, [], &code)
				return (answer, code)
			}
			site.surroundings.system.file = { _, _ in errSecSuccess }
			site.surroundings.system.running = { _, _ in errSecSuccess }
			site.surroundings.system.information = { _ in (errSecSuccess, fields) }
			site.surroundings.system.certificate = { [leaf] _ in leaf }
			site.publisher = { [here = site.surroundings] in OwnedRuntimePublisherIdentity.currentStagedInstaller(in: here) }
			try FileManager.default.createDirectory(at: site.support, withIntermediateDirectories: true)
		}
		var file: String { site.support.path + "/.runtime-service-lifecycle-lock" }
		func write(_ text: String) throws {
			try? FileManager.default.removeItem(at: program)
			try Data(text.utf8).write(to: program)
			guard Darwin.chmod(program.path, 0o755) == 0 else { throw POSIXError(.EPERM) }
		}
	}

	/// The leave holds during the work, and is answered anew each time.
	func testRootRemovesItsStageUnderItsOwnLock() throws {
		try AdministratorRoom.run { room in
			let helper = try Helper()
			guard let held = Lock.acquireExclusive(helper.site) else { return room.check(false, "root takes the lock in the product's own folder") }
			room.check(held.current(), "the lock holds")
			let answer = try held.withBootstrapStageRemoval { allowed -> Int in
				room.check(allowed(), "root may remove its stage")
				// The helper's own program goes first: the lock alone is looked at from then on.
				try FileManager.default.removeItem(at: helper.program)
				room.check(allowed(), "still, once its own program is gone")
				room.equal(Darwin.chmod(helper.file, 0o600), 0, "chmod")
				room.check(!allowed(), "not once the lock has changed")
				room.equal(Darwin.chmod(helper.file, 0o644), 0, "chmod")
				room.check(allowed(), "again")
				return 7
			}
			room.equal(answer, 7, "what the work gave")
		}
	}

	/// The helper looks at its own program before it starts.
	func testNothingIsRemovedOnceTheHelperHasChanged() throws {
		try AdministratorRoom.run { room in
			let helper = try Helper()
			guard let held = Lock.acquireExclusive(helper.site) else { return room.check(false, "root takes the lock") }
			try helper.write("other")
			var worked = false
			room.check(room.refusal { try held.withBootstrapStageRemoval { _ in worked = true } } != nil, "refused")
			room.check(!worked, "nothing was done")
		}
	}

	/// A launcher of an ordinary user, on the lock root made.
	private func shared(_ helper: Helper) throws -> Lock? {
		let launcher = try OwnedRuntimePublisherFixture()
		var site = OwnedRuntimeHelperSite(surroundings: launcher.surroundings())
		site.surroundings.principal = helper.site.surroundings.principal
		site.surroundings.system.staticCode = helper.site.surroundings.system.staticCode
		site.publisher = { [here = site.surroundings] in try? OwnedRuntimePublisherIdentity.acquireLauncher(in: here).get() }
		var installed = OwnedRuntimeInstalledPublisher.Installation()
		installed.runtime = site.runtime
		try FileManager.default.createDirectory(at: installed.runtime, withIntermediateDirectories: true)
		installed.code = { _ in
			var code: SecStaticCode?
			return SecStaticCodeCreateWithPath(launcher.program as CFURL, [], &code) == errSecSuccess ? code : nil
		}
		installed.leaf = { [leaf = launcher.leaf] _ in leaf }
		installed.validate = { _, _ in }
		return Lock.acquireShared(site, installed: { OwnedRuntimeInstalledPublisher.acquire(installed) })
	}

	/// A launcher's shared lock never removes anything, even in root's hands.
	func testASharedLockRemovesNothing() throws {
		try AdministratorRoom.run { room in
			let helper = try Helper()
			room.equal(Lock.acquireExclusive(helper.site)?.retire(), true, "root made the lock")
			guard let held = try shared(helper) else { return room.check(false, "a launcher shares the lock of a protected folder") }
			room.equal(room.refusal { try held.withBootstrapStageRemoval { _ in } } as? OwnedRuntimeInstallFailure, .principal, "refused")
		}
	}

	/// Another account's file under the lock's name is not root's lock, whatever its rights.
	func testALockThatIsNotRootsIsRefused() throws {
		try AdministratorRoom.run { room in
			let helper = try Helper()
			room.equal(Lock.acquireExclusive(helper.site)?.retire(), true, "root made the lock")
			let first = try shared(helper)
			room.equal(first?.retire(), true, "a launcher shares it")
			// An empty file with the lock's own rights, of an account that is not root here.
			room.borrow("/proc/sys/kernel/printk", at: helper.file)
			var other = stat()
			room.equal(lstat(helper.file, &other), 0, "looked at")
			room.check(other.st_uid != 0 && other.st_mode == mode_t(S_IFREG) | 0o644 && other.st_size == 0 && other.st_nlink == 1, "\(other)")
			let second = try shared(helper)
			room.check(second == nil, "refused")
		}
	}

	/// Nobody looks at the lock, or gives it back, while the stage is being removed.
	func testOthersWaitForTheEndOfTheRemoval() throws {
		try AdministratorRoom.run { room in
			let helper = try Helper()
			guard let held = Lock.acquireExclusive(helper.site) else { return room.check(false, "root takes the lock") }
			let started = DispatchSemaphore(value: 0), answered = DispatchSemaphore(value: 0)
			try held.withBootstrapStageRemoval { _ in
				Thread.detachNewThread { started.signal(); room.check(held.current(), "the lock holds"); answered.signal() }
				started.wait()
				room.check(answered.wait(timeout: .now() + .milliseconds(150)) == .timedOut, "answered during the removal")
			}
			room.check(answered.wait(timeout: .now() + 20) == .success, "answered after it")
		}
	}

	/// The leave is asked again each time: neither a copy of the process nor one that is root no more has it.
	func testTheLeaveIsRootsAndThisProcesssOnly() throws {
		try AdministratorRoom.run { room in
			let helper = try Helper()
			guard let held = Lock.acquireExclusive(helper.site) else { return room.check(false, "root takes the lock") }
			try held.withBootstrapStageRemoval { allowed in
				let copy = bornProcess()
				if copy == 0 { _exit(allowed() ? 1 : 0) }
				var status: Int32 = -1
				room.equal(waitpid(copy, &status, 0), copy, "waited")
				room.equal(status, 0, "a copy of the process is refused")
				room.check(allowed(), "the helper itself still may")
			}
		}
	}

	/// The lock of the product's folder must belong to root, like every folder above it.
	func testTheDefaultPlacesAreRootsOwn() throws {
		try AdministratorRoom.run { room in
			let helper = try Helper()
			room.check(helper.site.support.path.hasPrefix("/Library/Application Support/"), helper.site.support.path)
			room.equal(Darwin.chmod("/Library", 0o777), 0, "chmod")
			room.check(Lock.acquireExclusive(helper.site) == nil, "a folder above that anyone may change is refused")
			room.equal(Darwin.chmod("/Library", 0o755), 0, "chmod")
			room.equal(Lock.acquireExclusive(helper.site)?.retire(), true, "then it is taken")
			var held = stat()
			room.equal(lstat(helper.file, &held), 0, "the lock's file")
			room.equal(held.st_mode & 0o7777, 0o644, "its rights")
		}
	}
}
#endif
