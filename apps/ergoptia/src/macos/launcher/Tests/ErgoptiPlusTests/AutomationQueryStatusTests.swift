// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/AutomationQueryStatusTests.swift

// ==============================================================================
// MODULE: Automation Query Status Tests
// DESCRIPTION:
// The status a permission question answers with is a whole number, written as one.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class AutomationQueryStatusTests: XCTestCase {
	/// Minus nothing is no status wherever the system writes it with its sign, as a Mac does.
	func testAStatusWrittenOtherwiseIsNoAnswer() throws {
		let arguments = ["owned", "--automation-query-worker", "permission-observation", "19"]
		let packet = try XCTUnwrap(OwnedAutomationQueryWorker.permissionObservationPacket(nonce: 19, addressStatus: 0, permissionStatus: 0))
		let whole = String(decoding: try JSONSerialization.data(withJSONObject: packet), as: UTF8.self)
		XCTAssertTrue(whole.contains("\"osstatus\":0"))
		func isAnswer(_ status: String) -> Bool {
			let bytes = Data(whole.replacingOccurrences(of: "\"osstatus\":0", with: "\"osstatus\":" + status).utf8)
			return OwnedAutomationQueryWorker.bridgePacketMatches(bytes, arguments: arguments)
		}
		XCTAssertTrue(isAnswer("0"))
		XCTAssertFalse(isAnswer("0.5"))
		XCTAssertEqual(isAnswer("-0.0"), NSNumber(value: -0.0).stringValue == "0")
	}
}
