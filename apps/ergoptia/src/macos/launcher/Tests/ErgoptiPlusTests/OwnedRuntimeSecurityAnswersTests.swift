// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeSecurityAnswersTests.swift

// ==============================================================================
// MODULE: Owned Runtime Security Answers Tests
// DESCRIPTION:
// What the launcher reads from the real Security framework about a program that
// Apple signed: only a Mac can answer.
// ==============================================================================

import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeSecurityAnswersTests: XCTestCase {
	private func code(_ path: String) throws -> SecStaticCode {
		var code: SecStaticCode?
		XCTAssertEqual(SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code), errSecSuccess)
		return try XCTUnwrap(code)
	}

	/// The fixtures answer this themselves: here Security does.
	func testTheRunningCodeIsAskedOfSecurity() throws {
		let (status, code) = OwnedRuntimePublisherIdentity.Surroundings().principal()
		XCTAssertEqual(status, errSecSuccess)
		XCTAssertEqual(SecCodeCheckValidity(try XCTUnwrap(code), [], nil), errSecSuccess)
	}

	/// A requirement that can be read is judged; one that cannot has no answer at all.
	func testARequirementIsJudgedOnlyWhenSecurityCanReadIt() throws {
		let file = OwnedRuntimePublisherSignature.SystemAnswers().file, tool = try code("/bin/ls")
		XCTAssertEqual(file(tool, "anchor apple"), errSecSuccess)
		XCTAssertEqual(file(tool, OwnedRuntimePublisherSignature.requirement(.launcher)), errSecCSReqFailed)
		XCTAssertNil(file(tool, "identifier \""))
	}

	func testTheSignersCertificateIsTheFirstOfTheChain() throws {
		let answers = OwnedRuntimePublisherSignature.SystemAnswers()
		let (copied, fields) = answers.information(try code("/bin/ls"))
		XCTAssertEqual(copied, errSecSuccess)
		let chain = try XCTUnwrap(fields?[kSecCodeInfoCertificates as String] as? [SecCertificate])
		XCTAssertGreaterThan(chain.count, 1)
		XCTAssertEqual(answers.certificate(try XCTUnwrap(fields)), SecCertificateCopyData(chain[0]) as Data)
	}

	func testSecuritySaysWhereTheCodeIs() throws {
		let path = OwnedRuntimePublisherIdentity.Surroundings().path
		XCTAssertEqual(path(try code("/bin/ls"))?.standardizedFileURL.path, "/bin/ls")
	}
}
