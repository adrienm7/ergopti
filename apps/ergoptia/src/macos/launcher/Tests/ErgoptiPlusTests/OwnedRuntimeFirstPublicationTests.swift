// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeFirstPublicationTests.swift

// ==============================================================================
// MODULE: Owned Runtime First Publication Tests
// DESCRIPTION:
// The first install of the runtime's files, with real folders in place of the
// system's: what is published, what each refusal leaves on the disk, and what a
// rollback removes once the install stopped halfway.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeFirstPublicationTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private var root: URL!
	private var parent: URL { root.appendingPathComponent("Support") }
	private var daemons: URL { root.appendingPathComponent("Daemons") }
	private var payload: URL { root.appendingPathComponent("Payload") }
	private let ledger = ".runtime-install-journal"

	override func setUpWithError() throws {
		root = try OwnedRuntimeFixtureDirectory.create()
		for folder in [parent, daemons, payload.appendingPathComponent("App")] {
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		}
		try Data("program".utf8).write(to: payload.appendingPathComponent("App/main"))
		try Data("licence".utf8).write(to: payload.appendingPathComponent("licence"))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

	private final class Checks {
		var verified = 0, validated: [String] = []
		var onVerify: (Int) throws -> Void = { _ in }, onValidate: (URL) throws -> Void = { _ in }
	}

	private func publication(_ checks: Checks = Checks(), journal: (() -> OwnedRuntimeInstallJournal?)? = nil,
							 finish: @escaping (OwnedRuntimeInstallJournal) throws -> Void = { try $0.fixtureFinishPublished() }) throws
		-> OwnedRuntimeFirstPublication {
		let parent = parent
		return OwnedRuntimeFirstPublication(source: try OwnedRuntimeInstallTree(root: payload, protected: false),
			place: .init(parent: parent, daemons: daemons, protected: false,
						 createJournal: journal ?? { try? OwnedRuntimeInstallJournal.fixtureCreate(parent: parent) }, finishJournal: finish),
			verify: { checks.verified += 1; try checks.onVerify(checks.verified) },
			validate: { checks.validated.append($0.lastPathComponent); try checks.onValidate($0) })
	}
	private func contents(_ folder: URL? = nil) throws -> [String] {
		try FileManager.default.contentsOfDirectory(atPath: (folder ?? parent).path).sorted()
	}
	private func assertStops(_ publication: OwnedRuntimeFirstPublication, _ expected: OwnedRuntimeInstallFailure,
							 _ state: OwnedRuntimeFirstPublication.State, _ name: String = "", line: UInt = #line) {
		XCTAssertThrowsError(try publication.publish(), name, line: line) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line)
		}
		XCTAssertEqual(publication.state, state, name, line: line)
	}

	func testTheFilesArePublishedWholeAndNothingElseStays() throws {
		let descriptor = nextFreeDescriptor()
		let checks = Checks()
		do {
			let publication = try publication(checks)
			XCTAssertEqual(publication.state, .held)
			try publication.publish()
			XCTAssertEqual(publication.state, .filesPublished)
			XCTAssertFalse(publication.rollback(), "a published runtime is never rolled back")
			assertStops(publication, .destination, .filesPublished, "a second time")
		}
		XCTAssertEqual(try contents(), ["Runtime"])
		XCTAssertEqual(try contents(parent.appendingPathComponent("Runtime")), ["App", "licence"])
		XCTAssertEqual(try Data(contentsOf: parent.appendingPathComponent("Runtime/App/main")), Data("program".utf8))
		XCTAssertEqual(try contents(payload), ["App", "licence"])
		XCTAssertEqual(checks.verified, 3, "before anything, before and after the publication")
		XCTAssertEqual(checks.validated.count, 2)
		XCTAssertTrue(checks.validated[0].hasPrefix(".runtime-install-"))
		XCTAssertEqual(checks.validated[1], "Runtime")
		XCTAssertEqual(nextFreeDescriptor(), descriptor)
	}

	func testAnExistingRuntimeOrServiceIsLeftAsItIs() throws {
		let plist = Identifiers.ServiceLabels.macosCore + ".plist"
		for (folder, name) in [(parent, "Runtime"), (daemons, plist)] {
			let place = folder.appendingPathComponent(name)
			for link in [false, true] {
				if link { XCTAssertEqual(symlink("absent", place.path), 0) } else { try Data("mine".utf8).write(to: place) }
				let publication = try publication()
				assertStops(publication, .destination, .refused, "\(name) \(link)")
				XCTAssertFalse(publication.rollback(), "nothing was written")
				XCTAssertEqual(try contents(parent) + contents(daemons), [name])
				XCTAssertEqual(unlink(place.path), 0)
			}
		}
	}

	func testARefusalBeforeTheJournalWritesNothing() throws {
		let checks = Checks()
		checks.onVerify = { _ in throw OwnedRuntimeInstallFailure.principal }
		assertStops(try publication(checks), .principal, .refused)
		try FileManager.default.removeItem(at: daemons)
		XCTAssertThrowsError(try publication().publish())
		XCTAssertEqual(try contents(), [])
	}

	/// Another helper holds the journal: this one leaves it, and says there is something to finish.
	func testAnotherInstallInProgressIsLeftToFinish() throws {
		let publication = try publication(journal: { nil })
		assertStops(publication, .cleanupPending, .cleanupPending)
		XCTAssertFalse(publication.rollback(), "its files are not this install's")
		XCTAssertEqual(try contents(), [])
	}

	func testAnInstallStoppedBeforeItsPublicationIsRolledBackWhole() throws {
		for (name, moment) in [("the copy is not the signed products", 0), ("the rights are gone", 2)] {
			let checks = Checks()
			checks.onValidate = { _ in if moment == 0 { throw OwnedRuntimeInstallFailure.signature } }
			checks.onVerify = { if $0 == moment { throw OwnedRuntimeInstallFailure.principal } }
			let publication = try publication(checks)
			assertStops(publication, moment == 0 ? .signature : .principal, .cleanupPending, name)
			let left = try contents()
			XCTAssertEqual(left.count, 2, name)
			XCTAssertEqual(left[0], ledger < left[1] ? ledger : left[0])
			XCTAssertFalse(left.contains("Runtime"))
			XCTAssertTrue(publication.rollback(), name)
			XCTAssertEqual(publication.state, .refused)
			XCTAssertEqual(try contents(), [], name)
			XCTAssertFalse(publication.rollback(), "once")
		}
	}

	func testARollbackNeedsTheRightsAndKeepsTheFilesOfSomeoneElse() throws {
		let checks = Checks()
		checks.onValidate = { _ in throw OwnedRuntimeInstallFailure.signature }
		let publication = try publication(checks)
		assertStops(publication, .signature, .cleanupPending)
		checks.onVerify = { _ in throw OwnedRuntimeInstallFailure.principal }
		let left = try contents()
		XCTAssertFalse(publication.rollback())
		XCTAssertEqual(try contents(), left)
		checks.onVerify = { _ in }
		let stage = try XCTUnwrap(left.first { $0 != ledger })
		try Data("mine".utf8).write(to: parent.appendingPathComponent(stage + "/notes"))
		XCTAssertFalse(publication.rollback())
		XCTAssertEqual(try Data(contentsOf: parent.appendingPathComponent(stage + "/notes")), Data("mine".utf8))
		XCTAssertEqual(publication.state, .cleanupPending)
	}

	/// Once the folder has its final name, a service may already use it: it stays, with its journal.
	func testAnInstallStoppedAfterItsPublicationIsNeverRemoved() throws {
		let changes: [(String, OwnedRuntimeInstallFailure, (Checks) -> Void)] = [
			("the products changed", .signature, { $0.onValidate = { if $0.lastPathComponent == "Runtime" { throw OwnedRuntimeInstallFailure.signature } } }),
			("the rights are gone", .principal, { $0.onVerify = { if $0 == 3 { throw OwnedRuntimeInstallFailure.principal } } }),
			("a file changed", .mutated, {
				$0.onValidate = { url in
					guard url.lastPathComponent == "Runtime" else { return }
					let file = url.appendingPathComponent("licence").path
					XCTAssertEqual(chmod(file, 0o644), 0)
					let handle = try XCTUnwrap(FileHandle(forWritingAtPath: file))
					try handle.write(contentsOf: Data("LICENCE".utf8))
					try handle.close()
				}
			}),
		]
		for (name, failure, change) in changes {
			let checks = Checks()
			change(checks)
			let publication = try publication(checks)
			assertStops(publication, failure, .cleanupPending, name)
			XCTAssertFalse(publication.rollback(), name)
			XCTAssertEqual(try contents(), [ledger, "Runtime"], name)
			XCTAssertEqual(try contents(parent.appendingPathComponent("Runtime")), ["App", "licence"])
			for left in try contents() { try FileManager.default.removeItem(at: parent.appendingPathComponent(left)) }
		}
	}

	func testOnlyTheAdministratorsJournalEndsAPublication() throws {
		assertStops(try publication(finish: { try $0.finishPublished() }), .principal, .cleanupPending)
		XCTAssertEqual(try contents(), [ledger, "Runtime"])
	}
#endif
}
