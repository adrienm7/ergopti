// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreServiceOwnerTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Service Owner Tests
// DESCRIPTION:
// The running Core is held by its process, its signature, its job and its files
// together. A real process plays it: what differs refuses it, and it counts as
// stopped only once the process is gone and launchd forgot its job.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreServiceOwnerTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Fixture = OwnedRuntimeHelperFixture
	private typealias Owner = OwnedRuntimeCoreServiceOwner
	private var fixture: Fixture!
	private var files = 0

	override func setUpWithError() throws { files = steadyOpenFileCount(); try begin() }
	override func tearDownWithError() throws {
		try fixture.remove(); fixture = nil
		assertOpenFiles(comeBackTo: files, "the owner holds nothing once gone")
	}
	private func begin() throws { fixture = try Fixture(); try fixture.writeInstalled(); try fixture.startCore() }
	private func renew() throws { try fixture.remove(); try begin() }
	private func acquire() throws -> Owner? { try offMainThread { Owner.acquire(self.fixture.site) } }
	private func requestRetirement(_ owner: Owner) throws -> Bool { try offMainThread { owner.requestRetirement() } }
	private func retired(_ owner: Owner) throws -> Owner.RetirementProof? { try offMainThread { owner.retiredCore() } }

	func testTheRunningCoreIsHeldThenStopped() throws {
		let owner = try XCTUnwrap(try acquire())
		XCTAssertNil(try retired(owner), "it runs")
		XCTAssertEqual(fixture.asked, Array(repeating: "print " + Fixture.coreTarget, count: 2))
		XCTAssertFalse(owner.requestRetirement(), "never on the main thread")
		XCTAssertNil(owner.retiredCore())
		XCTAssertTrue(try requestRetirement(owner))
		XCTAssertEqual(fixture.asked.last, "bootout " + Fixture.coreTarget)
		let proof = try XCTUnwrap(try retired(owner))
		XCTAssertTrue(try offMainThread { proof.current() })
		XCTAssertFalse(try requestRetirement(owner), "it is asked once")
	}

	func testTheLockIsHeldAsLongAsTheCoreIs() throws {
		do {
			let owner = try acquire()
			XCTAssertNotNil(owner)
			XCTAssertNil(try acquire())
		}
		XCTAssertNotNil(try acquire())
	}

	/// What differs when the Core is looked for.
	private func differences() -> [(String, () throws -> Void)] {
		let fixture = fixture!, plist = fixture.services.appendingPathComponent(Fixture.corePlist)
		return [
			("no such job", { fixture.loaded = [] }), ("a job that waits", { fixture.endCore() }),
			("a refused question", { fixture.instead = { [unowned fixture] _ in .init(status: 1, bytes: Data(Fixture.description(of: fixture.core).utf8)) } }),
			("an answer that is not text", { fixture.instead = { _ in .init(status: 0, bytes: Data([0xff, 0xfe])) } }),
			("no answer", { fixture.instead = { _ in throw OwnedRuntimeInstallFailure.cleanupPending } }),
			("another process", { fixture.instead = { _ in .init(status: 0, bytes: Data(Fixture.description(of: getppid()).utf8)) } }),
			("a process that is gone", { fixture.instead = { _ in .init(status: 0, bytes: Data(Fixture.description(of: Int32.max).utf8)) } }),
			("another signer", { fixture.coreLeaf = Data("another".utf8) }), ("no signer", { fixture.coreLeaf = nil }),
			("an invalid signature", { fixture.coreStatus = errSecCSReqFailed }), ("another role", { fixture.coreFields = fixture.helperFields }),
			("a program elsewhere", { fixture.corePlace = fixture.runtime.appendingPathComponent(Fixture.coreName) }), ("no place", { fixture.corePlace = nil }),
			("no file", { fixture.fileStatus = errSecCSUnsigned }),
			("no runtime", { try FileManager.default.removeItem(at: fixture.runtime) }), ("no service file", { XCTAssertEqual(unlink(plist.path), 0) }),
			("another service file", { try Fixture.write("<plist/>", to: plist) }),
			("a service file others change", { XCTAssertEqual(chmod(plist.path, 0o666), 0) }),
		]
	}
	func testAnythingThatDiffersIsNotTheCore() throws {
		for index in 0..<differences().count {
			let (name, change) = differences()[index]
			try change()
			XCTAssertNil(try acquire(), name)
			fixture.answerWell(); fixture.instead = { _ in nil }
			let lock = OwnedRuntimeServiceLifecycleLock.acquireExclusive(fixture.site.helper)
			XCTAssertNotNil(lock, "\(name): the lock is free again")
			_ = lock?.retire()
			try renew()
		}
	}
	func testTheBundleOfTheCoreIsItsPlaceToo() throws {
		let program = URL(fileURLWithPath: Fixture.coreProgram)
		fixture.corePlace = program.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
		XCTAssertNotNil(try acquire())
	}

	/// The same differences once it is held, and the losses of the helper itself: nothing is asked to stop.
	func testAHeldCoreThatChangedIsNotStopped() throws {
		let count = differences().count + fixture.losses().count
		for index in 0..<count {
			let owner = try XCTUnwrap(try acquire())
			let known = differences().count
			let (name, change) = index < known ? differences()[index] : fixture.losses()[index - known]
			try change()
			XCTAssertFalse(try requestRetirement(owner), name)
			XCTAssertFalse(fixture.asked.contains { $0.hasPrefix("bootout") }, name)
			XCTAssertNil(try retired(owner), name)
			try renew()
		}
	}

	func testARefusalIsFinalForThisOwner() throws {
		let owner = try XCTUnwrap(try acquire()), signer = fixture.coreLeaf
		fixture.coreLeaf = nil
		XCTAssertFalse(try requestRetirement(owner))
		fixture.coreLeaf = signer
		XCTAssertFalse(try requestRetirement(owner))
		XCTAssertFalse(fixture.asked.contains { $0.hasPrefix("bootout") })
	}

	func testACoreThatOnlyChangedItsProcessIsAnotherOne() throws {
		let owner = try XCTUnwrap(try acquire())
		let first = try XCTUnwrap(fixture.core)
		try fixture.startCore()
		XCTAssertFalse(try requestRetirement(owner))
		OwnedRuntimeInstalledPeerFixture.end(first)
	}

	/// The process ended by itself: that is not the stop this owner asked for.
	func testACoreThatLeftByItselfIsNotAStopItAskedFor() throws {
		let owner = try XCTUnwrap(try acquire())
		fixture.stopCore(); fixture.loaded = []
		XCTAssertNil(try retired(owner))
		XCTAssertFalse(try requestRetirement(owner))
	}

	func testAStopThatIsNotWholeIsNotOne() throws {
		let cases: [(String, Bool, ([String]) throws -> Fixture.Answer?)] = [
			("bootout refused", false, { $0[0] == "bootout" ? .init(status: 5, bytes: Data()) : nil }),
			("bootout unanswered", false, { if $0[0] == "bootout" { throw OwnedRuntimeInstallFailure.cleanupPending }; return nil }),
			("the process stays", true, { $0[0] == "bootout" ? .init(status: 0, bytes: Data()) : nil }),
			("the job stays", true, { [unowned self] in if $0[0] == "bootout" { fixture.stopCore(); return .init(status: 0, bytes: Data()) }; return nil }),
		]
		for (name, asked, instead) in cases {
			let owner = try XCTUnwrap(try acquire())
			fixture.instead = instead
			XCTAssertEqual(try requestRetirement(owner), asked, name)
			XCTAssertNil(try retired(owner), name)
			fixture.instead = { _ in nil }
			if name != "the process stays" {
				fixture.loaded = []; fixture.stopCore()
				XCTAssertNil(try retired(owner), "\(name): it stays refused")
			}
			try renew()
		}
	}
	func testAStopIsProvedOnlyWithWhatItBeganWith() throws {
		for index in 0..<fixture.losses().count {
			let owner = try XCTUnwrap(try acquire())
			let loss = fixture.losses()[index]
			XCTAssertTrue(try requestRetirement(owner))
			try loss.lose()
			XCTAssertEqual(try retired(owner) == nil, !loss.name.contains("rights"), loss.name)
			try renew()
		}
		let owner = try XCTUnwrap(try acquire())
		XCTAssertTrue(try requestRetirement(owner))
		XCTAssertEqual(unlink(fixture.services.appendingPathComponent(Fixture.corePlist).path), 0)
		XCTAssertNil(try retired(owner), "its service file is gone")
	}
#endif
}
