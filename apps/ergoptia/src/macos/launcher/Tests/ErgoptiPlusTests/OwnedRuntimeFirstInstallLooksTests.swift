// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeFirstInstallLooksTests.swift

// ==============================================================================
// MODULE: Owned Runtime First Install Looks Tests
// DESCRIPTION:
// The first install publishes a folder the administrator owns: its identity, its
// files, the copy and the two system folders are looked at again up to the last
// step. One of them changes alone, and what the user is left with is exact.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeFirstInstallLooksTests: XCTestCase {
	private typealias Fixture = OwnedRuntimeHelperFixture
	private typealias Owner = OwnedRuntimeFirstInstallOwner
	private typealias Publication = OwnedRuntimeFirstPublication
	private var fixture: Fixture!
	private let ledger = ".runtime-install-journal"

	override func setUpWithError() throws { fixture = try Fixture() }
	override func tearDownWithError() throws {
		guard let made = fixture else { return }
		XCTAssertEqual(chmod(made.services.path, 0o755), 0)
		try made.remove(); fixture = nil
	}
	private func renew() throws { try fixture.remove(); fixture = try Fixture() }
	private func acquire() -> Owner? { Owner.acquire(fixture.site.helper, place: fixture.place()) }
	private func assertPublishes(nothing expected: OwnedRuntimeInstallFailure, _ owner: Owner, _ name: String, line: UInt = #line) throws {
		let before = try fixture.contents(fixture.support)
		XCTAssertThrowsError(try offMainThread { try owner.publishFirstInstallation() }, name, line: line) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line)
		}
		XCTAssertEqual(owner.snapshot(), .refused, name, line: line)
		XCTAssertEqual(try fixture.contents(fixture.support), before, name, line: line)
	}

	// ===========================
	// ===== 1.1) The helper =====
	// ===========================

	func testWhatIsLostWhileTheProductsAreCheckedIsSeen() throws {
		for name in ["its identity", "its lock"] {
			try renew()
			let identities = OwnedRuntimeTakenIdentities(fixture), lock = fixture.support.path + "/.runtime-service-lifecycle-lock"
			fixture.site.helper.validateInstalled = { _, _ in
				if name == "its identity" { identities.lost = [0] } else { XCTAssertEqual(Darwin.unlink(lock), 0) }
			}
			XCTAssertNil(acquire(), name)
		}
	}

	func testWhatIsLostBeforeThePublicationPublishesNothing() throws {
		for name in ["its identity", "its rights", "its signer"] {
			try renew()
			let identities = OwnedRuntimeTakenIdentities(fixture)
			let owner = try XCTUnwrap(acquire(), name)
			switch name {
			case "its identity": identities.lost = [0]
			case "its rights": fixture.users = (0, 501)
			default: fixture.leaf = Data("another".utf8)
			}
			try assertPublishes(nothing: .principal, owner, name)
		}
	}

	/// The signer is asked for itself: the identity and the lock still have the right one when only its own answer changes.
	func testTheSignerIsAskedApartFromTheIdentity() throws {
		_ = OwnedRuntimeTakenIdentities(fixture)
		let certificate = fixture.site.helper.surroundings.system.certificate
		var changed = false
		fixture.site.helper.surroundings.system.certificate = { changed ? Data("another".utf8) : certificate($0) }
		fixture.site.helper.validateInstalled = { _, _ in changed = true }
		XCTAssertNil(acquire(), "while the products are checked")

		changed = false
		fixture.site.helper.validateInstalled = { _, _ in }
		let owner = try XCTUnwrap(acquire())
		try offMainThread { try owner.publishFirstInstallation() }
		XCTAssertTrue(owner.authorizesBootstrapStageRetirement())
		changed = true
		XCTAssertFalse(owner.authorizesBootstrapStageRetirement(), "after the publication")
	}

	/// The administrator's shell reads these words, and a report of a crash or a hang the name of the queue.
	func testTheWordsOfAnInstallAndItsQueueAreTheKnownOnes() throws {
		typealias Result = OwnedRuntimeInstallerEntry.Result
		XCTAssertEqual([Result.filesPublishedStagingRetired, .filesPublishedCleanupPending, .refused, .cleanupPending].map(\.rawValue),
					   ["files-published-staging-retired", "files-published-cleanup-pending", "refused", "cleanup-pending"])
		// Swift names this question differently on each system: it is asked by its name in C. No queue means the current one.
		typealias Label = @convention(c) (UnsafeRawPointer?) -> UnsafePointer<CChar>
		let label = unsafeBitCast(try XCTUnwrap(dlsym(dlopen(nil, RTLD_NOW), "dispatch_queue_get_label")), to: Label.self)
		var place = fixture.place(), queue = ""
		place.createJournal = { queue = String(cString: label(nil)); return nil }
		XCTAssertEqual(OwnedRuntimeInstallerEntry.runFirstInstallation(fixture.site.helper, place: place), .cleanupPending)
		XCTAssertEqual(queue, Identifiers.ServiceLabels.macosCore + ".first-install")
	}

	/// The helper's files, the image its lock leases and the products it carries, each in a place of its own.
	private func apart() throws -> [URL] {
		let resources = fixture.root.appendingPathComponent("Carried"), helper = fixture.root.appendingPathComponent("Same.app")
		try fixture.writeProducts(in: resources.appendingPathComponent("OwnedRuntime"))
		try Fixture.write("helper", to: helper.appendingPathComponent("program"))
		_ = OwnedRuntimeTakenIdentities(fixture)
		var answers = 0
		let leased = fixture.helper
		fixture.site.helper.surroundings.bundle = { answers += 1; return answers <= 2 ? leased : helper }
		fixture.site.helper.resources = { resources }
		return [helper.appendingPathComponent("program"), resources.appendingPathComponent("OwnedRuntime/licence")]
	}

	func testTheHelpersFilesAndItsProductsAreEachLookedAtAgain() throws {
		for index in 0..<2 {
			try renew()
			var file = try apart()[index]
			fixture.site.helper.validateInstalled = { [file] _, _ in XCTAssertEqual(chmod(file.path, 0o600), 0) }
			XCTAssertNil(acquire(), file.path)
			try renew()
			file = try apart()[index]
			let owner = try XCTUnwrap(acquire(), file.path)
			XCTAssertEqual(chmod(file.path, 0o600), 0)
			try assertPublishes(nothing: .mutated, owner, file.path)
		}
	}

	func testEveryFolderThatIsCheckedIsNamedAsAFolder() throws {
		var checked: [URL] = []
		fixture.site.helper.validateInstalled = { url, _ in checked.append(url) }
		let owner = try XCTUnwrap(acquire())
		try offMainThread { try owner.publishFirstInstallation() }
		XCTAssertEqual(checked.count, 3)
		for url in checked { XCTAssertTrue(url.hasDirectoryPath, url.path) }
	}

	func testEveryQuestionWaitsForTheEndOfAPublication() throws {
		let inside = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
		var place = fixture.place()
		let create = place.createJournal
		place.createJournal = { inside.signal(); go.wait(); return create() }
		let owner = try XCTUnwrap(Owner.acquire(fixture.site.helper, place: place))
		let calls: [(String, () -> Void)] = [
			("publishes", { try? owner.publishFirstInstallation() }), ("rolls back", { _ = owner.rollbackUnpublishedFiles() }),
			("lets the stage go", { _ = owner.authorizesBootstrapStageRetirement() }), ("lends its lock", { try? owner.withPublishedNamespace { _ in } }),
			("tells its state", { _ = owner.snapshot() }),
		]
		let first = DispatchGroup()
		first.enter()
		Thread.detachNewThread { try? owner.publishFirstInstallation(); first.leave() }
		inside.wait()
		let answers = calls.map { name, call -> (String, DispatchSemaphore) in
			let answered = DispatchSemaphore(value: 0)
			Thread.detachNewThread { call(); answered.signal() }
			return (name, answered)
		}
		usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
		for (name, answered) in answers { XCTAssertEqual(answered.wait(timeout: .now()), .timedOut, name) }
		go.signal()
		for (name, answered) in answers { XCTAssertEqual(answered.wait(timeout: .now() + 10), .success, name) }
		first.wait()
		XCTAssertEqual(owner.snapshot(), .filesPublished)
	}

	// ================================
	// ===== 1.2) The publication =====
	// ================================

	func testAnInstallPublishesAmongTheSystemsServicesUnlessToldOtherwise() {
		let place = Publication.Place(parent: fixture.support)
		XCTAssertEqual(place.daemons.path, "/Library/LaunchDaemons")
		XCTAssertTrue(place.daemons.hasDirectoryPath)
		XCTAssertTrue(place.protected, "both folders must belong to root")
	}

	/// A publication of the fixture's products, with what happens at each look at the helper and at its end.
	private func publication(looks: @escaping (Int) throws -> Void = { _ in },
							 finish: @escaping (OwnedRuntimeInstallJournal) throws -> Void = { try $0.fixtureFinishPublished() }) throws -> Publication {
		let support = fixture.support
		var count = 0
		return Publication(source: try OwnedRuntimeInstallTree(root: fixture.payload, protected: false),
			place: .init(parent: support, daemons: fixture.services, protected: false,
						 createJournal: { try? OwnedRuntimeInstallJournal.fixtureCreate(parent: support) }, finishJournal: finish),
			verify: { count += 1; try looks(count) }, validate: { _ in })
	}
	private func assertStops(_ publication: Publication, _ expected: OwnedRuntimeInstallFailure, _ state: Publication.State, line: UInt = #line) {
		XCTAssertThrowsError(try publication.publish(), line: line) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, line: line) }
		XCTAssertEqual(publication.state, state, line: line)
	}

	func testAServicesFolderThatCannotBeSearchedIsNotTakenForEmpty() throws {
		try XCTSkipIf(getuid() == 0, "the system denies nothing to root")
		let before = try fixture.contents(fixture.support)
		XCTAssertEqual(chmod(fixture.services.path, 0o400), 0)
		assertStops(try publication(), .destination, .refused)
		XCTAssertEqual(try fixture.contents(fixture.support), before)
	}

	/// The copy changes after it was checked, just before it takes its final name.
	func testACopyChangedBeforeItsPublicationIsNotAPublishedRuntime() throws {
		let support = fixture.support
		let publication = try publication(looks: { look in
			guard look == 2 else { return }
			let stage = try XCTUnwrap(try FileManager.default.contentsOfDirectory(atPath: support.path).first { $0.hasPrefix(".runtime-install-") && $0 != self.ledger })
			let file = try FileHandle(forWritingTo: support.appendingPathComponent(stage + "/licence"))
			try file.write(contentsOf: Data("LICENCE".utf8))
			try file.close()
		})
		assertStops(publication, .mutated, .cleanupPending)
		XCTAssertTrue(try fixture.contents(support).contains(ledger), "the debt stays written")
	}

	func testAFolderOpenedToOthersAtTheEndIsNotAPublication() throws {
		let support = fixture.support
		var finished = false
		let publication = try publication(looks: { if $0 == 3 { XCTAssertEqual(chmod(support.path, 0o775), 0) } }, finish: { _ in finished = true })
		XCTAssertThrowsError(try publication.publish())
		XCTAssertEqual(publication.state, .cleanupPending)
		XCTAssertFalse(finished)
	}

	func testAPublicationThatCouldNotCloseEverythingIsNotDone() throws {
		let services = fixture.services
		let publication = try publication(finish: { journal in
			try journal.fixtureFinishPublished()
			let number = descriptorNumbers(of: services).first
			XCTAssertEqual(number.map { Darwin.close($0) }, 0)
		})
		assertStops(publication, .cleanupPending, .cleanupPending)
	}

	func testARolledBackInstallHoldsNothingMore() throws {
		let publication = try publication(looks: { if $0 == 2 { throw OwnedRuntimeInstallFailure.principal } })
		let before = steadyOpenFileCount()
		assertStops(publication, .principal, .cleanupPending)
		XCTAssertGreaterThan(openFileCount(), before)
		XCTAssertTrue(publication.rollback())
		XCTAssertEqual(openFileCount(), before)
	}
}
#endif
