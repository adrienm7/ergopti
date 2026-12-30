// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimePublisherCustodyTests.swift

// ==============================================================================
// MODULE: Owned Runtime Publisher Custody Tests
// DESCRIPTION:
// Who the running launcher is, asked when the system answers one thing and then
// another, from two threads at once, from a copy of the process, or after a
// folder above its program was exchanged. And the installed runtime's signer,
// read only from a folder that is still the one that was opened.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

/// A copy of this process. Swift hides the call because the copy keeps one thread only.
@_silgen_name("fork")
private func copyProcess() -> pid_t

final class OwnedRuntimePublisherCustodyTests: XCTestCase {
	private typealias Identity = OwnedRuntimePublisherIdentity
	private typealias Installed = OwnedRuntimeInstalledPublisher
	private var fixture: OwnedRuntimePublisherFixture!
	private var here = Identity.Surroundings()

	override func setUpWithError() throws {
		fixture = try OwnedRuntimePublisherFixture()
		here = fixture.surroundings()
	}
	override func tearDownWithError() throws {
		here = .init()
		try fixture?.remove(); fixture = nil
	}
	private func refusal() -> OwnedRuntimePublisherRefusal? {
		switch Identity.acquireLauncher(in: here) {
		case .success(let owner): XCTAssertTrue(owner.retire()); return nil
		case .failure(let refusal): return refusal
		}
	}

	// =================================
	// =================================
	// ======= 1/ System Answers =======
	// =================================
	// =================================

	/// The role is asked about before the certificate, and its refusal is the one that is told.
	func testARefusedRoleIsToldEvenWhenTheCertificateMatches() {
		here.system.file = { _, text in text.contains("certificate leaf") ? errSecSuccess : errSecCSUnsigned }
		XCTAssertEqual(refusal(), .unsigned)
		here.system.file = { _, text in text.contains("certificate leaf") ? errSecCSReqFailed : errSecSuccess }
		XCTAssertEqual(refusal(), .requirementMismatch)
	}

	/// A code object that comes with a refusal is not used.
	func testCodeThatSecurityRefusedIsNotTheLaunchers() {
		let own = here.principal
		here.principal = { (errSecCSStaticCodeNotFound, own().1) }
		XCTAssertEqual(refusal(), .codeUnavailable(errSecCSStaticCodeNotFound))
	}

	/// The place is read once more after the signature: that reading may be refused with the code still in hand.
	func testARefusedSecondReadingOfThePlaceIsNamed() {
		let own = here.system.staticCode
		var readings = 0
		here.system.staticCode = { principal in
			readings += 1
			return (readings == 1 ? errSecSuccess : errSecCSStaticCodeNotFound, own(principal).1)
		}
		XCTAssertEqual(refusal(), .pathMismatch)
	}

	/// The two users are compared before anything else is asked, for the administrator's helper too.
	func testAHelperStartedByAnotherUserIsRefusedForThat() throws {
		here.users = { (real: 0, effective: 501) }
		here.identifier = { Identifiers.SigningIds.runtimeInstaller }
		let (owner, trail) = try capturingInstallTrail { Identity.currentStagedInstaller(in: self.here) }
		XCTAssertNil(owner)
		XCTAssertEqual(trail, ["publisher-refused-launcher_process_identity"])
	}

	/// A folder with a stage's number in its name but not a stage's name is not the administrator's.
	func testOnlyAFolderNamedAsAStageIsOne() throws {
		let prefix = ".runtime-installer-", other = ".runtime-installed_"
		XCTAssertEqual(prefix.count, other.count)
		let folder = URL(fileURLWithPath: "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)", isDirectory: true)
		func asked(_ name: String) throws -> [String] {
			let app = folder.appendingPathComponent(name + UUID().uuidString + "/Helper.app")
			here.users = { (real: 0, effective: 0) }
			here.identifier = { Identifiers.SigningIds.runtimeInstaller }
			here.bundle = { app }
			here.executable = { app.appendingPathComponent("Contents/MacOS/\(Identifiers.App.name)-Runtime-Installer") }
			here.principal = { (errSecCSStaticCodeNotFound, nil) }
			return try capturingInstallTrail { Identity.currentStagedInstaller(in: self.here) }.1
		}
		XCTAssertEqual(try asked(other), ["publisher-refused-launcher_stage_location"])
		XCTAssertTrue(try XCTUnwrap(asked(prefix).first).hasPrefix("publisher-refused-launcher_code_unavailable"))
	}

	// ===================================
	// ===================================
	// ======= 2/ Held And Settled =======
	// ===================================
	// ===================================

