// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportChannelAdministratorTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Channel Administrator Tests
// DESCRIPTION:
// The helper runs as the administrator and serves an ordinary user. A meeting place
// that belongs to the administrator is no user's, so nobody is met there.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportChannelAdministratorTests: XCTestCase {
	func testAPlaceOfTheAdministratorIsNoMeeting() throws {
		// The program of this process is not on the disk of the room: who it is was asked before.
		let fixture = try VHIDReportFixture()
		defer { XCTAssertNoThrow(try fixture.remove()) }
		var here = fixture.system.surroundings
		let (known, code) = here.principal()
		XCTAssertEqual(known, errSecSuccess)
		let (found, file) = here.system.staticCode(try XCTUnwrap(code))
		XCTAssertEqual(found, errSecSuccess)
		here.principal = { (errSecSuccess, code) }
		here.system.staticCode = { _ in (errSecSuccess, file) }
		here.users = { fixture.publisherUsers }
		try AdministratorRoom.run { room in
			try fixture.write("helper", to: fixture.program, mode: 0o755)
			try fixture.write("words", to: fixture.helper.appendingPathComponent("Contents/Info.plist"))
			try fixture.openMeeting()
			let native = fixture.system.peer, files = openDescriptors()
			var asked = 0, publisherFiles: Set<Int32> = [], publisher = false
			fixture.system.peer = { asked += 1; return native($0) }
			fixture.system.installer = {
				let found = try? OwnedRuntimePublisherIdentity.acquire(role: .installer, protected: false, in: here).get()
				publisher = found?.current() == true
				publisherFiles = openDescriptors()
				return found
			}
			let root = try offMainThread { [system = fixture.system] in OwnedVirtualHIDDaemonReportRequestChannel.Root.acquire(in: system) }
			let own = openDescriptors().subtracting(publisherFiles).subtracting(files)
			room.check(publisher, "the helper is itself")
			room.equal(own.count, 1, "the place was looked at, and no connection was tried")
			for number in own {
				var value = stat()
				room.check(fstat(number, &value) == 0 && value.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) && value.st_uid == 0, "the place of the administrator")
			}
			room.check(!root.current(), "nobody is met")
			room.equal(asked, 0, "nobody was looked at")
			room.check(root.retire() != nil, "nothing is owed")
		}
	}
}
#endif
