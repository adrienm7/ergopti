// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimePublisherAnswersTests.swift

// ==============================================================================
// MODULE: Owned Runtime Publisher Answers Tests
// DESCRIPTION:
// What makes a signature this publisher's: the requirement asked of Security for
// each role, every answer that must be there and in order, and the hashes of the
// helper's code. One answer is wrong at a time, everything else is right.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimePublisherAnswersTests: XCTestCase {
	private typealias Signature = OwnedRuntimePublisherSignature
	private var fixture: OwnedRuntimePublisherFixture!
	private var here = OwnedRuntimePublisherIdentity.Surroundings()

	override func setUpWithError() throws {
		fixture = try OwnedRuntimePublisherFixture()
		here = fixture.surroundings()
	}
	override func tearDownWithError() throws {
		here = .init()
		try fixture?.remove(); fixture = nil
	}

	/// The names each program of the product is signed under; an installed copy keeps them for ever.
	func testEveryRoleKeepsTheNameItIsSignedUnder() {
		let roles: [(Signature.Role, String)] = [
			(.launcher, ""), (.hammerspoon, ".hammerspoon"), (.installer, ".runtime-installer"), (.core, ".remap.core"),
			(.console, ".remap.console"), (.cli, ".remap.cli"), (.installedSource, ".installed-physical-source"),
		]
		for (role, end) in roles { XCTAssertEqual(role.rawValue, Identifiers.BundleIds.launcher + end) }
	}

	func testTheRequirementNamesTheRoleAndTheCertificate() {
		XCTAssertEqual(Signature.requirement(.core), "identifier \"\(Identifiers.SigningIds.remapCore)\"")
		XCTAssertEqual(Signature.requirement(.core, leaf: Data("one signer".utf8)),
			"identifier \"\(Identifiers.SigningIds.remapCore)\" and certificate leaf = H\"8357ba0f76479b08176ba9d4f48983e349268fbd\"")
	}

	/// Security is asked about the role alone, then about the role and the certificate it just read.
	func testBothRequirementsAreAskedOfTheFileAndOfTheProcess() throws {
		var files: [String] = [], processes: [String?] = []
		here.system.file = { _, text in files.append(text); return errSecSuccess }
		here.system.running = { _, text in processes.append(text); return errSecSuccess }
		let principal = try XCTUnwrap(here.principal().1)
		XCTAssertEqual(try Signature.inspectCurrent(principal, role: .launcher, system: here.system).get(), fixture.leaf)
		let signed = Signature.requirement(.launcher, leaf: fixture.leaf)
		XCTAssertEqual(files, [Signature.requirement(.launcher), signed])
		XCTAssertEqual(processes, [nil, signed])
	}

	func testEveryAnswerThatIsNotInOrderRefusesTheSignature() throws {
		let missing = errSecCSStaticCodeNotFound, own = here
		let answers: [(String, OwnedRuntimePublisherRefusal, () -> Void)] = [
			("a process not valid by itself", .unsigned, { self.here.system.running = { _, text in text == nil ? errSecCSUnsigned : errSecSuccess } }),
			("a process of another certificate", .requirementMismatch, { self.here.system.running = { _, text in text == nil ? errSecSuccess : errSecCSReqFailed } }),
			("a requirement not readable for a process", .requirementUnavailable, { self.here.system.running = { _, text in text == nil ? errSecSuccess : nil } }),
			("a file refused with its code", .codeUnavailable(missing), { self.here.system.staticCode = { (missing, own.system.staticCode($0).1) } }),
			("a file of another role", .requirementMismatch, { self.here.system.file = { _, text in text.contains("leaf") ? errSecSuccess : errSecCSReqFailed } }),
			("a file of another certificate", .requirementMismatch, { self.here.system.file = { _, text in text.contains("leaf") ? errSecCSReqFailed : errSecSuccess } }),
			("information that comes with a refusal", .signatureInvalid(missing), { self.here.system.information = { (missing, own.system.information($0).1) } }),
			("another name", .requirementMismatch, { self.fixture.fields[kSecCodeInfoIdentifier as String] = Identifiers.BundleIds.hammerspoon }),
			("no signature message", .unsigned, { self.fixture.fields[kSecCodeInfoCMS as String] = nil }),
			("an empty signature message", .unsigned, { self.fixture.fields[kSecCodeInfoCMS as String] = Data() }),
			("no flags", .unsigned, { self.fixture.fields[kSecCodeInfoFlags as String] = nil }),
			("an ad hoc signature", .unsigned, { self.fixture.fields[kSecCodeInfoFlags as String] = NSNumber(value: UInt32(0x2)) }),
			("no certificate", .unsigned, { self.here.system.certificate = { _ in nil } }),
			("an empty certificate", .requirementUnavailable, { self.here.system.certificate = { _ in Data() } }),
		]
		for (name, expected, breaking) in answers {
			here = fixture.surroundings()
			breaking()
			let principal = try XCTUnwrap(here.principal().1)
			switch Signature.inspectCurrent(principal, role: .launcher, system: here.system) {
			case .success: XCTFail("\(name): admitted")
			case .failure(let refusal): XCTAssertEqual(refusal, expected, name)
			}
			XCTAssertNil(Signature.currentLeaf(principal, role: .launcher, system: here.system), name)
		}
	}

	func testOneOrTwoDistinctCodeHashesOfAKnownLengthAreRead() {
		func read(_ hashes: Any?) -> [Data]? { Signature.codeDirectoryHashes([kSecCodeInfoCdHashes as String: hashes as Any].compactMapValues { $0 }) }
		let short = Data(repeating: 1, count: 20), long = Data(repeating: 2, count: 32)
		for good in [[short], [long], [short, long]] { XCTAssertEqual(read(good), good) }
		let refused: [(String, Any?)] = [
			("none", nil), ("an empty list", [Data]()), ("three", [short, long, Data(repeating: 3, count: 20)]), ("twice the same", [long, long]),
			("one byte more than the short one", [Data(repeating: 1, count: 21)]), ("one byte less than the long one", [Data(repeating: 1, count: 31)]),
			("one good and one bad", [short, Data()]), ("texts", ["a"]),
		]
		for (name, hashes) in refused { XCTAssertNil(read(hashes), name) }
	}

	/// Another program that shares every attribute but its number with the held one, dates included when both
	/// were written within one step of the disk's clock. It is another program all the same.
	func testATwinOfTheProgramIsAnotherProgram() throws {
		let folder = fixture.program.deletingLastPathComponent(), twin = folder.path + "-twin", former = folder.path + "-former"
		let name = fixture.program.lastPathComponent
		try FileManager.default.createDirectory(atPath: twin, withIntermediateDirectories: false)
		var alike = false
		for _ in 1...1000 where !alike {
			let paths = [fixture.program.path, twin + "/" + name]
			paths.forEach { _ = Darwin.unlink($0) }
			let files = paths.map { Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o755) }
			XCTAssertFalse(files.contains { $0 < 0 })
			for file in files { XCTAssertEqual(Darwin.write(file, "program", 7), 7) }
			for file in files { XCTAssertEqual(Darwin.fchmod(file, 0o755), 0) }
			files.forEach { Darwin.close($0) }
			var first = stat(), second = stat()
			XCTAssertEqual(lstat(paths[0], &first), 0)
			XCTAssertEqual(lstat(paths[1], &second), 0)
			alike = [first.st_mtimespec, first.st_ctimespec].map(\.tv_nsec) == [second.st_mtimespec, second.st_ctimespec].map(\.tv_nsec)
		}
		let owner = try OwnedRuntimePublisherIdentity.acquireLauncher(in: here).get()
		defer { XCTAssertTrue(owner.retire()) }
		XCTAssertEqual(Darwin.rename(folder.path, former), 0)
		XCTAssertEqual(Darwin.rename(twin, folder.path), 0)
		XCTAssertEqual(owner.currentRefusal(), .imageChanged)
		XCTAssertEqual(Darwin.rename(folder.path, twin), 0)
		XCTAssertEqual(Darwin.rename(former, folder.path), 0)
		XCTAssertNil(owner.currentRefusal(), "its own program is back, untouched")
	}
}