	/// The bundle stays, the file that is held stays as it was: only the way to it leads elsewhere.
	func testAnotherProgramUnderAnExchangedFolderIsNamed() throws {
		let owner = try Identity.acquireLauncher(in: here).get()
		defer { XCTAssertTrue(owner.retire()) }
		let folder = fixture.program.deletingLastPathComponent()
		XCTAssertEqual(Darwin.rename(folder.path, folder.path + "-former"), 0)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		try Data("program".utf8).write(to: fixture.program)
		XCTAssertEqual(Darwin.chmod(fixture.program.path, 0o755), 0)
		XCTAssertEqual(owner.currentRefusal(), .imageChanged)
	}

	/// An identity belongs to the process that took it, not to a copy of that process.
	func testACopyOfTheProcessIsNotTheLauncher() throws {
		let owner = try Identity.acquireLauncher(in: here).get()
		defer { XCTAssertTrue(owner.retire()) }
		XCTAssertNil(owner.currentRefusal())
		let child = copyProcess()
		if child == 0 { _exit(owner.currentRefusal() == .processIdentity ? 7 : 8) }
		XCTAssertGreaterThan(child, 0)
		var status: Int32 = 0
		while waitpid(child, &status, 0) < 0 && errno == EINTR {}
		XCTAssertEqual(status, 7 << 8)
	}

	func testAnIdentityThatNobodyRetiredClosesItsFiles() throws {
		let before = steadyOpenFileCount()
		do {
			let owner = try Identity.acquireLauncher(in: here).get()
			XCTAssertGreaterThan(openFileCount(), before)
			XCTAssertTrue(owner.current())
		}
		XCTAssertEqual(openFileCount(), before)
	}

	// ===============================
	// ===============================
	// ======= 3/ Two At Once ========
	// ===============================
	// ===============================

