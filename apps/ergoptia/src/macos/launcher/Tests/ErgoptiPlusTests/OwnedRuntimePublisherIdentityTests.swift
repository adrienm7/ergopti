// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimePublisherIdentityTests.swift

// ==============================================================================
// MODULE: Owned Runtime Publisher Identity Tests
// DESCRIPTION:
// The running launcher proves it is the publisher's own before anything is
// installed: the right user, name, place, signature and program file. Each guard
// is broken alone on a real bundle and must be the one the refusal names, at the
// start and again later.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimePublisherIdentityTests: XCTestCase {
	typealias Identity = OwnedRuntimePublisherIdentity
	private let leaf = Data("one signer".utf8)
	private var parent: URL!, bundle: URL!, program: URL!
	private var here = Identity.Surroundings()
	private var fields: [String: Any] = [:]

	override func setUpWithError() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		bundle = parent.appendingPathComponent("Launcher.app")
		program = bundle.appendingPathComponent("Contents/MacOS/Launcher")
		try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
		try writeProgram()
		answerWell()
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: parent) }

	private func writeProgram() throws {
		try? FileManager.default.removeItem(at: program)
		try Data("program".utf8).write(to: program)
		XCTAssertEqual(chmod(program.path, 0o755), 0)
	}
	private func answerWell() {
		fields = [kSecCodeInfoIdentifier as String: Identifiers.BundleIds.launcher, kSecCodeInfoCMS as String: Data([1]),
				  kSecCodeInfoFlags as String: NSNumber(value: UInt32(0)), kSecCodeInfoMainExecutable as String: program as URL]
		here = Identity.Surroundings()
		here.users = { (501, 501) }
		here.bundle = { [bundle] in bundle! }
		here.identifier = { Identifiers.BundleIds.launcher }
		here.executable = { [program] in program }
		here.path = { [bundle] _ in bundle }
		here.system.file = { _, _ in errSecSuccess }
		here.system.running = { _, _ in errSecSuccess }
		here.system.information = { _ in (errSecSuccess, self.fields) }
		here.system.certificate = { [leaf] _ in leaf }
	}
	private func refusal(line: UInt = #line) -> OwnedRuntimePublisherRefusal? {
		let filesBefore = openFileCount()
		defer { XCTAssertEqual(openFileCount(), filesBefore, "every file is closed again", line: line) }
		switch Identity.acquireLauncher(in: here) {
		case .success(let owner): XCTAssertTrue(owner.retire(), line: line); return nil
		case .failure(let refusal): return refusal
		}
	}

	func testTheLauncherIsAdmittedAndHoldsUntilItIsRetired() throws {
		let owner = try Identity.acquireLauncher(in: here).get()
		XCTAssertEqual(owner.leaf, leaf)
		XCTAssertTrue(owner.current())
		XCTAssertTrue(owner.retire())
		XCTAssertEqual(owner.currentRefusal(), .imageChanged)
		XCTAssertFalse(owner.current())
		XCTAssertTrue(owner.retire(), "a second end closes nothing again")
		here.path = { [program] _ in program }
		XCTAssertNil(refusal(), "Security may name the program instead of its bundle")
	}

	func testEachGuardAnswersItsOwnRefusal() {
		let missing = errSecCSStaticCodeNotFound
		let guards: [(OwnedRuntimePublisherRefusal, () -> Void)] = [
			(.processIdentity, { self.here.users = { (501, 502) } }),
			(.processIdentity, { self.here.users = { (0, 0) } }),
			(.identifierMismatch, { self.here.identifier = { Identifiers.BundleIds.hammerspoon } }),
			(.identifierMismatch, { self.here.identifier = { nil } }),
			(.notApplicationBundle, { self.here.bundle = { [parent = self.parent!] in parent } }),
			(.notApplicationBundle, { self.here.executable = { nil } }),
			(.translocated, { self.here.bundle = { URL(fileURLWithPath: "/private/var/folders/AppTranslocation/x/d/Launcher.app") } }),
			(.codeUnavailable(missing), { self.here.principal = { (missing, nil) } }),
			(.codeUnavailable(errSecSuccess), { self.here.principal = { (errSecSuccess, nil) } }),
			(.unsigned, { self.here.system.running = { _, _ in errSecCSUnsigned } }),
			(.pathMismatch, { self.here.path = { _ in nil } }),
			(.pathMismatch, { self.here.path = { [parent = self.parent!] _ in parent } }),
			(.pathMismatch, { self.fields[kSecCodeInfoMainExecutable as String] = self.bundle }),
			(.pathMismatch, { self.fields[kSecCodeInfoMainExecutable as String] = nil }),
		]
		for (index, (expected, breaking)) in guards.enumerated() {
			answerWell()
			breaking()
			XCTAssertEqual(refusal(), expected, "guard \(index)")
		}
	}

	func testTheProgramPathIsReadAgainAfterTheSignature() {
		let changes: [() -> Void] = [
			{ self.here.system.staticCode = self.second(self.here.system.staticCode) { _ in (errSecCSStaticCodeNotFound, nil) } },
			{ self.here.system.information = self.second(self.here.system.information) { _ in (errSecCSStaticCodeNotFound, self.fields) } },
		]
		for (index, breaking) in changes.enumerated() {
			answerWell()
			breaking()
			XCTAssertEqual(refusal(), .pathMismatch, "reading \(index)")
		}
	}
	/// The first answer, then another one.
	private func second<Asked, Answer>(_ first: @escaping (Asked) -> Answer, _ then: @escaping (Asked) -> Answer) -> (Asked) -> Answer {
		var calls = 0
		return { calls += 1; return calls == 1 ? first($0) : then($0) }
	}

	func testTheBundleAndItsProgramAreHeldAsTheyAre() throws {
		XCTAssertEqual(chmod(bundle.path, 0o775), 0)
		XCTAssertEqual(refusal(), .treeRefused("protection-mode-775"))
		XCTAssertEqual(chmod(bundle.path, 0o755), 0)
		let changes: [(String, () throws -> Void)] = [
			("open-errno-\(ENOENT)", { try FileManager.default.removeItem(at: self.program) }),
			("open-errno-\(ELOOP)", {
				try FileManager.default.removeItem(at: self.program)
				XCTAssertEqual(symlink("/bin/sh", self.program.path), 0)
			}),
			("kind-10000", {
				try FileManager.default.removeItem(at: self.program)
				XCTAssertEqual(mkfifo(self.program.path, 0o600), 0)
			}),
			("links-2", { XCTAssertEqual(link(self.program.path, self.parent.path + "/other"), 0) }),
			("size-0", { XCTAssertEqual(truncate(self.program.path, 0), 0) }),
		]
		for (named, change) in changes {
			try writeProgram()
			try change()
			XCTAssertEqual(refusal(), .executableRefused(named))
			unlink(parent.path + "/other")
		}
		try writeProgram()
		XCTAssertNil(refusal())
	}

	func testTheProgramIsAPlainFileOfABoundedSizeThatOnlyRootMayChange() {
		var image = stat()
		func named(protected: Bool = true) -> String? {
			OwnedRuntimePublisherIdentity.executableRefusal(image, protected: protected)?.token
				.replacingOccurrences(of: "launcher_executable_refused-", with: "")
		}
		image.st_mode = mode_t(S_IFREG) | 0o755
		image.st_nlink = 1
		image.st_size = 268_435_456
		XCTAssertNil(named())
		image.st_size += 1
		XCTAssertEqual(named(), "size-268435457")
		image.st_size = 1
		image.st_uid = 501
		XCTAssertEqual(named(), "owner-501-mode-755")
		XCTAssertNil(named(protected: false))
		image.st_uid = 0
		XCTAssertNil(named())
		for (mode, text) in [(0o775, "775"), (0o757, "757"), (0o4755, "4755"), (0o2755, "2755")] {
			image.st_mode = mode_t(S_IFREG) | mode_t(mode)
			XCTAssertEqual(named(), "owner-0-mode-" + text)
			XCTAssertNil(named(protected: false))
		}
	}

	func testAnythingThatChangesLaterIsNamed() throws {
		var users: (real: uid_t, effective: uid_t) = (501, 501), place = bundle!, observed = leaf, valid = errSecSuccess, path = bundle!
		here.users = { users }
		here.bundle = { place }
		here.path = { _ in path }
		here.system.running = { _, _ in valid }
		here.system.certificate = { _ in observed }
		let owner = try Identity.acquireLauncher(in: here).get()
		func assert(_ expected: OwnedRuntimePublisherRefusal, line: UInt = #line, _ change: () -> Void, back: () -> Void) {
			change()
			XCTAssertEqual(owner.currentRefusal(), expected, line: line)
			back()
			XCTAssertNil(owner.currentRefusal(), line: line)
		}
		assert(.processIdentity) { users = (502, 501) } back: { users = (501, 501) }
		assert(.processIdentity) { users = (501, 502) } back: { users = (501, 501) }
		assert(.pathMismatch) { place = parent } back: { place = bundle }
		assert(.leafChanged) { observed = Data("another signer".utf8) } back: { observed = leaf }
		assert(.signatureInvalid(errSecCSSignatureFailed)) { valid = errSecCSSignatureFailed } back: { valid = errSecSuccess }
		assert(.pathMismatch) { path = parent } back: { path = bundle }
		XCTAssertEqual(chmod(program.path, 0o700), 0)
		XCTAssertEqual(owner.currentRefusal(), .imageChanged)
	}

	func testAnotherProgramOrBundlePutInItsPlaceIsNamed() throws {
		let first = try Identity.acquireLauncher(in: here).get()
		try FileManager.default.moveItem(at: program, to: parent.appendingPathComponent("moved"))
		XCTAssertEqual(first.currentRefusal(), .imageChanged, "no program")
		try writeProgram()
		XCTAssertEqual(first.currentRefusal(), .imageChanged, "another program")
		let second = try Identity.acquireLauncher(in: here).get()
		try FileManager.default.moveItem(at: bundle, to: parent.appendingPathComponent("Old.app"))
		guard case .treeRefused? = second.currentRefusal() else { return XCTFail("a missing bundle was accepted") }
	}

	func testTheHelperRunsOnlyFromItsAdministratorStage() throws {
		let stages = URL(fileURLWithPath: "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)")
		let stage = ".runtime-installer-" + UUID().uuidString, name = "Contents/MacOS/\(Identifiers.App.name)-Runtime-Installer"
		func token(_ app: URL, program: String? = nil, users: (uid_t, uid_t) = (0, 0)) throws -> String {
			here.users = { (real: users.0, effective: users.1) }
			here.identifier = { Identifiers.SigningIds.runtimeInstaller }
			here.bundle = { app }
			here.executable = { app.appendingPathComponent(program ?? name) }
			here.principal = { (errSecCSStaticCodeNotFound, nil) }
			let (owner, trail) = try capturingInstallTrail { Identity.currentStagedInstaller(in: self.here) }
			XCTAssertNil(owner)
			XCTAssertEqual(trail.count, 1)
			return trail.first ?? ""
		}
		let good = stages.appendingPathComponent(stage + "/Helper.app"), refused = "publisher-refused-launcher_stage_location"
		XCTAssertTrue(try token(good).hasPrefix("publisher-refused-launcher_code_unavailable"), "the stage itself is accepted")
		XCTAssertEqual(try token(good, users: (501, 501)), "publisher-refused-launcher_process_identity")
		XCTAssertEqual(try token(good, program: "Contents/MacOS/other"), refused)
		for place in [stages.appendingPathComponent(stage + "/Other.app"), stages.appendingPathComponent("Helper.app"),
					  stages.appendingPathComponent(".runtime-installer-1/Helper.app"), stages.appendingPathComponent(UUID().uuidString + "/Helper.app"),
					  parent.appendingPathComponent(stage + "/Helper.app")] {
			XCTAssertEqual(try token(place), refused, place.path)
		}
	}

	func testAnotherProgramAskingForTheHelperRoleSaysNothing() throws {
		let (owner, trail) = try capturingInstallTrail { Identity.currentStagedInstaller(in: self.here) }
		XCTAssertNil(owner)
		XCTAssertEqual(trail, [])
	}

	func testEveryRefusalSaysWhatToFix() {
		let status: OSStatus = -67061
		let words: [(OwnedRuntimePublisherRefusal, String, String)] = [
			(.processIdentity, "launcher_process_identity", "root"),
			(.identifierMismatch, "launcher_identifier_mismatch", "identifier"),
			(.notApplicationBundle, "launcher_not_app_bundle", ".app bundle"),
			(.translocated, "launcher_path_translocated", "translocated"),
			(.stageLocation, "launcher_stage_location", "administrator stage"),
			(.codeUnavailable(status), "launcher_code_unavailable-status--67061", "-67061"),
			(.unsigned, "launcher_unsigned", "unsigned"),
			(.signatureInvalid(status), "launcher_signature_invalid-status--67061", "-67061"),
			(.requirementMismatch, "launcher_requirement_mismatch", "another identifier"),
			(.requirementUnavailable, "launcher_requirement_unavailable", "compiled"),
			(.leafChanged, "launcher_leaf_changed", "leaf changed"),
			(.pathMismatch, "launcher_path_mismatch", "path"),
			(.treeRefused("a b"), "launcher_tree_refused-a-b", "(a b)"),
			(.executableRefused("links-2"), "launcher_executable_refused-links-2", "(links-2)"),
			(.imageChanged, "launcher_image_changed", "executable changed"),
		]
		for (refusal, token, word) in words {
			XCTAssertEqual(refusal.token, token)
			XCTAssertTrue(refusal.explanation.contains(word), refusal.explanation)
		}
		XCTAssertEqual(Set(words.map(\.0.explanation)).count, words.count)
	}

	func testADetailKeepsOnlyWhatTheInstallPortReadsAndIsCut() {
		let closed = OwnedRuntimePublisherRefusal.closedDetail
		XCTAssertEqual(closed("aZ09_-é /."), "aZ09_-----")
		let limit = OwnedRuntimePublisherRefusal.detailLimit
		XCTAssertEqual(limit, 120)
		XCTAssertEqual(closed(String(repeating: "a", count: limit)).count, limit)
		XCTAssertEqual(closed(String(repeating: "a", count: limit) + "bc"), String(repeating: "a", count: limit))
	}
}
