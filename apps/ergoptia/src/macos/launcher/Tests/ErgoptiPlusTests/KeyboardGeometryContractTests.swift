// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/KeyboardGeometryContractTests.swift

// ==============================================================================
// MODULE: Keyboard Geometry Contract Tests
// DESCRIPTION:
// The Lua child reads the geometry under the name the launcher publishes, and a
// partition is refused for its own ranges, not for the total they reach.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class KeyboardGeometryContractTests: XCTestCase {
	func testTheLuaChildReadsTheNameTheLauncherPublishes() throws {
		var macos = URL(fileURLWithPath: #filePath)
		for _ in 0..<4 { macos.deleteLastPathComponent() }
		let reader = try String(
			contentsOf: macos.appendingPathComponent("platform/input/keyboard_geometry.lua"), encoding: .utf8)
		XCTAssertTrue(reader.contains("local ENVIRONMENT_KEY = \"\(kKeyboardGeometryEnvironment)\"\n"))
	}

	func testAnEmptyRangeInsideACompletePartitionIsRefused() {
		XCTAssertThrowsError(try KeyboardGeometryMap(ranges: [
			KeyboardGeometryRange(first: 0, last: -1, form: .ansi),
			KeyboardGeometryRange(first: 0, last: KeyboardGeometryMap.maximum, form: .iso),
		]))
	}

	func testARangePastTheLastModelIsRefusedBeforeItsEndIsAdded() {
		XCTAssertThrowsError(try KeyboardGeometryMap(ranges: [
			KeyboardGeometryRange(first: 0, last: .max, form: .ansi),
		]))
	}
}
