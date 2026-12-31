// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBootstrapStageOwnerTests.swift

// ==============================================================================
// MODULE: Owned Runtime Bootstrap Stage Owner Tests
// DESCRIPTION:
// Who is given the installer's own copy to remove, asked again until the last
// moment, and how a removal that was stopped goes on: root deletes these files,
// so a doubt always leaves them where they are.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

/// Swift hides fork; the owner must refuse a process born from it.
@_silgen_name("fork") private func bornProcess() -> pid_t

final class OwnedRuntimeBootstrapStageOwnerTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Fixture = OwnedRuntimeHelperFixture
	private typealias Install = OwnedRuntimeFirstInstallOwner
	private typealias Stage = OwnedRuntimeBootstrapStageOwner
	private var fixture: Fixture!

	override func setUpWithError() throws { fixture = try Fixture() }
	override func tearDownWithError() throws { try fixture?.remove(); fixture = nil }
	private func renew() throws { try fixture?.remove(); fixture = try Fixture() }

	private func published() throws -> Install {
		let install = try XCTUnwrap(Install.acquire(fixture.site.helper, place: fixture.place()))
		try offMainThread { try install.publishFirstInstallation() }
		return install
	}
	private func stagedPaths() throws -> Set<String> { Set(try FileManager.default.subpathsOfDirectory(atPath: fixture.stage.path)) }

	// ==================================
	// ===== 1.1) Who is given it =====
	// ==================================

	func testAPublicationInDoubtAtTheFirstQuestionIsNotAskedAnythingElse() throws {
		let install = try published()
		let user = fixture.publisherUsers
		var site = fixture.site.helper, asked = 0
		let principal = site.surroundings.principal
		site.surroundings.principal = { [unowned self] in asked += 1; fixture.publisherUsers = user; return principal() }
		fixture.publisherUsers = (502, 502)
		XCTAssertNil(Stage.acquire(afterPublication: install, site), "right again a moment later is too late")
		XCTAssertEqual(asked, 0)
		fixture.publisherUsers = user
		XCTAssertNotNil(Stage.acquire(afterPublication: install, site))
	}

	func testAPublicationLostWhileTheCopyIsReadGivesNothing() throws {
		let install = try published()
		var site = fixture.site.helper
		let place = site.surroundings.path
		site.surroundings.path = { [unowned self] in fixture.publisherUsers = (502, 502); return place($0) }
		XCTAssertNil(Stage.acquire(afterPublication: install, site))
	}

	func testTheRunningCodeAndItsFileMustBeVouchedFor() throws {
		let install = try published()
		let here = fixture.site.helper.surroundings, elsewhere = fixture.stage.appendingPathComponent("Other.app")
		let cases: [(String, (inout OwnedRuntimeHelperSite) -> Void)] = [
			("a code given with a refusal", { $0.surroundings.principal = { (errSecCSUnsigned, here.principal().1) } }),
			("a file given with a refusal", { $0.surroundings.system.staticCode = { (errSecCSUnsigned, here.system.staticCode($0).1) } }),
			("another bundle of the same copy", { $0.surroundings.bundle = { elsewhere }; $0.surroundings.path = { _ in elsewhere } }),
			("no place", { $0.surroundings.path = { _ in nil } }),
		]
		for (name, change) in cases {
			var site = fixture.site.helper
			change(&site)
			XCTAssertNil(Stage.acquire(afterPublication: install, site), name)
		}
		var site = fixture.site.helper
		site.surroundings.path = { [program = fixture.program] _ in program }
		XCTAssertNotNil(Stage.acquire(afterPublication: install, site), "the program inside is the helper's place too")
	}

	func testACopyOutsideTheProductsFolderIsNotTheInstallersOwn() throws {
		let install = try published()
		let bundle = fixture.root.appendingPathComponent(fixture.stage.lastPathComponent).appendingPathComponent("Helper.app")
		try Fixture.write("helper", to: bundle.appendingPathComponent("program"), mode: 0o755)
		var site = fixture.site.helper
		site.surroundings.bundle = { bundle }
		site.surroundings.path = { _ in bundle }
		XCTAssertNil(Stage.acquire(afterPublication: install, site))
		site.support = URL(fileURLWithPath: fixture.root.path, isDirectory: true)
		XCTAssertNotNil(Stage.acquire(afterPublication: install, site), "only its place was wrong")
	}

	func testAHeldCopyThatIsGivenBackClosesEverything() throws {
		let install = try published()
		let files = steadyOpenFileCount()
		do { XCTAssertNotNil(Stage.acquire(afterPublication: install, fixture.site.helper)) }
		XCTAssertEqual(openFileCount(), files)
	}

	/// The child only asks and leaves: it runs nothing of the tests.
	func testAProcessBornFromTheHelperRemovesNothing() throws {
		let install = try published()
		let stage = try XCTUnwrap(Stage.acquire(afterPublication: install, fixture.site.helper))
		let before = try stagedPaths()
		let child = bornProcess()
		if child == 0 { _exit(stage.retire() ? 1 : 0) }
		XCTAssertGreaterThan(child, 0)
		var status: Int32 = -1
		while waitpid(child, &status, 0) < 0 && errno == EINTR {}
		XCTAssertEqual(status, 0, "it was told no")
		XCTAssertEqual(try stagedPaths(), before)
		XCTAssertTrue(stage.retire(), "its parent still may")
	}

	// =========================================
	// ===== 1.2) A removal that stopped =====
	// =========================================

	/// The numbers this process holds on a file or folder.
	private func numbers(of path: String) -> Set<Int32> {
		var wanted = stat()
		XCTAssertEqual(lstat(path, &wanted), 0)
		return Set((0..<min(getdtablesize(), 4096)).filter { number in
			var value = stat()
			return fstat(number, &value) == 0 && value.st_ino == wanted.st_ino && value.st_dev == wanted.st_dev
		})
	}

	func testAStoppedRemovalGoesOnWhereItWas() throws {
		let install = try published()
		let before = numbers(of: fixture.program.path)
		let stage = try XCTUnwrap(Stage.acquire(afterPublication: install, fixture.site.helper))
		// The copy is read twice: the last number is the one of the removal itself.
		let added = numbers(of: fixture.program.path).subtracting(before)
		XCTAssertEqual(added.count, 2)
		let number = try XCTUnwrap(added.max()), saved = Darwin.dup(number), other = Darwin.open("/dev/null", O_RDONLY)
		defer { Darwin.close(saved); Darwin.close(other) }
		XCTAssertEqual(Darwin.dup2(other, number), number)
		let whole = try stagedPaths()
		XCTAssertFalse(stage.retire())
		let left = try stagedPaths()
		XCTAssertTrue(left.contains("Helper.app/Contents/MacOS/program"), "the file in doubt stays")
		XCTAssertLessThan(left.count, whole.count, "what comes before it is gone")
		XCTAssertEqual(Darwin.dup2(saved, number), number)
		XCTAssertTrue(stage.retire())
		XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stage.path))
		XCTAssertTrue(stage.retire(), "it is done")
	}

	/// A refusal before the first file is not a beginning: everything is looked at again.
	func testARemovalRefusedAtItsStartLooksAtTheWholeCopyAgain() throws {
		let install = try published()
		let stage = try XCTUnwrap(Stage.acquire(afterPublication: install, fixture.site.helper))
		let before = try stagedPaths()
		XCTAssertEqual(chmod(fixture.support.path, 0o777), 0)
		XCTAssertFalse(stage.retire(), "others may write beside the copy")
		XCTAssertEqual(chmod(fixture.support.path, 0o755), 0)
		XCTAssertEqual(try stagedPaths(), before)
		let added = fixture.helper.appendingPathComponent("Contents/added")
		try Data().write(to: added)
		XCTAssertFalse(stage.retire())
		XCTAssertEqual(try stagedPaths(), before.union(["Helper.app/Contents/added"]))
	}

	/// The same when it is the folder above that was lost from sight, and not the copy.
	func testARemovalThatLostSightOfItsFolderLooksAtTheWholeCopyAgain() throws {
		let install = try published()
		let before = numbers(of: fixture.support.path)
		let stage = try XCTUnwrap(Stage.acquire(afterPublication: install, fixture.site.helper))
		// The folder is held four times: on the way to it, as itself, on the way to the copy, and to remove from it.
		let added = numbers(of: fixture.support.path).subtracting(before).sorted()
		XCTAssertEqual(added.count, 4)
		let saved = Darwin.dup(added[1]), other = Darwin.open("/dev/null", O_RDONLY)
		defer { Darwin.close(saved); Darwin.close(other) }
		XCTAssertEqual(Darwin.dup2(other, added[1]), added[1])
		let whole = try stagedPaths()
		XCTAssertFalse(stage.retire())
		XCTAssertEqual(Darwin.dup2(saved, added[1]), added[1])
		try Data().write(to: fixture.helper.appendingPathComponent("Contents/added"))
		XCTAssertFalse(stage.retire())
		XCTAssertEqual(try stagedPaths(), whole.union(["Helper.app/Contents/added"]))
	}

	func testTwoThreadsThatAskAtOnceBothLearnThatItIsRemoved() throws {
		for round in 0..<6 {
			let install = try published()
			let stage = try XCTUnwrap(Stage.acquire(afterPublication: install, fixture.site.helper))
			let ready = DispatchSemaphore(value: 0), start = DispatchSemaphore(value: 0), done = DispatchGroup()
			var answers = [false, false]
			let lock = NSLock()
			for index in 0..<2 {
				done.enter()
				Thread.detachNewThread {
					ready.signal(); start.wait()
					let answer = stage.retire()
					lock.lock(); answers[index] = answer; lock.unlock()
					done.leave()
				}
			}
			ready.wait(); ready.wait(); start.signal(); start.signal()
			done.wait()
			XCTAssertEqual(answers, [true, true], "round \(round)")
			try renew()
		}
	}
#endif
}