	/// Calls `second` from another thread while a first look waits inside one of the system's answers.
	/// - Parameters:
	///   - arm: Makes the next answer to the first look signal, then wait.
	///   - look: The first look.
	///   - second: The call that comes meanwhile.
	/// - Returns: The files the second call closed before the first look was over.
	private func meanwhile(arm: (@escaping () -> Void) -> Void, look: @escaping () -> Bool, second: @escaping () -> Void) -> Int {
		let reached = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0), started = DispatchSemaphore(value: 0)
		let over = DispatchSemaphore(value: 0)
		arm { reached.signal(); go.wait() }
		Thread.detachNewThread { XCTAssertTrue(look()); over.signal() }
		reached.wait()
		let before = steadyOpenFileCount()
		Thread.detachNewThread { started.signal(); second(); over.signal() }
		started.wait()
		usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
		let closed = before - openFileCount()
		go.signal()
		over.wait(); over.wait()
		return closed
	}

	func testTheLaunchersIdentityAnswersOneQuestionAtATime() throws {
		let turn = NSLock(), signer = fixture.leaf
		var pause: (() -> Void)?, asked = 0, askedMeanwhile = -1
		here.system.certificate = { _ in
			turn.lock(); let waiting = pause; pause = nil; asked += 1; turn.unlock()
			waiting?()
			return signer
		}
		let owner = try Identity.acquireLauncher(in: here).get()
		let arm = { (wait: @escaping () -> Void) in
			turn.lock(); asked = 0; turn.unlock()
			pause = { wait(); turn.lock(); askedMeanwhile = asked; turn.unlock() }
		}
		_ = meanwhile(arm: arm, look: { owner.current() }, second: { XCTAssertTrue(owner.current()) })
		XCTAssertEqual(askedMeanwhile, 1, "the second look waited for its turn")
		XCTAssertEqual(meanwhile(arm: arm, look: { owner.current() }, second: { XCTAssertTrue(owner.retire()) }), 0)
		XCTAssertFalse(owner.current())
		// The object is free again for every other thread.
		let free = DispatchSemaphore(value: 0)
		Thread.detachNewThread { XCTAssertTrue(owner.retire()); free.signal() }
		XCTAssertEqual(free.wait(timeout: .now() + 5), .success)
	}

	// =====================================
	// =====================================
	// ======= 4/ Installed Runtime ========
	// =====================================
	// =====================================

	/// A runtime of one file, whose signer is this one.
	private func installation(_ leaf: @escaping () -> Data?) throws -> Installed.Installation {
		let runtime = fixture.parent.appendingPathComponent("Runtime")
		try FileManager.default.createDirectory(at: runtime, withIntermediateDirectories: false)
		try Data("core".utf8).write(to: runtime.appendingPathComponent("core"))
		var code: SecStaticCode?
		XCTAssertEqual(SecStaticCodeCreateWithPath(URL(fileURLWithPath: "/bin/sh") as CFURL, [], &code), errSecSuccess)
		var result = Installed.Installation()
		result.runtime = runtime; result.protected = false
		result.code = { [code] _ in code }
		result.leaf = { _ in leaf() }
		result.validate = { _, _ in }
		return result
	}

	func testTheInstalledRuntimeIsTheAdministrators() {
		let real = Installed.Installation()
		XCTAssertEqual(real.runtime.path, "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)/Runtime")
		XCTAssertTrue(real.runtime.hasDirectoryPath)
		XCTAssertTrue(real.protected, "every folder above it must belong to root")
		XCTAssertNotNil(real.code(URL(fileURLWithPath: "/bin/sh")))
		XCTAssertNil(real.code(fixture.parent.appendingPathComponent("absent")))
	}

	func testTheSignerOfAChangedRuntimeIsNotEvenAsked() throws {
		var asked = 0
		let signer = fixture.leaf
		let installation = try installation { asked += 1; return signer }
		let owner = try XCTUnwrap(Installed.acquire(installation))
		defer { XCTAssertTrue(owner.retire()) }
		asked = 0
		XCTAssertTrue(owner.current())
		XCTAssertEqual(asked, 1)
		try Data().write(to: installation.runtime.appendingPathComponent("extra"))
		XCTAssertFalse(owner.current())
		XCTAssertEqual(asked, 1)
	}

	func testTheInstalledSignerAnswersOneQuestionAtATime() throws {
		let turn = NSLock(), signer = fixture.leaf
		var pause: (() -> Void)?, asked = 0, askedMeanwhile = -1
		let owner = try XCTUnwrap(Installed.acquire(try installation {
			turn.lock(); let waiting = pause; pause = nil; asked += 1; turn.unlock()
			waiting?()
			return signer
		}))
		let arm = { (wait: @escaping () -> Void) in
			turn.lock(); asked = 0; turn.unlock()
			pause = { wait(); turn.lock(); askedMeanwhile = asked; turn.unlock() }
		}
		_ = meanwhile(arm: arm, look: { owner.current() }, second: { XCTAssertTrue(owner.current()) })
		XCTAssertEqual(askedMeanwhile, 1, "the second look waited for its turn")
		XCTAssertEqual(meanwhile(arm: arm, look: { owner.current() }, second: { XCTAssertTrue(owner.retire()) }), 0)
		XCTAssertFalse(owner.current())
	}

	// ================================
	// ================================
	// ======= 5/ The Cause Kept ======
	// ================================
	// ================================

	private struct Untraced: Error {}
	private func isUntraced() -> Bool { OwnedRuntimeInstallTrail.lastRefusal(or: Untraced()).hasPrefix("untraced-") }

	/// The cause of an older refusal is never lent to this identity, whichever way it answers.
	func testAnOlderCauseIsForgotten() throws {
		let owner = try Identity.acquireLauncher(in: here).get()
		_ = OwnedRuntimeInstallFailure.traced(.copy)
		XCTAssertFalse(isUntraced())
		XCTAssertTrue(owner.current())
		XCTAssertTrue(isUntraced(), "after a look that found everything in order")
		XCTAssertTrue(owner.retire())
		let real = fixture.parent.appendingPathComponent("real")
		try FileManager.default.moveItem(at: fixture.program, to: real)
		try FileManager.default.createSymbolicLink(at: fixture.program, withDestinationURL: real)
		_ = OwnedRuntimeInstallFailure.traced(.copy)
		guard case .executableRefused = refusal() else { return XCTFail("a link is not the executable") }
		XCTAssertTrue(isUntraced(), "after a refusal of the executable, not of the tree")
	}

	/// An installed signer given back answers no by itself: its closed tree is not even looked at.
	func testAnInstalledSignerGivenBackLooksAtNothing() throws {
		let owner = try XCTUnwrap(Installed.acquire(try installation { [leaf = fixture.leaf] in leaf }))
		XCTAssertTrue(owner.retire())
		OwnedRuntimeInstallTrail.clearLastRefusal()
		XCTAssertFalse(owner.current())
		XCTAssertTrue(isUntraced())
	}

	func testADetailKeepsLettersDigitsAndTwoSignsOnly() {
		XCTAssertEqual(OwnedRuntimePublisherRefusal.closedDetail("aZ9_-?./é b"), "aZ9_------b")
	}
}
