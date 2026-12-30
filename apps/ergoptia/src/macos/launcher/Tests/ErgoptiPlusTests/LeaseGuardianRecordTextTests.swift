// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianRecordTextTests.swift

// ==============================================================================
// MODULE: Lease Guardian Record Text Tests
// DESCRIPTION:
// The three small files a keyboard session and its guardian exchange. They are
// read by another process, possibly of another version, so their exact text is
// the contract: one line more, less or different names nothing.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianRecordTextTests: XCTestCase {
	private let token = "00112233445566778899aabbccddeeff"
	private let nonce = "ffeeddccbbaa99887766554433221100"
	private let generation = "1234567890abcdef1234567890abcdef"

	private func record(token: String? = nil, nonce: String? = nil, owner: Int32 = 42) -> LeaseGuardianRecord {
		LeaseGuardianRecord(token: token ?? self.token, nonce: nonce ?? self.nonce, ownerPID: owner, state: .live)
	}
	private var singleton: LeaseGuardianSingletonRecord {
		LeaseGuardianSingletonRecord(generation: generation, state: .active, activationDevice: -7, activationInode: .max)
	}
	private func text(_ data: Data?) -> String? { data.map { String(decoding: $0, as: UTF8.self) } }

	func testTheCommandLineWordsAreTheOnesTheEngineSends() {
		XCTAssertEqual(kKarabinerLeaseGuardianFlag, "--karabiner-lease-guardian")
		XCTAssertEqual(kRemapGuardianStatusFlag, "--remap-guardian-status")
		XCTAssertEqual(kRegisterRemapGuardianFlag, "--register-remap-guardian")
		XCTAssertEqual(kUnregisterRemapGuardianFlag, "--unregister-remap-guardian")
		XCTAssertEqual(kOpenRemapGuardianSettingsFlag, "--open-remap-guardian-settings")
		XCTAssertEqual(kRemapGuardianServiceErrorDomain, "SMAppServiceErrorDomain")
		XCTAssertEqual(kGuardianLaunchctlUnknownServiceStatus, 113)
		XCTAssertEqual(kGuardianMaximumUnacknowledgedRecords, 64)
		XCTAssertEqual(kGuardianThrottleIntervalSeconds, 10)
	}

	func testEachFileHasOneExactText() {
		XCTAssertEqual(text(record().encoded), "ERGOPTI_REMAP_LEASE_V2\n\(token)\n\(nonce)\n42\nLIVE\nshared\n")
		var retired = LeaseGuardianRecord(token: token, nonce: nonce, ownerPID: 42, state: .retired)
		retired.runtime = .owned
		XCTAssertEqual(text(retired.encoded), "ERGOPTI_REMAP_LEASE_V2\n\(token)\n\(nonce)\n42\nRETIRED\nowned\n")
		XCTAssertEqual(text(record().acknowledgement(guardianGeneration: generation)), "ARMED\n\(token)\n\(nonce)\n\(generation)\n")
		XCTAssertEqual(text(singleton.encoded), "ERGOPTI_REMAP_GUARDIAN_V1\n\(generation)\nACTIVE\n-7\n18446744073709551615\n")
		XCTAssertEqual(LeaseGuardianSingletonState.starting.rawValue, "STARTING")
		XCTAssertEqual(LeaseGuardianSingletonState.draining.rawValue, "DRAINING")
	}

	func testATokenIsThirtyTwoLowercaseHexadecimalDigits() {
		XCTAssertTrue(LeaseGuardianRecord.isCanonicalToken("0123456789abcdef0123456789abcdef"))
		let tail = String(repeating: "0", count: 31)
		for wrong in ["", tail, tail + "00", "/" + tail, ":" + tail, "`" + tail, "g" + tail, "A" + tail, "é" + tail] {
			XCTAssertFalse(LeaseGuardianRecord.isCanonicalToken(wrong), wrong)
		}
	}

	func testAValueThatNamesNothingIsNotWritten() {
		XCTAssertNil(record(token: "short").encoded)
		XCTAssertNil(record(nonce: "short").encoded)
		XCTAssertNil(record(owner: 0).encoded)
		XCTAssertNil(record(owner: -1).encoded)
		XCTAssertNotNil(record(owner: 1).encoded)
		XCTAssertNil(record(token: "short").acknowledgement(guardianGeneration: generation))
		XCTAssertNil(record(nonce: "short").acknowledgement(guardianGeneration: generation))
		XCTAssertNil(record().acknowledgement(guardianGeneration: "short"))
		XCTAssertNil(LeaseGuardianSingletonRecord(generation: "short", state: .active, activationDevice: 1, activationInode: 1).encoded)
	}

	/// Every way one line of `text` can be wrong.
	private func damaged(_ text: String, lines wrong: [String]) -> [String] {
		let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
		var damaged = [String(text.dropLast()), text + "\n", "\n" + text, text + "x", text.replacingOccurrences(of: "\n", with: "\r\n"),
			lines.dropFirst().joined(separator: "\n")]
		for (index, line) in wrong.enumerated() {
			var changed = lines
			changed[index] = line
			damaged.append(changed.joined(separator: "\n"))
		}
		return damaged
	}

	func testOnlyTheExactTextIsReadBack() throws {
		let whole = try XCTUnwrap(record().encoded)
		XCTAssertEqual(LeaseGuardianRecord.parse(whole), record())
		for wrong in damaged(try XCTUnwrap(text(whole)), lines: ["ERGOPTI_REMAP_LEASE_V1", "short", "short", "042", "live", "other"]) {
			XCTAssertNil(LeaseGuardianRecord.parse(Data(wrong.utf8)), wrong)
		}
		for owner in ["0", "-1", "", "4294967296"] {
			XCTAssertNil(LeaseGuardianRecord.parse(Data(try XCTUnwrap(text(whole)).replacingOccurrences(of: "\n42\n", with: "\n\(owner)\n").utf8)), owner)
		}
		let state = try XCTUnwrap(singleton.encoded)
		XCTAssertEqual(LeaseGuardianSingletonRecord.parse(state), singleton)
		for wrong in damaged(try XCTUnwrap(text(state)), lines: ["ERGOPTI_REMAP_GUARDIAN_V2", "short", "active", "+7", "-1"]) {
			XCTAssertNil(LeaseGuardianSingletonRecord.parse(Data(wrong.utf8)), wrong)
		}
		XCTAssertNil(LeaseGuardianRecord.parse(Data([0xFF]) + whole))
		XCTAssertNil(LeaseGuardianSingletonRecord.parse(Data([0xFF]) + state))
		XCTAssertNil(LeaseGuardianRecord.parse(Data()))
	}

	func testEveryFileLivesInTheGuardiansOwnFolder() {
		let paths = LeaseGuardianPaths(homeDirectory: "/home/someone"), root = "/home/someone/\(kMacOSSupportHomeRelativePath)/LeaseGuardian/v1"
		XCTAssertEqual(paths.root, root)
		XCTAssertEqual(paths.recordPath(token: token), root + "/records/\(token).lease")
		XCTAssertEqual(paths.acknowledgementPath(token: token), root + "/acknowledgements/\(token).armed")
		XCTAssertEqual(paths.singletonLock, root + "/guardian.lock")
		XCTAssertEqual(paths.activationGate, root + "/activation.lock")
		XCTAssertEqual(LeaseGuardianPaths().root, NSHomeDirectory() + "/\(kMacOSSupportHomeRelativePath)/LeaseGuardian/v1")
	}
}
