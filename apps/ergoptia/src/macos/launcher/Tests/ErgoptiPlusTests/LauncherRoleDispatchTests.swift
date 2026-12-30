// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherRoleDispatchTests.swift

// ==============================================================================
// MODULE: Launcher Role Dispatch Tests
// DESCRIPTION:
// The small decisions around the launcher's headless roles and its child: which
// arguments select a role, when System Settings opens for an approval, how a
// wait status reads, and what the handover shell inherits.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class LauncherRoleDispatchTests: XCTestCase {
	func testARoleIsSelectedByItsFirstArgumentAlone() {
		let roles: [(flag: String, handles: ([String]) -> Bool)] = [
			("--login-startup", LoginStartupWorker.handles),
			("--privacy-access", PrivacyAccessWorker.handles),
		]
		for role in roles {
			XCTAssertTrue(role.handles(["launcher", role.flag]), role.flag)
			XCTAssertTrue(role.handles(["launcher", role.flag, "status"]), role.flag)
			for other in [[], ["launcher"], ["launcher", ""], ["launcher", "status", role.flag], [role.flag]] {
				XCTAssertFalse(role.handles(other), "\(role.flag) \(other)")
			}
		}
	}

	func testAnApprovalOpensSystemSettingsOnceBeforeOrAfterTheToggle() throws {
		for states in [[LoginStartupState.approval], [.disabled, .approval]] {
			var pending = states
			var opened = 0, changes = 0
			let result = try toggleLoginStartup(
				read: { pending.count > 1 ? pending.removeFirst() : pending[0] },
				enable: { changes += 1 }, disable: { changes += 1 }, requestApproval: { opened += 1 })
			XCTAssertEqual(result, .approval)
			XCTAssertEqual(opened, 1)
			XCTAssertEqual(changes, states.count - 1, "a pending approval is not registered again")
		}
	}

	func testAWaitStatusIsAnExitASignalOrUnknown() {
		XCTAssertEqual(decodeEmbeddedProcessWaitStatus(0x0300), .exited(code: 3))
		XCTAssertEqual(decodeEmbeddedProcessWaitStatus(9), .signaled(signal: 9))
		XCTAssertEqual(decodeEmbeddedProcessWaitStatus(0x7e), .signaled(signal: 0x7e))
		XCTAssertEqual(decodeEmbeddedProcessWaitStatus(0x137f), .unavailable(errorCode: EPROTO), "a stopped process")
	}

	func testAForgottenActivityEndsWithItsOwner() {
		var ended = 0
		var activity: EmbeddedChildActivity? = EmbeddedChildActivity(begin: { NSObject() }, end: { _ in ended += 1 })
		activity?.hold()
		XCTAssertEqual(ended, 0)
		activity = nil
		XCTAssertEqual(ended, 1)
	}

	/// The shell outlives the launcher, whose descriptors it must not hold open.
	func testTheHandoverShellIsNamedAndHoldsNoneOfTheLaunchersStreams() throws {
		let shell = try CopyHandover.arm(path: "/nowhere", after: 0x7fff_ffff, opener: "/bin/true", log: "/dev/null")
		defer { shell.waitUntilExit() }
		XCTAssertEqual(shell.arguments?.dropFirst(2).first, "copy-handover", "the name a process list shows")
		for stream in [shell.standardInput, shell.standardOutput, shell.standardError] {
			XCTAssertTrue(stream as? FileHandle === FileHandle.nullDevice)
		}
	}

	func testADeveloperSourceMayBeAnyAbsoluteFolderAndARefusalSaysHowToRepairIt() {
		let resolve = { (root: String, present: Bool) in
			LuaSourceSelection.resolve(infoDictionary: [Identifiers.DevSource.plistKey: root],
				bundlePath: "/A.app", fileExists: { _ in present })
		}
		XCTAssertEqual(resolve("/e", true).developerRoot, "/e")
		guard case let .refused(reason) = resolve("/e", false) else { return XCTFail("a missing clone is refused") }
		XCTAssertTrue(reason.hasSuffix(
			" is missing. Restore that clone or rebuild with ERGOPTI_DEV_SOURCE=1 from the clone to use."), reason)
	}

	func testTheFontsFolderIsAFolderAndAnUnnamedFaceIsRefused() {
		let fonts = MenuFontRegistration.fontsDirectory(configDir: "/A/src/macos")
		XCTAssertEqual(fonts.path, "/A/src/_shared/ui/fonts")
		XCTAssertTrue(fonts.hasDirectoryPath)
		XCTAssertThrowsError(try MenuFontRegistration.faceURLs(fontsDirectory: fonts, readData: { _ in
			Data(#"{"faces": {"regular": {"file": ""}}}"#.utf8)
		}))
	}

	/// kCTFontManagerErrorAlreadyRegistered, as CoreText's public header numbers it.
	func testAFaceTheSessionHoldsIsNotRefused() {
		let face = URL(fileURLWithPath: "/f.otf")
		XCTAssertEqual(MenuFontRegistration.register([face], registrar: { _ in (false, 105) }), [.alreadyRegistered(face)])
		XCTAssertEqual(MenuFontRegistration.register([face], registrar: { _ in (false, 106) }), [.refused(face, code: 106)])
	}
}
