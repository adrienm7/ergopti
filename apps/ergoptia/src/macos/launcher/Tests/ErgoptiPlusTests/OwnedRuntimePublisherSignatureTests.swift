// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimePublisherSignatureTests.swift

// ==============================================================================
// MODULE: Owned Runtime Publisher Signature Tests
// DESCRIPTION:
// Whether code is the publisher's own: valid under its role's identifier, signed
// with a certificate, and still valid when that very certificate is required.
// Each answer of Security is the test's, so each refusal can be told apart.
// ==============================================================================

import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimePublisherSignatureTests: XCTestCase {
	typealias Signature = OwnedRuntimePublisherSignature
	private let leaf = Data("one signer".utf8)
	/// SHA-1 of `one signer`, the form a code requirement names a certificate in.
	private let digest = "8357ba0f76479b08176ba9d4f48983e349268fbd"
	private let changed = errSecCSStaticCodeNotFound
	private var system = Signature.SystemAnswers()
	private var fields: [String: Any] = [:]
	private var asked: [String?] = []
	private var principal: SecCode!
	private var code: SecStaticCode!

	override func setUpWithError() throws {
		var running: SecCode?, file: SecStaticCode?
		XCTAssertEqual(SecCodeCopySelf([], &running), errSecSuccess)
		principal = try XCTUnwrap(running)
		XCTAssertEqual(SecCodeCopyStaticCode(principal, [], &file), errSecSuccess)
		code = try XCTUnwrap(file)
		fields = [kSecCodeInfoIdentifier as String: Signature.Role.core.rawValue,
				  kSecCodeInfoCMS as String: Data([1]), kSecCodeInfoFlags as String: NSNumber(value: UInt32(0x10000))]
		answerWell()
	}
	private func answerWell() {
		system.file = { self.asked.append($1); return errSecSuccess }
		system.running = { self.asked.append($1); return errSecSuccess }
		system.staticCode = { [code] _ in (errSecSuccess, code) }
		system.information = { _ in (errSecSuccess, self.fields) }
		system.certificate = { [leaf] _ in leaf }
		asked = []
	}
	private func refusal() -> OwnedRuntimePublisherRefusal? {
		switch Signature.inspect(code, role: .core, system: system) {
		case .success: return nil
		case .failure(let refusal):
			XCTAssertNil(Signature.leaf(code, role: .core, system: system))
			return refusal
		}
	}
	private func runningRefusal() -> OwnedRuntimePublisherRefusal? {
		switch Signature.inspectCurrent(principal, role: .core, system: system) {
		case .success(let observed): XCTAssertEqual(observed, leaf); return nil
		case .failure(let refusal): return refusal
		}
	}

	func testARequirementNamesTheRoleAndTheCertificate() {
		XCTAssertEqual(Signature.requirement(.core), "identifier \"\(Identifiers.SigningIds.remapCore)\"")
		XCTAssertEqual(Signature.requirement(.cli, leaf: leaf),
			"identifier \"\(Identifiers.SigningIds.remapCli)\" and certificate leaf = H\"\(digest)\"")
	}

	func testCodeIsCheckedForItsRoleThenForItsOwnCertificate() {
		XCTAssertNil(refusal())
		XCTAssertEqual(asked, [Signature.requirement(.core), Signature.requirement(.core, leaf: leaf)])
		XCTAssertEqual(Signature.leaf(code, role: .core, system: system), leaf)
	}

	func testEachStatusOfTheRoleCheckHasItsOwnRefusal() {
		let answers: [(OSStatus?, OwnedRuntimePublisherRefusal)] = [
			(nil, .requirementUnavailable), (errSecCSUnsigned, .unsigned),
			(errSecCSReqFailed, .requirementMismatch), (changed, .signatureInvalid(changed)),
		]
		for (status, expected) in answers {
			system.file = { _, _ in status }
			XCTAssertEqual(refusal(), expected)
			system.file = { [leaf] in $1 == Signature.requirement(.core, leaf: leaf) ? status : errSecSuccess }
			XCTAssertEqual(refusal(), expected, "for the certificate")
		}
	}

	func testTheSigningInformationMustShowACertificateForThisRole() {
		system.information = { _ in (self.changed, self.fields) }
		XCTAssertEqual(refusal(), .signatureInvalid(changed))
		system.information = { _ in (errSecSuccess, nil) }
		XCTAssertEqual(refusal(), .signatureInvalid(errSecSuccess))
		answerWell()
		let complete = fields
		let changes: [(String, Any?, OwnedRuntimePublisherRefusal)] = [
			(kSecCodeInfoIdentifier as String, Signature.Role.cli.rawValue, .requirementMismatch),
			(kSecCodeInfoIdentifier as String, nil, .requirementMismatch),
			(kSecCodeInfoCMS as String, nil, .unsigned), (kSecCodeInfoCMS as String, Data(), .unsigned),
			(kSecCodeInfoFlags as String, nil, .unsigned),
			(kSecCodeInfoFlags as String, NSNumber(value: UInt32(0x10002)), .unsigned),
		]
		for (key, value, expected) in changes {
			fields = complete
			fields[key] = value
			XCTAssertEqual(refusal(), expected, "\(key) = \(String(describing: value))")
		}
		fields = complete
		XCTAssertNil(refusal())
		system.certificate = { _ in nil }
		XCTAssertEqual(refusal(), .unsigned)
		system.certificate = { _ in Data() }
		XCTAssertEqual(refusal(), .requirementUnavailable)
	}

	func testRunningCodeIsCheckedLiveOnItsFileThenLiveAgain() {
		XCTAssertNil(runningRefusal())
		XCTAssertEqual(asked, [nil, Signature.requirement(.core), Signature.requirement(.core, leaf: leaf),
							   Signature.requirement(.core, leaf: leaf)])
		let answers: [(OSStatus?, OwnedRuntimePublisherRefusal)] = [
			(nil, .requirementUnavailable), (errSecCSUnsigned, .unsigned), (errSecCSReqFailed, .requirementMismatch),
		]
		for (status, expected) in answers {
			system.running = { $1 == nil ? status : errSecSuccess }
			XCTAssertEqual(runningRefusal(), expected)
			system.running = { $1 == nil ? errSecSuccess : status }
			XCTAssertEqual(runningRefusal(), expected, "for the certificate")
		}
	}

	func testRunningCodeWithoutItsFileOrItsCertificateIsRefused() {
		system.staticCode = { [code] _ in (self.changed, code) }
		XCTAssertEqual(runningRefusal(), .codeUnavailable(changed))
		system.staticCode = { _ in (errSecSuccess, nil) }
		XCTAssertEqual(runningRefusal(), .codeUnavailable(errSecSuccess))
		answerWell()
		system.file = { _, _ in errSecCSUnsigned }
		XCTAssertEqual(runningRefusal(), .unsigned)
		answerWell()
		// The certificate may vanish between the two readings.
		var readings = 0
		system.certificate = { [leaf] _ in readings += 1; return readings == 1 ? leaf : nil }
		XCTAssertEqual(runningRefusal(), .unsigned)
	}

	func testTheCodeHashesAreOneOrTwoOfAKnownLength() {
		func admitted(_ hashes: [Data]) -> Bool {
			Signature.codeDirectoryHashes([kSecCodeInfoCdHashes as String: hashes]) == hashes
		}
		let short = Data(repeating: 1, count: 20), long = Data(repeating: 2, count: 32)
		for hashes in [[short], [long], [short, long]] { XCTAssertTrue(admitted(hashes), "\(hashes)") }
		for hashes in [[], [short, short], [short, long, Data(repeating: 3, count: 20)], [Data(repeating: 1, count: 21)], [short, Data()]] {
			XCTAssertFalse(admitted(hashes), "\(hashes)")
		}
		XCTAssertNil(Signature.codeDirectoryHashes([:]))
	}
}
