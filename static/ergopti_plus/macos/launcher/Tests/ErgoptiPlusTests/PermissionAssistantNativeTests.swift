// Tests/ErgoptiPlusTests/PermissionAssistantNativeTests.swift
// The permissions assistant's native roles: the privacy reader asks macOS only
// on request, and the drag panel parses its arguments and sits beside Settings.

import IOKit.hid
import XCTest
@testable import ErgoptiPlus

final class PermissionAssistantNativeTests: XCTestCase {
	/// Fake native calls that record what was asked.
	private final class Recorder {
		var asked: [String] = []
		var listen: IOHIDAccessType = kIOHIDAccessTypeDenied
		var screen = false
		var trusted = false

		var calls: PrivacyAccessCalls {
			PrivacyAccessCalls(
				checkListenEvent: { self.asked.append("check_listen"); return self.listen },
				requestListenEvent: { self.asked.append("request_listen"); return false },
				preflightScreenCapture: { self.asked.append("preflight_screen"); return self.screen },
				requestScreenCapture: { self.asked.append("request_screen"); return self.screen },
				accessibilityTrusted: { prompt in self.asked.append(prompt ? "ax_prompt" : "ax_check"); return self.trusted }
			)
		}
	}

	func testStatusNeverPrompts() {
		let recorder = Recorder()
		var printed: [String] = []
		for service in PrivacyService.allCases {
			XCTAssertEqual(PrivacyAccessWorker.run(arguments: ["launcher", "--privacy-access", "status", service.rawValue],
				calls: recorder.calls, output: { printed.append($0) }), 0)
		}
		XCTAssertEqual(recorder.asked, ["check_listen", "preflight_screen", "ax_check"])
		XCTAssertEqual(printed, ["denied", "denied", "denied"])
	}

	func testRequestAsksMacOSForItsPrompt() {
		let recorder = Recorder()
		recorder.listen = kIOHIDAccessTypeUnknown
		var printed: [String] = []
		for service in PrivacyService.allCases {
			XCTAssertEqual(PrivacyAccessWorker.run(arguments: ["launcher", "--privacy-access", "request", service.rawValue],
				calls: recorder.calls, output: { printed.append($0) }), 0)
		}
		XCTAssertEqual(recorder.asked, ["request_listen", "check_listen", "request_screen", "ax_prompt"])
		XCTAssertEqual(printed, ["unknown", "denied", "denied"])
	}

	func testRefusesMalformedArgumentsWithoutAsking() {
		let recorder = Recorder()
		for arguments in [["launcher", "--privacy-access"], ["launcher", "--privacy-access", "status"],
			["launcher", "--privacy-access", "grant", "accessibility"],
			["launcher", "--privacy-access", "status", "camera"],
			["launcher", "--privacy-access", "status", "accessibility", "extra"]] {
			XCTAssertEqual(PrivacyAccessWorker.run(arguments: arguments, calls: recorder.calls, output: { _ in }), 64)
		}
		XCTAssertEqual(recorder.asked, [])
		XCTAssertTrue(PrivacyAccessWorker.handles(arguments: ["launcher", "--privacy-access", "status", "accessibility"]))
		XCTAssertFalse(PrivacyAccessWorker.handles(arguments: ["launcher", "--input-monitoring", "status"]))
	}

	func testDragPanelParsesItsArgumentsInAnyOrder() {
		let parsed = PermissionDragPanelRequest.parse(["launcher", "--permission-drag-panel",
			"--hint", "Drag me", "--app", "/Applications/Example.app", "--name", "Example"])
		XCTAssertEqual(parsed, PermissionDragPanelRequest(appPath: "/Applications/Example.app", hint: "Drag me", name: "Example"))
	}

	@MainActor
	func testDragPanelRefusesWhatIsNotAnAbsoluteAppBundle() {
		let bad: [[String]] = [
			["launcher", "--permission-drag-panel", "--app", "Example.app", "--hint", "h", "--name", "n"],
			["launcher", "--permission-drag-panel", "--app", "/usr/bin/true", "--hint", "h", "--name", "n"],
			["launcher", "--permission-drag-panel", "--app", "/A.app", "--hint", "", "--name", "n"],
			["launcher", "--permission-drag-panel", "--app", "/A.app", "--app", "/B.app", "--name", "n"],
			["launcher", "--permission-drag-panel", "--app", "/A.app", "--hint", "h"],
			["launcher", "--permission-drag-panel", "--app", "/A.app", "--hint", "h", "--bogus", "n"]
		]
		for arguments in bad { XCTAssertNil(PermissionDragPanelRequest.parse(arguments), "\(arguments)") }
		XCTAssertEqual(PermissionDragPanel.run(arguments: ["launcher", "--permission-drag-panel"]), 64)
	}

	func testPanelSitsRightOfSettingsWhenThereIsRoom() {
		let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
		let settings = CGRect(x: 300, y: 200, width: 700, height: 600)
		let frame = PermissionDragPanelPlacement.frame(panel: CGSize(width: 300, height: 128), settings: settings, screen: screen)
		XCTAssertEqual(frame.minX, settings.maxX + PermissionDragPanelPlacement.gap)
		XCTAssertEqual(frame.midY, settings.midY)
		XCTAssertTrue(PermissionDragPanelPlacement.pointsLeft(panel: frame, settings: settings))
	}

	func testPanelFallsBackToTheLeftThenInsideAndStaysOnScreen() {
		let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
		let size = CGSize(width: 300, height: 128)
		let left = PermissionDragPanelPlacement.frame(panel: size,
			settings: CGRect(x: 500, y: 100, width: 690, height: 600), screen: screen)
		XCTAssertEqual(left.maxX, 500 - PermissionDragPanelPlacement.gap)
		XCTAssertFalse(PermissionDragPanelPlacement.pointsLeft(panel: left,
			settings: CGRect(x: 500, y: 100, width: 690, height: 600)))
		let inside = PermissionDragPanelPlacement.frame(panel: size,
			settings: CGRect(x: 100, y: -50, width: 1050, height: 200), screen: screen)
		XCTAssertTrue(screen.contains(inside), "\(inside)")
	}

	func testPanelWaitsAtTheRightOfTheScreenWithoutSettings() {
		let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
		let frame = PermissionDragPanelPlacement.frame(panel: CGSize(width: 300, height: 128), settings: nil, screen: screen)
		XCTAssertTrue(screen.contains(frame))
		XCTAssertGreaterThan(frame.minX, screen.midX)
	}

	func testWindowListRectanglesFlipToCocoaCoordinates() {
		let cocoa = PermissionDragPanelPlacement.cocoa(fromWindowList: CGRect(x: 10, y: 20, width: 100, height: 50), primaryHeight: 900)
		XCTAssertEqual(cocoa, CGRect(x: 10, y: 830, width: 100, height: 50))
	}
}
