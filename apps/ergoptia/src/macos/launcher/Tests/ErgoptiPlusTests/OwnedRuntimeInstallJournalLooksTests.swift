// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallJournalLooksTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Journal Looks Tests
// DESCRIPTION:
// The journal of the administrator's helper looks at its rights before it
// touches anything: they are taken away, or a file is changed, at each look, and
// nothing is written, removed or acknowledged after that.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CryptoKit
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallJournalLooksTests: XCTestCase {
	private typealias Journal = OwnedRuntimeInstallJournal
	private var helper: OwnedRuntimeHelperFixture!
	/// The looks of a whole rollback: before it, four for each of its four files, and before the ledger goes.
	private let rollbackLooks = 18

	override func setUpWithError() throws { helper = try OwnedRuntimeHelperFixture() }
	override func tearDownWithError() throws { try helper?.remove(); helper = nil }
	private func bed() throws -> OwnedRuntimeJournalBed { try OwnedRuntimeJournalBed(helper) }

	// ===============================
	// ===== 1.1) The rights =====
	// ===============================

	/// Looked at when it is asked for, before the file is made and before its first line is written.
	func testAHelperThatLosesItsRightsBeginsNoJournal() throws {
		for look in 1...3 {
			let bed = try bed(), files = steadyOpenFileCount()
			XCTAssertNil(bed.operate(losingRightsAt: look) { Journal.create(bed.site) }, "\(look)")
			XCTAssertEqual(bed.state(), look < 3 ? ["no ledger"] : [".runtime-install-journal", ""], "\(look)")
			XCTAssertEqual(openFileCount(), files, "\(look)")
			XCTAssertNotEqual(fcntl(STDOUT_FILENO, F_GETFD), -1, "standard output is not the journal's to close")
		}
		let bed = try bed()
		XCTAssertNotNil(bed.operate(losingRightsAt: 4) { Journal.create(bed.site) })
	}

	/// Looked at when it is asked for, before the ledger is opened, before it is read and after.
	func testAHelperThatLosesItsRightsTakesNoLedgerOver() throws {
		for look in 1...5 {
			let bed = try bed()
			do { _ = try bed.begin() }
			let before = bed.state(), files = steadyOpenFileCount()
			let taken = bed.operate(losingRightsAt: look) { Journal.acquire(bed.site) }
			XCTAssertEqual(taken != nil, look == 5, "\(look)")
			XCTAssertEqual(bed.state(), before, "\(look)")
			if taken == nil { XCTAssertEqual(openFileCount(), files, "\(look)") }
		}
	}

	func testACodeTheSystemDoesNotVouchForHasNoJournal() throws {
		let bed = try bed(), own = bed.site.surroundings.principal
		bed.site.surroundings.principal = { (errSecCSUnsigned, own().1) }
		XCTAssertNil(Journal.create(bed.site))
		XCTAssertEqual(bed.state(), ["no ledger"])
	}

	/// The ledger names who began it by the digest of its certificate; a helper signed otherwise in between begins nothing.
	func testALedgerNamesItsSigner() throws {
		let bed = try bed(), own = bed.site.surroundings.system.certificate
		do { _ = try bed.create() }
		var asked = 0, first = Int.max, certificate: Data?
		bed.site.surroundings.system.certificate = {
			asked += 1
			certificate = own($0)
			return asked <= first ? certificate : Data("another signer".utf8)
		}
		let ledger = try String(contentsOf: bed.files.ledger, encoding: .utf8)
		_ = bed.site.leaf(of: try XCTUnwrap(bed.site.surroundings.principal().1))
		(first, asked) = (asked, 0)
		XCTAssertNil(Journal.acquire(bed.site))
		XCTAssertGreaterThan(asked, first, "asked again before the ledger is opened")
		let digest = SHA256.hash(data: try XCTUnwrap(certificate)).map { byte in (byte < 16 ? "0" : "") + String(byte, radix: 16) }.joined()
		XCTAssertTrue(ledger.contains("\"leaf\":\"" + digest + "\""), ledger)
	}

	/// The helper looks at its own program again each time, and before it even looks at the product's folder.
	func testAHelperThatChangedHasNoJournal() throws {
		let bed = try bed(), added = bed.site.surroundings.bundle().appendingPathComponent("Contents/added")
		XCTAssertNil(bed.operate(onLook: { if $0 == 2 { XCTAssertNotNil(try? Data().write(to: added)) } }, { Journal.create(bed.site) }))
		XCTAssertEqual(bed.state(), ["no ledger"])
		try FileManager.default.removeItem(at: added)
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = OwnedRuntimeInstallSystemScene(room), helper = bed.site.surroundings.bundle()
			let looks = scene.number(of: [.fstat, .stat]) { _ = try bed.site.tree(helper) }
			bed.site.support = bed.files.parent.appendingPathComponent("missing")
			let end = scene.run([.fstat, .stat], at: looks, {
				if Journal.create(bed.site) == nil { throw OwnedRuntimeInstallFailure.principal }
			}, turn: { _, _ in
				room.check((try? Data().write(to: added)) != nil, "changed once it is held")
				return .usual
			})
			room.equal(end.cause, "mutated", "the helper is refused first")
		}
	}

	func testARollbackStopsWhereTheRightsAreLost() throws {
		for look in 1...rollbackLooks + 1 {
			let bed = try bed(), journal = try bed.begin()
			var atLoss: [String] = []
			let cause = bed.operate(onLook: {
				if $0 == look { atLoss = bed.state(); bed.rights = (501, 501) }
			}, { installCause { try journal.retireUnpublished() } })
			if look > rollbackLooks { XCTAssertEqual(cause, "accepted"); continue }
			XCTAssertEqual(cause, "principal", "\(look)")
			XCTAssertEqual(bed.state(), atLoss, "\(look)")
			XCTAssertTrue(bed.hasLedger, "\(look)")
		}
	}

	func testARecordOrAnAnnouncementIsNotWrittenOnceTheRightsAreLost() throws {
		let steps: [(String, Int, (OwnedRuntimeJournalBed, OwnedRuntimeInstallJournal) throws -> Void)] = [
			("a record", 2, { try $0.files.record("late", in: $1) }), ("the announcement", 1, { try $1.beginPublication() }),
		]
		for (name, looks, step) in steps {
			for look in 1...looks + 1 {
				let bed = try bed(), journal = try bed.begin()
				try bed.files.makeFile("late")
				let before = bed.state()
				let cause = bed.operate(losingRightsAt: look) { installCause { try step(bed, journal) } }
				XCTAssertEqual(cause, look > looks ? "accepted" : "principal", "\(name) \(look)")
				XCTAssertEqual(bed.state() == before, look <= looks, "\(name) \(look)")
			}
		}
	}

	/// The published files are followed between two looks; the ledger goes only after the second.
	func testAPublicationIsAcknowledgedOnlyWithTheRights() throws {
		for look in 1...3 {
			let bed = try bed(), journal = try bed.published()
			let cause = bed.operate(losingRightsAt: look) { installCause { try journal.fixtureFinishPublished() } }
			XCTAssertEqual(cause, look == 3 ? "accepted" : "principal", "\(look)")
			XCTAssertEqual(bed.hasLedger, look < 3, "\(look)")
		}
	}

	// =================================
	// ===== 1.2) Another file =====
	// =================================

	func testARuntimeThatLeavesAfterItWasFollowedIsNotAcknowledged() throws {
		for replaced in [false, true] {
			let bed = try bed(), journal = try bed.published()
			let cause = bed.operate(onLook: {
				guard $0 == 2 else { return }
				XCTAssertEqual(Darwin.rename(bed.runtime.path, bed.runtime.path + "-former"), 0)
				if replaced { XCTAssertEqual(mkdir(bed.runtime.path, 0o755), 0) }
			}, { installCause { try journal.fixtureFinishPublished() } })
			XCTAssertEqual(cause, "cleanupPending", "\(replaced)")
			XCTAssertTrue(bed.hasLedger, "\(replaced)")
		}
	}

	/// A user's file that takes the place of a recorded one at any look of the rollback is still there after it.
	func testARollbackNeverRemovesTheFileThatTookAPlace() throws {
		for look in 1...rollbackLooks {
			let bed = try bed(), journal = try bed.begin(), file = bed.files.stageURL.appendingPathComponent("receipt")
			var put = false
			let cause = bed.operate(onLook: {
				guard $0 == look else { return }
				_ = Darwin.rename(file.path, bed.files.parent.path + "/former")
				put = (try? Data("user".utf8).write(to: file)) != nil
			}, { installCause { try journal.retireUnpublished() } })
			// At the last two looks the whole stage is gone, and no file can be put there.
			XCTAssertEqual(put, look < rollbackLooks - 1, "\(look)")
			guard put else { XCTAssertEqual(cause, "accepted"); continue }
			XCTAssertNotEqual(cause, "accepted", "\(look)")
			XCTAssertEqual(try? String(contentsOf: file, encoding: .utf8), "user", "\(look)")
			XCTAssertTrue(bed.hasLedger, "\(look)")
		}
	}

	/// A helper that dies at any look leaves a ledger that explains what is missing, in the order it went.
	func testARemovalIsAnnouncedBeforeItAndConfirmedAfterIt() throws {
		let bed = try bed(), journal = try bed.begin()
		let entries = ["receipt", "App/main", "App", ""].map { $0.isEmpty ? bed.files.stage : bed.files.stage + "/" + $0 }
		let before = try bed.files.lines().count
		var last: [[String]] = []
		try bed.operate(onLook: { look in
			let steps = (try? bed.files.lines().dropFirst(before).map { line -> [String] in
				let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: String])
				return [fields["kind"] ?? "", fields["path"] ?? ""]
			}) ?? []
			for entry in entries where Darwin.access(bed.files.parent.path + "/" + entry, F_OK) != 0 {
				XCTAssertTrue(steps.contains(["retire-intent", entry]), "\(look): \(entry)")
			}
			last = steps
		}, { try journal.retireUnpublished() })
		XCTAssertEqual(last, entries.flatMap { [["retire-intent", $0], ["retired", $0]] })
	}

	func testAJournalWhoseFolderChangedRefusesEveryStep() throws {
		let bed = try bed(), journal = try bed.begin()
		try bed.files.makeFile("late")
		let before = bed.state()
		XCTAssertEqual(chmod(bed.files.parent.path, 0o700), 0)
		for step in [{ try bed.files.record("late", in: journal) }, journal.beginPublication, journal.retireUnpublished] as [() throws -> Void] {
			XCTAssertEqual(installCause(step), "mutated")
		}
		XCTAssertEqual(bed.state(), before)
	}

	/// The name and the number may both lead to one other ledger: it is still not the one this journal wrote.
	func testTheLedgerIsTheVeryFileThatWasOpened() throws {
		let bed = try bed(), journal = try bed.begin(), number = heldNumbers("descriptor", of: journal)[0]
		let text = try String(contentsOf: bed.files.ledger, encoding: .utf8)
		XCTAssertEqual(Darwin.rename(bed.files.ledger.path, bed.files.ledger.path + "-former"), 0)
		try bed.files.writeLedger(text)
		let other = Darwin.open(bed.files.ledger.path, O_RDWR | O_CLOEXEC)
		XCTAssertEqual(dup2(other, number), number)
		Darwin.close(other)
		XCTAssertEqual(installCause { try journal.retireUnpublished() }, "mutated")
		XCTAssertTrue(FileManager.default.fileExists(atPath: bed.files.stageURL.path + "/receipt"))
	}

	// ==================================
	// ===== 1.3) One step at a time =====
	// ==================================

	func testAStepWaitsForTheOneBeforeIt() throws {
		let steps: [(String, (OwnedRuntimeJournalBed, OwnedRuntimeInstallJournal) throws -> Void)] = [
			("the stage", { try $0.files.recordRoot(in: $1) }), ("a record", { try $0.files.record("late", in: $1) }),
			("the announcement", { try $1.beginPublication() }), ("the acknowledgment", { try $1.fixtureFinishPublished() }),
			("the rollback", { try $1.retireUnpublished() }),
		]
		for (name, step) in steps {
			let bed = try bed(), journal = try bed.begin()
			try bed.files.makeFile("late")
			let inside = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
			let first = DispatchSemaphore(value: 0), second = DispatchSemaphore(value: 0)
			bed.operate(onLook: { if $0 == 1 { inside.signal(); go.wait() } }, {
				Thread.detachNewThread { try? journal.beginPublication(); first.signal() }
				inside.wait()
				Thread.detachNewThread { try? step(bed, journal); second.signal() }
				XCTAssertEqual(second.wait(timeout: .now() + 0.1), .timedOut, name)
				go.signal()
				XCTAssertEqual(first.wait(timeout: .now() + 10), .success, name)
				XCTAssertEqual(second.wait(timeout: .now() + 10), .success, name)
			})
		}
	}
}
#endif
