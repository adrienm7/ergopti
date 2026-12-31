// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreServiceLooksTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Service Looks Tests
// DESCRIPTION:
// The owner of the running Core loses one thing between two of its questions:
// it stops there, asks launchd nothing more, and tells when something it held
// could not be given back. A real process plays the Core.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreServiceLooksTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Fixture = OwnedRuntimeHelperFixture
	private typealias Owner = OwnedRuntimeCoreServiceOwner
	private var fixture: Fixture!
	/// The user the lock's identity sees and the one the owner's own identity sees, and what happens when the lock asks.
	private var lockUser: uid_t = 501, ownUser: uid_t = 501, lockAsks: () -> Void = {}, ownAsks: () -> Void = {}
	/// The signer of the running helper alone.
	private var helperSigner: Data?

	override func setUpWithError() throws { try begin() }
	override func tearDownWithError() throws { try end() }
	private func end() throws { lockAsks = {}; ownAsks = {}; try fixture?.remove(); fixture = nil }
	private func begin(installed: Bool = true) throws {
		fixture = try Fixture()
		lockUser = 501; ownUser = 501; helperSigner = nil
		if installed { try fixture.writeInstalled(); try fixture.startCore() }
		var identities = 0
		let here = fixture.site.helper.surroundings
		fixture.site.helper.publisher = { [unowned self] in
			identities += 1
			// The lock is taken first, with its own identity.
			let ofLock = identities % 2 == 1
			var user = here
			user.users = { [unowned self] in
				ofLock ? lockAsks() : ownAsks()
				let number = ofLock ? lockUser : ownUser
				return (number, number)
			}
			return try? OwnedRuntimePublisherIdentity.acquire(role: .installer, protected: false, in: user).get()
		}
		fixture.site.helper.surroundings.system.certificate = { [unowned self] fields in
			let answer = here.system.certificate(fields)
			return fields[kSecCodeInfoIdentifier as String] as? String == Identifiers.SigningIds.runtimeInstaller ? helperSigner ?? answer : answer
		}
	}
	private func renew() throws { try end(); try begin() }
	private func acquire() throws -> Owner? { try offMainThread { Owner.acquire(self.fixture.site) } }
	private func stops(_ owner: Owner) throws -> Bool { try offMainThread { owner.requestRetirement() } }
	private func retired(_ owner: Owner) throws -> Bool { try offMainThread { owner.retiredCore() != nil } }
	private func answer(_ status: Int32 = 0) -> Fixture.Answer { .init(status: status, bytes: Data(Fixture.description(of: fixture.core).utf8)) }
	private var bootouts: Int { fixture.asked.filter { $0.hasPrefix("bootout") }.count }

	// =======================================
	// ===== 1.1) While it is looked for =====
	// =======================================

	func testNothingIsBegunOnTheMainThread() {
		var asked = 0
		fixture.site.helper.publisher = { asked += 1; return nil }
		XCTAssertNil(Owner.acquire(fixture.site))
		XCTAssertEqual(asked, 0)
	}

	/// Lost and right again before the owner looks a last time: it is refused all the same.
	func testAnAnswerThatWasWrongOnceGivesNoCore() throws {
		let cases: [(String, () -> Void)] = [
			("the lock", { [unowned self] in
				ownAsks = { [unowned self] in lockUser = 502 }
				fixture.instead = { [unowned self] _ in ownAsks = {}; lockUser = 501; return nil }
			}),
			("launchd's first status", { [unowned self] in
				var asked = 0
				fixture.instead = { [unowned self] _ in asked += 1; return asked == 1 ? answer(1) : nil }
			}),
			("the file of the running code", { [unowned self] in
				var asked = 0
				let information = fixture.site.helper.surroundings.system.information, given = fixture.site.helper.surroundings.system.staticCode
				fixture.site.helper.surroundings.system.staticCode = { code in
					let (status, file) = given(code)
					guard let file, information(file).1?[kSecCodeInfoIdentifier as String] as? String == Identifiers.SigningIds.remapCore else { return (status, file) }
					asked += 1
					return (asked % 2 == 0 ? errSecCSUnsigned : status, file)
				}
			}),
		]
		for (name, change) in cases {
			change()
			XCTAssertNil(try acquire(), name)
			try renew()
			XCTAssertNotNil(try acquire(), name)
			try renew()
		}
	}

	/// What a process that is gone or going is, Security is not asked.
	func testAProcessThatIsNoMoreIsNotShownToSecurity() throws {
		let gone = try OwnedRuntimeInstalledPeerFixture.child()
		OwnedRuntimeInstalledPeerFixture.end(gone)
		for ending in [false, true] {
			if ending { fixture.stopCore() }
			let process = ending ? fixture.core : gone
			var asked: [pid_t] = []
			let guest = fixture.site.guest
			fixture.site.guest = { asked.append($0); return guest($0) }
			fixture.instead = { _ in .init(status: 0, bytes: Data(Fixture.description(of: process).utf8)) }
			XCTAssertNil(try acquire())
			XCTAssertEqual(asked, [], "ending: \(ending)")
			fixture.site.guest = guest
		}
	}

	func testTheSystemsOwnAnswerNamesTheRunningCodeOfAProcess() throws {
		let site = OwnedRuntimeCoreSite(), child = try OwnedRuntimeInstalledPeerFixture.child()
		XCTAssertNotNil(site.guest(child))
		OwnedRuntimeInstalledPeerFixture.end(child)
		XCTAssertNil(site.guest(child))
	}

	// ==================================
	// ===== 1.2) Before it stops =====
	// ==================================

	func testAHeldCoreIsNotStoppedOnceOneProofIsLost() throws {
		let cases: [(String, (Owner) throws -> Void)] = [
			("its own identity", { [unowned self] _ in ownUser = 502 }),
			("the lock's identity", { [unowned self] _ in lockUser = 502 }),
			("the signer of the running helper", { [unowned self] _ in helperSigner = Data("another".utf8) }),
			("the exit notice", { owner in
				let number = try XCTUnwrap(Mirror(reflecting: owner).descendant("monitor", "some", "descriptor") as? Int32)
				let other = Darwin.open("/dev/null", O_RDONLY)
				XCTAssertEqual(Darwin.dup2(other, number), number)
				Darwin.close(other)
			}),
			("the process while launchd answers", { [unowned self] _ in
				fixture.instead = { [unowned self] in if $0[0] == "print" { fixture.stopCore(); return answer() }; return nil }
			}),
			("the running code at its last look", { [unowned self] _ in
				let looks = try coreLooks()
				var asked = 0
				coreAsks = { asked += 1; return asked == looks ? errSecCSReqFailed : nil }
			}),
		]
		for (name, lose) in cases {
			listenToTheCore()
			let owner = try XCTUnwrap(try acquire(), name)
			try lose(owner)
			XCTAssertFalse(try stops(owner), name)
			XCTAssertEqual(bootouts, 0, name)
			coreAsks = { nil }
			try renew()
		}
	}
	/// What Security says of the running Core, each time it is asked; nil lets the fixture answer.
	private var coreAsks: () -> OSStatus? = { nil }
	private func listenToTheCore() {
		let running = fixture.site.helper.surroundings.system.running
		let core = fixture.core.flatMap(fixture.site.guest)
		fixture.site.helper.surroundings.system.running = { [unowned self] code, text in
			code === core ? coreAsks() ?? running(code, text) : running(code, text)
		}
	}
	/// How many times one look at the Core asks for its validity: its signature, then the code it began with.
	private func coreLooks() throws -> Int {
		let core = try XCTUnwrap(fixture.core.flatMap(fixture.site.guest))
		var asked = 0
		coreAsks = { asked += 1; return nil }
		XCTAssertNotNil(OwnedRuntimePublisherSignature.currentLeaf(core, role: .core, system: fixture.site.helper.surroundings.system))
		return asked + 1
	}

	/// The helper's files are looked at after the lock is: what changes in between is seen.
	func testAFileOfTheHelperChangedAfterTheLockWasLookedAtIsSeen() throws {
		let lock = try XCTUnwrap(OwnedRuntimeServiceLifecycleLock.acquireExclusive(fixture.site.helper))
		var questions = 0
		lockAsks = { questions += 1 }
		XCTAssertTrue(lock.current())
		XCTAssertTrue(lock.retire())
		let once = questions
		XCTAssertGreaterThan(once, 0)
		for stopping in [true, false] {
			try renew()
			let owner = try XCTUnwrap(try acquire())
			if !stopping { XCTAssertTrue(try stops(owner)) }
			questions = 0
			lockAsks = { [unowned self] in
				questions += 1
				// Its program is looked at by the lock once more, a file it carries is not.
				if questions == once { XCTAssertEqual(chmod(fixture.payload.appendingPathComponent("licence").path, 0o600), 0) }
			}
			XCTAssertFalse(stopping ? try stops(owner) : try retired(owner))
			XCTAssertEqual(questions, once)
			XCTAssertEqual(bootouts, stopping ? 0 : 1)
		}
	}

	func testACoreKnownToBeGoneIsAskedAboutNoMore() throws {
		var owner = try XCTUnwrap(try acquire())
		// It ends while the owner looks, after its exit was looked for.
		ownAsks = { [unowned self] in ownAsks = {}; fixture.stopCore() }
		fixture.forgetAsked()
		XCTAssertFalse(try stops(owner))
		XCTAssertEqual(fixture.asked, [], "launchd is not asked about a process that is no more")
		try renew()
		var asked = 0
		let users = fixture.site.helper.surroundings.users
		fixture.site.helper.surroundings.users = { asked += 1; return users() }
		owner = try XCTUnwrap(try acquire())
		XCTAssertGreaterThan(asked, 0)
		fixture.stopCore(); asked = 0
		XCTAssertFalse(try stops(owner))
		XCTAssertEqual(asked, 0)
		XCTAssertEqual(bootouts, 0)
	}

	func testTheStopIsAskedOnceEvenWhenTheCoreStays() throws {
		let owner = try XCTUnwrap(try acquire())
		fixture.instead = { [unowned self] in $0[0] == "bootout" ? answer() : nil }
		XCTAssertTrue(try stops(owner))
		XCTAssertFalse(try stops(owner))
		XCTAssertEqual(bootouts, 1)
	}

	// ================================
	// ===== 1.3) After the stop =====
	// ================================

	func testAStopIsNotProvedOnceOneProofIsLost() throws {
		let cases: [(String, (Owner) throws -> Void)] = [
			("its own identity", { [unowned self] _ in ownUser = 502 }), ("the lock's identity", { [unowned self] _ in lockUser = 502 }),
			("the signer of the running helper", { [unowned self] _ in helperSigner = Data("another".utf8) }),
			("the exit notice cannot be given back", { [unowned self] owner in
				let number = try XCTUnwrap(Mirror(reflecting: owner).descendant("monitor", "some", "descriptor") as? Int32)
				fixture.instead = { [unowned self] _ in fixture.instead = { _ in nil }; Darwin.close(number); return nil }
			}),
			("launchd does not answer once", { [unowned self] _ in
				fixture.instead = { [unowned self] _ in fixture.instead = { _ in nil }; throw OwnedRuntimeInstallFailure.cleanupPending }
			}),
		]
		for (name, lose) in cases {
			let owner = try XCTUnwrap(try acquire(), name)
			XCTAssertTrue(try stops(owner), name)
			try lose(owner)
			XCTAssertFalse(try retired(owner), name)
			if !name.contains("identity"), !name.contains("signer") { XCTAssertFalse(try retired(owner), "\(name): it stays unproved") }
			try renew()
		}
	}
#endif
}
