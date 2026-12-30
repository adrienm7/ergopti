// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreLaunchctlAdministratorTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Launchctl Administrator Tests
// DESCRIPTION:
// The system's own program as root finds it: unless a test says otherwise it must
// belong to root, and the open file must be the one its name leads to.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreLaunchctlAdministratorTests: XCTestCase {
	private func look(_ path: String, _ descriptor: Int32) throws {
		try OwnedRuntimeCoreLaunchctl.systemCode(path: path, descriptor: descriptor, signed: { _ in true })
	}

	func testAProgramOfRootIsTheSystemsAndOneUnderItsNameIsNot() throws {
		try AdministratorRoom.run { room in
			let path = "/program"
			try OwnedRuntimeHelperFixture.write("program", to: URL(fileURLWithPath: path), mode: 0o755)
			let held = Darwin.open(path, O_RDONLY)
			room.check(room.refusal { try self.look(path, held) } == nil, "root's program")
			#if os(Linux)
			// The same number, but on another volume: another file.
			let other = try room.namesake(of: path)
			room.equal(chmod(other, 0o755), 0, "chmod")
			room.check(room.lay(other, over: path), "laid over")
			room.equal(room.refusal { try self.look(path, held) } as? OwnedRuntimeInstallFailure, .signature, "refused")
			#endif
		}
	}
}
#endif
