// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreServiceStartedTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Service Started Tests
// DESCRIPTION:
// The Core an install just started: it is observed by one thread at a time,
// given back once and whole, and an answer of launchd or a file in doubt keeps
// everything held. A real process plays the Core.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreServiceStartedTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Fixture = OwnedRuntimeHelperFixture
	private typealias Owner = OwnedRuntimeCoreServiceOwner
	private typealias Provision = OwnedRuntimeCoreProvisionOwner
	private var fixture: Fixture!

	override func setUpWithError() throws { try begin() }
	override func tearDownWithError() throws { try fixture?.remove(); fixture = nil }
	private func begin() throws {
		fixture = try Fixture()
		try fixture.writeInstalled()
		try FileManager.default.removeItem(at: fixture.services.appendingPathComponent(Fixture.corePlist))
	}
	private func renew() throws { try fixture?.remove(); try begin() }
	private func started() throws -> (Provision, Owner) {
		let provision = try XCTUnwrap(try offMainThread { Provision.acquire(self.fixture.site) })
		return (provision, try offMainThread { try provision.provisionAndStartCore() })
	}
	private func observed(_ owner: Owner, _ provision: Provision) throws -> Bool { try offMainThread { owner.startedCoreObservation(forProvision: provision) } }
	private func givenBack(_ owner: Owner, _ provision: Provision) throws -> Bool { try offMainThread { owner.retireStartedObservation(forProvision: provision) } }

	/// The provision's start failed after the job was loaded: its namespace may then be lent, never to the main thread.
	func testTheMainThreadIsNotLentTheCoreOfAProvision() throws {
		let provision = try XCTUnwrap(try offMainThread { Provision.acquire(self.fixture.site) })
		fixture.instead = { [unowned self] in
			guard $0[0] == "kickstart" else { return nil }
			try fixture.startCore()
			return .init(status: 1, bytes: Data())
		}
		XCTAssertThrowsError(try offMainThread { try provision.provisionAndStartCore() })
		XCTAssertNil(Owner.acquire(afterProvision: provision, fixture.site))
		XCTAssertNotNil(try offMainThread { Owner.acquire(afterProvision: provision, self.fixture.site) })
	}

	func testACoreInDoubtIsNeitherObservedNorGivenBack() throws {
		let cases: [(String, () -> Void)] = [
			("another signer", { [unowned self] in fixture.coreLeaf = Data("another".utf8) }),
			("launchd does not answer", { [unowned self] in fixture.instead = { _ in throw OwnedRuntimeInstallFailure.cleanupPending } }),
			("a file of the runtime", { [unowned self] in XCTAssertEqual(chmod(fixture.runtime.appendingPathComponent("licence").path, 0o600), 0) }),
		]
		for (name, change) in cases {
			let (provision, owner) = try started()
			change()
			let files = steadyOpenFileCount()
			XCTAssertFalse(try observed(owner, provision), name)
			XCTAssertFalse(try givenBack(owner, provision), name)
			XCTAssertEqual(openFileCount(), files, "\(name): everything is still held")
			try renew()
		}
	}

	/// Everything that was held is given back, or the caller is told, each time it asks.
	func testAnObservationThatCannotBeGivenBackIsTold() throws {
		let held: [(String, [MirrorPath])] = [
			("the exit notice", ["monitor", "some", "descriptor"]), ("the helper", ["helperTree", "ancestors", 0]),
			("the runtime", ["runtimeTree", "ancestors", 0]), ("the service file", ["plistFile", "descriptor"]),
			("the identity", ["publisher", "descriptor"]),
		]
		for (name, path) in held {
			let (provision, owner) = try started()
			let number = try XCTUnwrap(Self.find(path, in: owner) as? Int32, name)
			// The last question before everything is given back.
			fixture.instead = { [unowned self] _ in fixture.instead = { _ in nil }; XCTAssertEqual(Darwin.close(number), 0); return nil }
			XCTAssertFalse(try givenBack(owner, provision), name)
			XCTAssertFalse(try givenBack(owner, provision), "\(name): it stays told")
			try renew()
		}
		let (provision, owner) = try started()
		XCTAssertTrue(try givenBack(owner, provision))
		XCTAssertTrue(try givenBack(owner, provision))
	}
	private static func find(_ path: [MirrorPath], in owner: Owner) -> Any? {
		path.reduce(owner as Any?) { value, step in value.flatMap { Mirror(reflecting: $0).descendant(step) } }
	}

	func testACoreGivenBackIsNeitherStoppedNorProved() throws {
		let (provision, owner) = try started()
		XCTAssertTrue(try givenBack(owner, provision))
		fixture.forgetAsked()
		XCTAssertFalse(try offMainThread { owner.requestRetirement() })
		fixture.stopCore(); fixture.loaded = []
		XCTAssertFalse(try offMainThread { owner.retiredCore() != nil })
		XCTAssertFalse(try observed(owner, provision))
		XCTAssertEqual(fixture.asked, [])
	}

	/// One thread waits for launchd; whatever another one asks meanwhile waits for it.
	func testTheOwnerServesOneThreadAtATime() throws {
		let questions: [(String, (Owner, Provision) -> Void)] = [
			("observe", { _ = $0.startedCoreObservation(forProvision: $1) }),
			("prove", { owner, _ in _ = owner.retiredCore() }),
			("stop", { owner, _ in _ = owner.requestRetirement() }),
			("give back", { _ = $0.retireStartedObservation(forProvision: $1) }),
		]
		for (name, question) in questions {
			let (provision, owner) = try started()
			let inside = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
			let first = DispatchSemaphore(value: 0), second = DispatchSemaphore(value: 0)
			fixture.instead = { [unowned self] _ in fixture.instead = { _ in nil }; inside.signal(); release.wait(); return nil }
			Thread.detachNewThread { _ = owner.startedCoreObservation(forProvision: provision); first.signal() }
			inside.wait()
			Thread.detachNewThread { question(owner, provision); second.signal() }
			XCTAssertEqual(second.wait(timeout: .now() + 0.15), .timedOut, name)
			release.signal()
			first.wait(); second.wait()
			try renew()
		}
	}
#endif
}
