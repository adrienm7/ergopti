// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InputSourceIdentityTests.swift

// ==============================================================================
// MODULE: Input Source Identity Tests
// DESCRIPTION:
// Two keyboard layouts under one identifier: neither is chosen, whatever their names.
// And a refused login setting leaves its cause in the log.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class InputSourceIdentityTests: XCTestCase {
	private struct Refused: Error { let word: String }

	func testTwoLayoutsUnderOneIdentifierAreNeverChosenBetween() throws {
		var chosen: [String] = []
		func choose(_ identifiers: [String]) throws -> InputSourceSelectionResult {
			try selectKeyboardInputSource("one", localisedName: "Name", inventory: identifiers.enumerated().map { ($0.offset, $0.element) },
				sourceID: { $0.1 }, sourceName: { "\($0.0)" }, select: { chosen.append("\($0.0)"); return 0 })
		}
		for identifiers in [["one", "one"], ["one", "two", "one"]] {
			XCTAssertThrowsError(try choose(identifiers)) {
				guard case InputSourceSelectionError.ambiguousIdentifier = $0 else { return XCTFail("\($0)") }
			}
		}
		XCTAssertEqual(chosen, [])
		XCTAssertEqual(try choose(["two", "one"]), .status(0))
		XCTAssertEqual(chosen, ["1"])
	}

	func testEachRolePassesItsOwnWords() {
		var asked: [[String]] = []
		func run(_ arguments: [String]) -> Int32 {
			InputSourceSelectionWorker.run(arguments: ["launcher"] + arguments, select: { asked.append([$0]); return .missing },
				selectByName: { asked.append([$0, $1]); return .missing }, writeOutput: { _ in true })
		}
		XCTAssertEqual(run([kInputSourceSelectionFlag, "id"]), 0)
		XCTAssertEqual(run([kInputSourceSelectionByNameFlag, "name", "id"]), 0)
		XCTAssertEqual(asked, [["id"], ["name", "id"]])
	}

	func testARefusedLoginSettingIsWrittenInTheLog() throws {
		let word = UUID().uuidString
		let refusal: () throws -> Void = { throw Refused(word: word) }
		let service = LoginStartupService(state: { .disabled }, enable: refusal, disable: refusal, requestApproval: {})
		XCTAssertEqual(LoginStartupWorker.run(arguments: ["launcher", "--login-startup", "toggle"], identifier: kErgoptiBundleId,
			bundle: URL(fileURLWithPath: "/Applications/Any.app"), service: { service }, write: { _ in }), 70)
		XCTAssertTrue(try String(contentsOf: URL(fileURLWithPath: LauncherLog.filePath), encoding: .utf8).contains(word))
	}
}
