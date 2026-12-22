// Tests/ErgoptiPlusTests/PermissionAssistantNativeTests.swift
// The permissions assistant's native roles: the privacy reader asks macOS only
// on request, and the drag icon parses its arguments and covers the row slot.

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
			"--at", "120.5,64", "--app", "/Applications/Example.app"])
		XCTAssertEqual(parsed, PermissionDragPanelRequest(appPath: "/Applications/Example.app",
			origin: CGPoint(x: 120.5, y: 64)))
		let owned = PermissionDragPanelRequest.parse(["launcher", "--permission-drag-panel",
			"--launcher", "4242", "--at", "120.5,64", "--app", "/Applications/Example.app"])
		XCTAssertEqual(owned, PermissionDragPanelRequest(appPath: "/Applications/Example.app",
			origin: CGPoint(x: 120.5, y: 64), launcherPid: 4242))
	}

	/// CI run 50969079022 (drag-icon-passes-quit-on): « quit <bundle id> » reached the icon, which shares the
	/// app's bundle; the icon ended and the app kept running.
	func testAQuitIsPassedOnToTheLauncherOnly() {
		var asked: [pid_t] = []
		// This test process is a running application of another bundle, as a reused pid would be.
		XCTAssertFalse(PermissionDragPanel.passQuitOn(to: 4242) { pid in
			asked.append(pid)
			return NSRunningApplication.current
		})
		XCTAssertEqual(asked, [4242])
		XCTAssertFalse(PermissionDragPanel.passQuitOn(to: 4242) { _ in nil })
		XCTAssertFalse(PermissionDragPanel.passQuitOn(to: nil) { _ in
			XCTFail("no launcher was named")
			return nil
		})
	}

	func testAPassedOnQuitKeepsTheIcon() {
		var passed = 0
		let owner = PermissionDragPanelQuitOwner(passOn: { passed += 1; return true })
		let event = NSAppleEventDescriptor.null()
		// Were it to end this process, no later line would run.
		owner.handleQuit(event, withReplyEvent: event)
		XCTAssertEqual(passed, 1)
	}

	func testDragPanelRefusesWhatIsNotAnAbsoluteAppBundleOrAPoint() {
		let bad: [[String]] = [
			["launcher", "--permission-drag-panel", "--app", "Example.app", "--at", "1,2"],
			["launcher", "--permission-drag-panel", "--app", "/usr/bin/true", "--at", "1,2"],
			["launcher", "--permission-drag-panel", "--app", "/A.app", "--at", "1"],
			["launcher", "--permission-drag-panel", "--app", "/A.app", "--at", "nan,2"],
			["launcher", "--permission-drag-panel", "--app", "/A.app", "--app", "/B.app"],
			["launcher", "--permission-drag-panel", "--app", "/A.app"],
			["launcher", "--permission-drag-panel", "--app", "/A.app", "--bogus", "1,2"],
			["launcher", "--permission-drag-panel", "--app", "/A.app", "--at", "1,2", "--launcher", "1"],
			["launcher", "--permission-drag-panel", "--app", "/A.app", "--at", "1,2", "--launcher", "x"]
		]
		for arguments in bad { XCTAssertNil(PermissionDragPanelRequest.parse(arguments), "\(arguments)") }
		XCTAssertEqual(PermissionDragPanel.run(arguments: ["launcher", "--permission-drag-panel"]), 64)
	}

	/// Field report 2026-12-18 (permissions-assistant-inline-drag): the icon sits in the assistant's row and
	/// follows it, from the slot's top left corner in window-list coordinates.
	func testTheIconCoversTheRowSlotAndFollowsIt() {
		let side = PermissionDragPanelPlacement.side
		XCTAssertEqual(PermissionDragPanelPlacement.frame(topLeft: CGPoint(x: 10, y: 20), primaryHeight: 900),
			CGRect(x: 10, y: 900 - 20 - side, width: side, height: side))
		XCTAssertEqual(PermissionDragPanelPlacement.move("at 30,40"), CGPoint(x: 30, y: 40))
		XCTAssertNil(PermissionDragPanelPlacement.move("go 30,40"))
		XCTAssertNil(PermissionDragPanelPlacement.move("at 30;40"))
	}
}
