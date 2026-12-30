// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreProvisionLooksTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Provision Looks Tests
// DESCRIPTION:
// Before each step towards the Core service, the helper looks again at its own
// identity, its files, the folders it makes and the job it started. One of them
// is lost alone, at one moment, and the step after it never happens.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreProvisionLooksTests: XCTestCase {
	private typealias Fixture = OwnedRuntimeHelperFixture
	private typealias Provision = OwnedRuntimeCoreProvisionOwner
	private var fixture: Fixture!
	private let lock = ".runtime-service-lifecycle-lock"

	/// The answer to this question about the rights, or nil for the fixture's own.
	private var rightsAnswer: () -> (uid_t, uid_t)? = { nil }

	override func setUpWithError() throws { try make() }
	override func tearDownWithError() throws { try fixture?.remove(); fixture = nil }
	private func renew() throws { try fixture.remove(); try make() }
	private func make() throws {
		fixture = try Fixture()
		try fixture.writeInstalled()
		fixture.site.helper.surroundings.users = { [unowned self] in rightsAnswer() ?? fixture.users }
	}

	private func acquire() throws -> (owner: Provision?, trail: [String]) {
		let site = fixture.site
		let answer = try capturingInstallTrail { try offMainThread { Provision.acquire(site) } }
		return (answer.result, answer.trail)
	}
	private func assertRefuses(_ expected: OwnedRuntimeInstallFailure, _ name: String = "", line: UInt = #line, _ body: @escaping () throws -> Void) {
		XCTAssertThrowsError(try offMainThread(body), name, line: line) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line)
		}
	}
	/// A helper that published the runtime itself, a moment ago.
	private func published() throws -> OwnedRuntimeFirstInstallOwner {
		try fixture.remove(); fixture = try Fixture()
		return try publish(fixture)
	}
	private func publish(_ fixture: Fixture) throws -> OwnedRuntimeFirstInstallOwner {
		let owner = try XCTUnwrap(OwnedRuntimeFirstInstallOwner.acquire(fixture.site.helper, place: fixture.place()))
		try offMainThread { try owner.publishFirstInstallation() }
		return owner
	}

	// =================================
	// ===== 1.1) The main thread =====
	// =================================

	func testTheMainThreadIsRefusedBeforeAnythingIsTaken() throws {
		let answer = try capturingInstallTrail { Provision.acquire(fixture.site) }
		XCTAssertNil(answer.result)
		XCTAssertEqual(answer.trail, [])
		XCTAssertFalse(try fixture.contents(fixture.support).contains(lock), "not even the lock")
	}

	func testTheMainThreadIsRefusedAfterItsOwnPublication() throws {
		let owner = try published()
		let answer = try capturingInstallTrail { Provision.acquire(afterPublication: owner, fixture.site) }
		XCTAssertNil(answer.result)
		XCTAssertEqual(answer.trail, ["core-provision-bundle"])
		XCTAssertEqual(owner.authorizesBootstrapStageRetirement(), true, "the publication keeps its lock")
	}

	// ==============================
	// ===== 1.2) Each identity =====
	// ==============================

	func testTheProvisionsOwnIdentityIsAskedApartFromItsLocks() throws {
		var identities = OwnedRuntimeTakenIdentities(fixture)
		fixture.site.helper.validateSigned = { _, _ in identities.lost = [1] }
		let answer = try acquire()
		XCTAssertNil(answer.owner)
		XCTAssertEqual(answer.trail.last, "core-provision-verify-principal")
		XCTAssertEqual(identities.taken, 2)

		try renew()
		identities = OwnedRuntimeTakenIdentities(fixture)
		let owner = try XCTUnwrap(try acquire().owner)
		XCTAssertNoThrow(try owner.verifyForPlistCustody())
		identities.lost = [1]
		assertRefuses(.principal) { try owner.verifyForPlistCustody() }
	}

	func testAPublicationThatLostItsIdentityLendsNoMore() throws {
		try fixture.remove(); fixture = try Fixture()
		let identities = OwnedRuntimeTakenIdentities(fixture), first = try publish(fixture), site = fixture.site
		let owner = try XCTUnwrap(try offMainThread { Provision.acquire(afterPublication: first, site) })
		XCTAssertNoThrow(try owner.verifyForPlistCustody())
		identities.lost = [0]
		assertRefuses(.principal) { try owner.verifyForPlistCustody() }
		assertRefuses(.principal) { _ = try owner.provisionAndStartCore() }
		XCTAssertEqual(fixture.asked, [])
	}

	/// The lock is looked at as itself, then once more for the debt another install may have left: a loss between
	/// the two is seen, during the acquisition as well as before each write.
	func testALossBetweenTheTwoLooksAtTheLockIsSeen() throws {
		var identities = OwnedRuntimeTakenIdentities(fixture), questions = 0
		let whole = try XCTUnwrap(try acquire().owner)
		let lifecycle = try XCTUnwrap(Mirror(reflecting: whole).children.first { $0.label == "lifecycle" }?.value as? OwnedRuntimeServiceLifecycleLock)
		identities.asked = { if $0 == 0 { questions += 1 } }
		XCTAssertTrue(lifecycle.current())
		let look = questions
		XCTAssertGreaterThan(look, 0)
		for lost in 1...2 * look {
			questions = 0
			identities.asked = { [identities] in if $0 == 0 { questions += 1; identities.lost = questions == lost ? [0] : [] } }
			assertRefuses(.principal, "a write, question \(lost)") { try whole.verifyForPlistCustody() }
		}
		for late in [false, true] {
			for lost in 1...2 * look {
				try renew()
				identities = OwnedRuntimeTakenIdentities(fixture)
				// The provision takes its own identity between the lock and its first look, then has the signatures read.
				var checked = false, asked = 0
				fixture.site.helper.validateSigned = { [identities] _, _ in checked = true; asked = 0; identities.lost = [] }
				identities.asked = { [identities] in
					guard $0 == 0, identities.taken == 2, checked == late else { return }
					asked += 1
					identities.lost = asked == lost ? [0] : []
				}
				XCTAssertNil(try acquire().owner, "late \(late), question \(lost)")
			}
		}
	}

	/// The rights end while the signatures are read, which the acquisition itself no longer asks about.
	func testTheRightsAreAskedOnceMoreAfterAPublication() throws {
		let first = try published()
		fixture.site.helper.validateSigned = { [fixture] _, _ in fixture?.users = (0, 501) }
		let site = fixture.site
		let answer = try capturingInstallTrail { try offMainThread { Provision.acquire(afterPublication: first, site) } }
		XCTAssertNil(answer.result)
		XCTAssertEqual(answer.trail.last, "core-provision-custody-principal")
	}

	// ============================
	// ===== 1.3) Each folder =====
	// ============================

	/// The helper's files, the image its lock leases and the products it carries, each in a place of its own.
	private func apart() throws -> (helper: URL, payload: URL) {
		let resources = fixture.root.appendingPathComponent("Carried"), helper = fixture.root.appendingPathComponent("Same.app")
		try fixture.writeProducts(in: resources.appendingPathComponent("OwnedRuntime"))
		try Fixture.write("helper", to: helper.appendingPathComponent("program"))
		_ = OwnedRuntimeTakenIdentities(fixture)
		var answers = 0
		let leased = fixture.helper
		fixture.site.helper.surroundings.bundle = { answers += 1; return answers == 1 ? leased : helper }
		fixture.site.helper.resources = { resources }
		return (helper.appendingPathComponent("program"), resources.appendingPathComponent("OwnedRuntime/licence"))
	}

	func testTheHelpersFilesAndItsProductsAreEachLookedAtAgain() throws {
		for index in 0..<2 {
			try renew()
			var places = try apart()
			var file = index == 0 ? places.helper : places.payload
			fixture.site.helper.validateSigned = { [file] _, _ in XCTAssertEqual(chmod(file.path, 0o600), 0) }
			let answer = try acquire()
			XCTAssertNil(answer.owner, file.path)
			XCTAssertEqual(answer.trail.last, "core-provision-verify-mutated", file.path)

			try renew()
			places = try apart()
			file = index == 0 ? places.helper : places.payload
			let owner = try XCTUnwrap(try acquire().owner)
			XCTAssertNoThrow(try owner.verifyForPlistCustody())
			XCTAssertEqual(chmod(file.path, 0o600), 0)
			assertRefuses(.mutated, file.path) { try owner.verifyForPlistCustody() }
		}
	}

	// ==================================
	// ===== 1.4) The started Core =====
	// ==================================

	/// Launchd's answers after the Core was started, with what happens at the n-th of them.
	private func answersAfterStart(_ answer: @escaping (Int) throws -> Void) -> () -> Int {
		var started = false, answers = 0
		fixture.instead = { arguments in
			if arguments[0] == "kickstart" { started = true } else if started { answers += 1; try answer(answers) }
			return nil
		}
		return { answers }
	}

	func testRightsLostWhileTheCoreIsObservedCommitNothing() throws {
		let count = answersAfterStart { _ in }
		var owner = try XCTUnwrap(try acquire().owner)
		XCTAssertNotNil(try offMainThread { try owner.repairAndStartCore() })
		let whole = count()
		XCTAssertGreaterThan(whole, 2)
		for moment in 1...whole {
			try renew()
			_ = answersAfterStart { [fixture] in if $0 == moment { fixture?.users = (0, 501) } }
			owner = try XCTUnwrap(try acquire().owner)
			XCTAssertThrowsError(try offMainThread { _ = try owner.repairAndStartCore() }, "\(moment)")
			fixture.users = (0, 0)
			XCTAssertTrue(try fixture.contents(fixture.support).contains(".runtime-service-journal"), "\(moment)")
			XCTAssertTrue(owner.touchedService())
			XCTAssertFalse(owner.retireCommittedObservations(), "\(moment)")
		}
	}

	/// The start and its service file each look at the Core before the ledger goes: it ends just before the last look.
	func testACoreThatEndsBeforeTheLastLookIsNotCommitted() throws {
		var count = answersAfterStart { _ in }, owner = try XCTUnwrap(try acquire().owner)
		let core = try XCTUnwrap(try offMainThread { try owner.repairAndStartCore() }), whole = count()
		XCTAssertTrue(core.startedCoreObservation(forProvision: owner))
		let look = count() - whole
		XCTAssertGreaterThan(look, 0)

		try renew()
		count = answersAfterStart { _ in }
		let answer = fixture.instead, last = 1 + 3 * look
		fixture.instead = { arguments in
			_ = try answer(arguments)
			return count() >= last && arguments[0] == "print" ? .init(status: 113, bytes: Data()) : nil
		}
		owner = try XCTUnwrap(try acquire().owner)
		assertRefuses(.cleanupPending) { _ = try owner.repairAndStartCore() }
		XCTAssertEqual(count(), last, "launchd was asked for it once, then once a look")
		XCTAssertTrue(try fixture.contents(fixture.support).contains(".runtime-service-journal"))
	}

	/// A start that is over lends its lock no more, and says why once: it asks nothing of a service file it gave back.
	func testACommittedStartIsRefusedInOneLine() throws {
		let owner = try XCTUnwrap(try acquire().owner)
		XCTAssertNotNil(try offMainThread { try owner.repairAndStartCore() })
		OwnedRuntimeInstallTrail.recordsRefusalsForTests = true
		defer { OwnedRuntimeInstallTrail.recordsRefusalsForTests = false }
		let lent = try capturingInstallTrail { (try? owner.withCoreNamespace { _ in }) != nil }
		XCTAssertFalse(lent.result)
		XCTAssertEqual(lent.trail.filter { $0.hasPrefix("refused-cleanupPending") }.count, 1, lent.trail.joined(separator: ", "))
	}

	func testACommittedStartIsGivenBackOnceAndAnsweredTwice() throws {
		let owner = try XCTUnwrap(try acquire().owner)
		let core = try XCTUnwrap(try offMainThread { try owner.repairAndStartCore() })
		assertRefuses(.cleanupPending, "nothing is pending any more") { try owner.withCoreNamespace { _ in } }
		XCTAssertTrue(try offMainThread { core.retireStartedObservation(forProvision: owner) })
		fixture.users = (0, 501)
		XCTAssertFalse(owner.retireCommittedObservations())
		fixture.users = (0, 0)
		XCTAssertTrue(owner.retireCommittedObservations())
		XCTAssertTrue(owner.retireCommittedObservations(), "the same answer")
		XCTAssertNotNil(try acquire().owner, "the lock is free")
	}

	/// The Core ended just before its installer leaves: the provision alone would still let go well.
	func testACoreThatEndedIsNotReportedAsLeftRunning() throws {
		for repair in [false, true] {
			try renew()
			if !repair { try FileManager.default.removeItem(at: fixture.services.appendingPathComponent(Fixture.corePlist)) }
			let owner = try XCTUnwrap(try acquire().owner)
			let steps = repair ? OwnedRuntimeServiceSteps(repairing: owner) : OwnedRuntimeServiceSteps(installing: owner)
			let release = try offMainThread { try steps.startCore() }
			fixture.stopCore()
			XCTAssertFalse(try offMainThread { release() }, "repair \(repair)")
			XCTAssertTrue(owner.retireCommittedObservations(), "repair \(repair)")
		}
	}

	func testAServiceFileChangedAfterARefusedStartLendsNothing() throws {
		fixture.instead = { $0[0] == "bootstrap" ? .init(status: 5, bytes: Data()) : nil }
		let owner = try XCTUnwrap(try acquire().owner)
		assertRefuses(.cleanupPending) { _ = try owner.repairAndStartCore() }
		XCTAssertNoThrow(try owner.withCoreNamespace { _ in })
		try Data("another".utf8).write(to: fixture.services.appendingPathComponent(Fixture.corePlist))
		assertRefuses(.cleanupPending) { try owner.withCoreNamespace { _ in XCTFail("the service file is another's") } }
	}

	func testAServiceFileStaysWhenTheRightsToRemoveItAreGone() throws {
		try FileManager.default.removeItem(at: fixture.services.appendingPathComponent(Fixture.corePlist))
		try Fixture.write("{}", to: fixture.support.appendingPathComponent("RemapRuntime/config/core.json"))
		let owner = try XCTUnwrap(try acquire().owner)
		assertRefuses(.source) { _ = try owner.provisionAndStartCore() }
		fixture.users = (0, 501)
		XCTAssertFalse(owner.rollbackUnregisteredPlist())
		XCTAssertEqual(try fixture.contents(fixture.services), [Fixture.corePlist])
		fixture.users = (0, 0)
		XCTAssertTrue(owner.rollbackUnregisteredPlist())
	}

	/// A provision whose Core launchd refused, or whose data folders held a configuration before launchd was asked.
	private func stopped(beforeLaunchd: Bool) throws -> (owner: Provision, custody: OwnedRuntimeCorePlistCustody) {
		try renew()
		fixture.instead = { $0[0] == "bootstrap" ? .init(status: 5, bytes: Data()) : nil }
		try FileManager.default.removeItem(at: fixture.services.appendingPathComponent(Fixture.corePlist))
		if beforeLaunchd { try Fixture.write("{}", to: fixture.support.appendingPathComponent("RemapRuntime/config/core.json")) }
		let owner = try XCTUnwrap(try acquire().owner)
		assertRefuses(beforeLaunchd ? .source : .cleanupPending) { _ = try owner.provisionAndStartCore() }
		let custody = Mirror(reflecting: owner).children.first { $0.label == "custody" }?.value as? OwnedRuntimeCorePlistCustody
		return (owner, try XCTUnwrap(custody))
	}
	/// Takes the rights away at this question alone, and answers how many were asked.
	private func rights(lostAt lost: Int = 0, during body: () throws -> Void) rethrows -> Int {
		var questions = 0
		rightsAnswer = { questions += 1; return questions == lost ? (0, 501) : nil }
		defer { rightsAnswer = { nil } }
		try body()
		return questions
	}

	/// The provision asks for its rights itself, beside what its service file asks: one more loss is seen.
	func testTheProvisionLooksAtItselfBesideItsServiceFile() throws {
		var (owner, custody) = try stopped(beforeLaunchd: false)
		let look = rights { XCTAssertTrue(custody.current()) }
		_ = try rights(lostAt: look + 1) { XCTAssertThrowsError(try owner.withCoreNamespace { _ in XCTFail("lent") }) }

		(owner, custody) = try stopped(beforeLaunchd: true)
		let removal = rights { XCTAssertTrue(custody.rollbackUnregistered()) }
		(owner, custody) = try stopped(beforeLaunchd: true)
		_ = rights(lostAt: removal + 1) { XCTAssertFalse(owner.rollbackUnregisteredPlist()) }
	}

	// ===================================
	// ===== 1.5) The keyboard's job =====
	// ===================================

	func testTheKeyboardsJobIsNeverStartedFromTheMainThreadNorWithoutRights() throws {
		let owner = try XCTUnwrap(try acquire().owner)
		XCTAssertThrowsError(try OwnedRuntimeVirtualHIDProvisionOwner.provision(within: owner)) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .principal)
		}
		for users: (uid_t, uid_t) in [(0, 501), (0, 0)] {
			fixture.users = users; fixture.publisherUsers = users.1 == 0 ? (502, 502) : (501, 501)
			assertRefuses(.principal) { try OwnedRuntimeVirtualHIDProvisionOwner.provision(within: owner) }
		}
		XCTAssertEqual(fixture.asked, [])
	}

	/// The rights come back at once: the first refusal stands.
	func testRightsLostAtTheFirstQuestionStopTheKeyboardsJob() throws {
		let owner = try XCTUnwrap(try acquire().owner)
		let asked = try rights { XCTAssertNoThrow(try owner.verifyForPlistCustody()) }
		for lost in 1...asked + 1 {
			_ = rights(lostAt: lost) { assertRefuses(.principal, "\(lost)") { try OwnedRuntimeVirtualHIDProvisionOwner.provision(within: owner) } }
		}
		XCTAssertEqual(fixture.asked, [])
	}

	func testAnInstallRefusesAKeyboardJobThatIsLoaded() throws {
		fixture.loaded.insert(Fixture.daemonTarget)
		let owner = try XCTUnwrap(try acquire().owner)
		assertRefuses(.destination) { try OwnedRuntimeVirtualHIDProvisionOwner.provision(within: owner) }
		XCTAssertNoThrow(try offMainThread { try OwnedRuntimeVirtualHIDProvisionOwner.provision(within: owner, adoptExisting: true) })
		XCTAssertEqual(fixture.asked, ["print " + Fixture.daemonTarget, "print " + Fixture.daemonTarget])
	}

	/// Whatever this computer has: the program counts when only the administrator can change it.
	func testTheKeyboardsProgramIsTheOneOnThisComputer() {
		let place = OwnedVirtualHIDDaemonReportReference.daemonExecutable
		let attributes = try? FileManager.default.attributesOfItem(atPath: place)
		let mode = attributes?[.posixPermissions] as? Int ?? 0o777, owner = attributes?[.ownerAccountID] as? Int
		let expected = attributes?[.type] as? FileAttributeType == .typeRegular && owner == 0 && mode & 0o022 == 0
		XCTAssertEqual(OwnedRuntimeVirtualHIDProvisionOwner.daemonInstalled(), expected)
	}
}
#endif
