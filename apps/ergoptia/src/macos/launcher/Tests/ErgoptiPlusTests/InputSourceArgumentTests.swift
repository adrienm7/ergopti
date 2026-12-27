// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InputSourceArgumentTests.swift

// ==============================================================================
// MODULE: Input Source Argument Tests
// DESCRIPTION:
// What the two roles that change the keyboard layouts refuse before the system
// is asked anything, and which identifier they pass on. The system is played.
// ==============================================================================

import XCTest
@testable import ErgoptiPlus

final class InputSourceArgumentTests: XCTestCase {
	private func backend(_ asked: @escaping () -> Void) -> InputSourceUpgradeBackend<Int> {
		InputSourceUpgradeBackend<Int>(find: { _ in asked(); return 1 }, disable: { _ in asked(); return 0 },
			enable: { _ in asked(); return 0 }, select: { _ in asked(); return 0 })
	}

	func testAnUpgradeWithNothingOrABrokenNameAsksTheSystemNothing() {
		var asked = 0
		let good = "layout"
		for replacements in [[], [InputSourceReplacement(oldID: "", newID: good)], [InputSourceReplacement(oldID: good, newID: "")],
			[InputSourceReplacement(oldID: good, newID: good), InputSourceReplacement(oldID: "a\0b", newID: good)]] {
			XCTAssertThrowsError(try upgradeNativeInputSources(replacements, backend: backend { asked += 1 }), "\(replacements)")
		}
		XCTAssertEqual(asked, 0)
	}

	func testAnIdentifierMayFillItsLimitAndNotOneByteMore() {
		XCTAssertTrue(isValidKeyboardSourceIdentifier(String(repeating: "a", count: 1_024)))
		XCTAssertFalse(isValidKeyboardSourceIdentifier(String(repeating: "a", count: 1_025)))
	}

	func testARoleNamedWithoutAnyArgumentIsStillItsRole() {
		XCTAssertTrue(InputSourceUpgradeWorker.handles(arguments: ["launcher", kInputSourceUpgradeFlag]))
		XCTAssertTrue(InputSourceSelectionWorker.handles(arguments: ["launcher", kInputSourceSelectionFlag]))
		XCTAssertFalse(InputSourceUpgradeWorker.handles(arguments: ["launcher"]))
		XCTAssertFalse(InputSourceSelectionWorker.handles(arguments: ["launcher"]))
	}

	func testTheSelectionPassesTheIdentifierItWasGiven() {
		var selected: [String] = [], written = ""
		let status = InputSourceSelectionWorker.run(arguments: ["launcher", kInputSourceSelectionFlag, "org.layout"],
			select: { selected.append($0); return .missing },
			writeOutput: { written = String(decoding: $0, as: UTF8.self); return true })
		XCTAssertEqual(status, 0)
		XCTAssertEqual(selected, ["org.layout"])
		XCTAssertEqual(written, "MISS\n")
	}

	func testTheChildActivityIsSeenHeld() {
		let activity = EmbeddedChildActivity(begin: { NSObject() }, end: { _ in })
		XCTAssertFalse(activity.isHeld)
		activity.hold()
		XCTAssertTrue(activity.isHeld)
		activity.release()
		XCTAssertFalse(activity.isHeld)
	}

	func testAKnownFatalReportNamesNoUnknownKind() {
		let report = EmbeddedFatalReport(kind: .boot, stage: "config", message: "m", detail: "broken", unrecognizedKind: nil)
		XCTAssertEqual(report.diagnostic, "Embedded runtime stopped at boot stage 'config': broken")
	}

	/// The sentences the three launchers share, by the reason's name.
	func testEachRefusalOfASecondLaunchNamesItsSentence() {
		XCTAssertEqual(SecondLaunchRefusal.stillRunning.localeKey, "second_launch.still_running")
		XCTAssertEqual(SecondLaunchRefusal.unidentified.localeKey, "second_launch.unidentified")
		XCTAssertEqual(SecondLaunchRefusal.clone.localeKey, "second_launch.clone")
	}

	func testAnUnreadableFaceListSaysWhichFile() {
		XCTAssertEqual(MenuFontManifestError.unreadable("/f.json").description, "cannot read /f.json")
		XCTAssertEqual(MenuFontManifestError.malformed("/f.json").description, "/f.json is not a menu face manifest")
	}
}
