// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/PermissionDragRequestTests.swift

// ==============================================================================
// MODULE: Permission Drag Request Tests
// DESCRIPTION:
// What the drag icon's role accepts on its command line. Each refused list
// differs from an accepted one by a single argument.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class PermissionDragRequestTests: XCTestCase {
	private func parse(_ arguments: String...) -> PermissionDragPanelRequest? {
		PermissionDragPanelRequest.parse(["launcher", "--permission-drag-panel"] + arguments)
	}

	func testTheRequestIsReadWithAndWithoutItsLauncher() {
		XCTAssertEqual(parse("--app", "/A.app", "--at", "1,-2.5"),
			PermissionDragPanelRequest(appPath: "/A.app", origin: CGPoint(x: 1, y: -2.5)))
		XCTAssertEqual(parse("--app", "/A.app", "--at", "1,2", "--launcher", "2")?.launcherPid, 2)
	}

	func testAnotherRoleOrAnotherCountIsNotThisRequest() {
		XCTAssertNil(PermissionDragPanelRequest.parse(["launcher", "--other", "--app", "/A.app", "--at", "1,2"]))
		XCTAssertNil(parse("--app", "/A.app", "--at", "1,2", "extra"))
		XCTAssertNil(parse("--app", "/A.app", "--at", "1,2", "--launcher"))
		XCTAssertNil(parse("--app", "/A.app"))
	}

	func testAnUnknownOrRepeatedKeyIsRefused() {
		XCTAssertNil(parse("--app", "/A.app", "--at", "1,2", "--bogus", "3"))
		XCTAssertNil(parse("--app", "/A.app", "--at", "1,2", "--app", "/B.app"))
	}

	func testTheApplicationIsAnAbsoluteBundle() {
		XCTAssertNil(parse("--app", "A.app", "--at", "1,2"))
		XCTAssertNil(parse("--app", "/usr/bin/true", "--at", "1,2"))
	}

	/// Process 1 starts every other one: a quit is never passed on to it.
	func testTheLauncherIsAnOrdinaryProcess() {
		for text in ["1", "0", "-5", "x", ""] {
			XCTAssertNil(parse("--app", "/A.app", "--at", "1,2", "--launcher", text), text)
		}
	}

	func testAPointIsTwoFiniteNumbers() {
		XCTAssertEqual(PermissionDragPanelPlacement.point("0,0"), .zero)
		for text in ["", "1", "1,2,3", "1,,2", ",1,2", "1,2,", "inf,2", "1,inf", "nan,2", "1,nan", "a,b"] {
			XCTAssertNil(PermissionDragPanelPlacement.point(text), text)
		}
	}

	/// The page's slot in privacy_settings has this size, in points.
	func testTheRoleIsSelectedByItsFlagAndDrawsAFortyPointIcon() {
		XCTAssertEqual(PermissionDragPanelPlacement.side, 40)
		XCTAssertTrue(PermissionDragPanel.handles(arguments: ["launcher", "--permission-drag-panel"]))
		for other in [[], ["launcher"], ["launcher", "--other"], ["launcher", "--other", "--permission-drag-panel"]] {
			XCTAssertFalse(PermissionDragPanel.handles(arguments: other))
		}
		XCTAssertTrue(InputMonitoringAccessWorker.handles(arguments: ["launcher", InputMonitoringAccessWorker.flag]))
	}
}
