// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainForeignTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Foreign Tests
// DESCRIPTION:
// Somebody else's file came in the place of one of the launcher's: it is neither
// removed nor believed, and a number that once was another's is never trusted
// again, even when everything looks as before. Also, two threads never use the
// meeting place at the same moment.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainForeignTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private typealias Channel = VHIDReportMainDesk.Channel
	private var desk: VHIDReportMainDesk!
	private var before: Set<Int32> = []

	override func setUpWithError() throws { before = openDescriptors(); desk = try Desk(); try desk.meet() }
	override func tearDownWithError() throws { try end() }
	private func end() throws { try desk?.remove(); desk = nil; VHIDReportFixture.close(since: before) }
	private func renew() throws { try end(); desk = try Desk(); try desk.meet() }

	func testAForeignSocketOrFolderIsNotRemoved() throws {
		let path = desk.channel.path
		XCTAssertEqual(Darwin.rename(path, path + "-aside"), 0)
		XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: nil))
		XCTAssertFalse(desk.channel.retire()); XCTAssertFalse(desk.channel.retired())
		XCTAssertTrue(desk.exists(path), "the file of somebody else stays")
		try renew()
		// The launcher's own folder is elsewhere now: its socket goes, the folder that took its name stays.
		XCTAssertEqual(Darwin.rename(desk.place, desk.place + "-aside"), 0)
		XCTAssertEqual(Darwin.mkdir(desk.place, 0o700), 0)
		XCTAssertFalse(desk.channel.retire()); XCTAssertFalse(desk.channel.retired())
		XCTAssertTrue(desk.exists(desk.place), "the folder of somebody else stays")
	}

	/// What was already removed is not looked for again once the rest can be.
	func testAFolderThatWasNotEmptyIsRemovedLater() throws {
		let extra = desk.place + "/extra"
		XCTAssertTrue(FileManager.default.createFile(atPath: extra, contents: nil))
		XCTAssertFalse(desk.channel.retire()); XCTAssertFalse(desk.exists(desk.channel.path))
		XCTAssertFalse(desk.channel.retire()); XCTAssertTrue(desk.exists(extra))
		XCTAssertEqual(Darwin.unlink(extra), 0)
		XCTAssertTrue(desk.channel.retire()); XCTAssertTrue(desk.channel.retired())
		XCTAssertEqual(try desk.places(), [])
	}

	/// Lends one of the launcher's numbers to another file during this, then gives it back; its folder may be away meanwhile.
	private func lending(_ name: String, away: Bool = false, during body: () -> Void) throws {
		let number = try desk.number(name), saved = Darwin.dup(number), place = desk.place
		Desk.replace(number, by: Desk.pipe().reader)
		if away { XCTAssertEqual(Darwin.rename(place, place + "-away"), 0) }
		body()
		if away { XCTAssertEqual(Darwin.rename(place + "-away", place), 0) }
		Desk.replace(number, by: saved)
	}

	func testANumberThatOnceWasAnothersIsNotTrustedAgain() throws {
		try lending("directory", away: true) { XCTAssertFalse(desk.channel.current()) }
		XCTAssertFalse(desk.channel.current(), "looked at")
		try renew()
		let end = try desk.enter()
		desk.change = { _ in nil }
		try lending("stream") { XCTAssertFalse(desk.channel.sendRequest()) }
		desk.change = { $0 }
		XCTAssertFalse(desk.channel.sendRequest(), "spoken to")
		XCTAssertEqual(end.receive(1, within: 50), Data())
	}

	func testNothingIsRemovedThroughANumberThatOnceWasAnothers() throws {
		try lending("directory") { XCTAssertFalse(desk.channel.retire()) }
		XCTAssertFalse(desk.channel.retire(), "its socket removed")
		XCTAssertTrue(desk.exists(desk.channel.path))
		for name in ["directory", "parent"] {
			try renew()
			let extra = desk.place + "/extra"
			XCTAssertTrue(FileManager.default.createFile(atPath: extra, contents: nil))
			XCTAssertFalse(desk.channel.retire()); XCTAssertEqual(Darwin.unlink(extra), 0)
			try lending(name, away: true) { XCTAssertFalse(desk.channel.retire()) }
			XCTAssertFalse(desk.channel.retire(), "\(name): the folder removed")
			XCTAssertTrue(desk.exists(desk.place), name)
		}
	}

	/// A number closed by mistake does not close the door, nor hang up on the helper.
	func testANumberClosedByMistakeDoesNotEndTheMeeting() throws {
		XCTAssertEqual(Darwin.close(try desk.number("listener")), 0)
		_ = try VHIDReportEnd.connect(desk.channel.path)
		try renew()
		let end = try desk.enter()
		XCTAssertEqual(Darwin.close(try desk.number("stream")), 0)
		XCTAssertEqual(fcntl(end.descriptor, F_SETFL, O_NONBLOCK), 0)
		var byte: UInt8 = 0
		XCTAssertEqual(Darwin.read(end.descriptor, &byte, 1), -1, "nothing was said, and nobody hung up")
		XCTAssertEqual(errno, EAGAIN)
	}

	/// The watch on the helper was replaced by the watch on another process that has ended well.
	func testTheEndOfAnotherProcessIsNotTheHelpers() throws {
		_ = try desk.enter()
		let another = try VHIDReportChild()
		var error: Int32 = 0
		let watch = ergopti_process_exit_monitor_open(another.identifier, &error)
		XCTAssertGreaterThan(watch, STDERR_FILENO)
		var ours = stat(), theirs = stat()
		XCTAssertEqual(Darwin.fstat(try desk.number("monitor"), &ours), 0); XCTAssertEqual(Darwin.fstat(watch, &theirs), 0)
		another.end(0)
		// A Mac tells nothing that would set two watches apart.
		try XCTSkipIf(OwnedVHDReportDescriptor.same(ours, theirs), "this system does not tell two watches apart")
		desk.look = Desk.at(1) { [desk] in desk!.replace("monitor", by: watch) }
		XCTAssertNil(desk.channel.exited())
		XCTAssertTrue(desk.channel.failed()); XCTAssertNil(desk.channel.exited())
	}

	func testAPlaceThatWasNotMadeHasNoPath() throws {
		for _ in 0..<2 {
			let refused = Channel.acquire(from: desk.issuer)
			XCTAssertEqual(refused.path, "")
			XCTAssertTrue(refused.retire())
		}
	}

	func testAPlaceThatEndedHoldsNoFile() throws {
		let files = steadyOpenFileCount()
		XCTAssertTrue(try desk.another().retire())
		XCTAssertEqual(openFileCount(), files)
	}

	/// While one thread lets the helper in, every other one waits: none of them sees half of a change. It is held
	/// when the helper is first asked who it is, then when it is already known.
	func testOneThreadAtATimeUsesThePlaceWhileTheHelperComesIn() throws {
		for question in 1...2 {
			let end = try VHIDReportEnd.connect(desk.channel.path)
			let entered = DispatchSemaphore(value: 0), leave = DispatchSemaphore(value: 0), accepted = DispatchSemaphore(value: 0)
			let channel = desk.channel!, expectation = desk.expectation!
			desk.peered = Desk.at(question) { entered.signal(); leave.wait() }
			Thread.detachNewThread { _ = channel.accept(expected: expectation); accepted.signal() }
			entered.wait()
			var uses: [(String, () -> Void)] = [("current", { _ = channel.current() }), ("accept", { _ = channel.accept(expected: expectation) })]
			uses += [("send", { _ = channel.sendRequest() }), ("withdraw", { _ = channel.withdraw() }), ("receive", { _ = channel.receive() })]
			uses += [("exited", { _ = channel.exited() }), ("retire", { _ = channel.retire() })]
			let lock = NSLock(), all = DispatchGroup()
			var answered: [String] = []
			for (name, use) in uses {
				all.enter()
				Thread.detachNewThread { use(); lock.withLock { answered.append(name) }; all.leave() }
			}
			usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
			XCTAssertEqual(lock.withLock { answered }, [])
			leave.signal(); accepted.wait()
			XCTAssertEqual(all.wait(timeout: .now() + 10), .success)
			end.close()
			try renew()
		}
	}

	// ==================================================
	// ===== Looked at again before each step =====
	// ==================================================

	/// The launcher is looked at this many times before it does the thing: lost at any of them, it does not do it,
	/// and once it is itself again the meeting goes on as if nothing had been asked.
	func testNobodyIsLetInByALauncherThatWasLost() throws {
		_ = try VHIDReportEnd.connect(desk.channel.path)
		for look in 1...2 {
			desk.look = Desk.at(look) { [desk] in desk!.fixture.users = (0, 0) }
			XCTAssertFalse(desk.channel.accept(expected: desk.expectation), "\(look)")
			desk.look = nil; desk.fixture.users = (501, 501)
			XCTAssertFalse(desk.channel.failed(), "\(look): the helper still waits at the door")
		}
		XCTAssertTrue(desk.channel.accept(expected: desk.expectation))
	}

	/// Four looks to know the helper, and all four again before its number is written to.
	func testNothingIsSaidByALauncherThatWasLost() throws {
		for look in 1...8 {
			for stop in [false, true] {
				let end = try desk.enter()
				desk.look = Desk.at(look) { [desk] in desk!.fixture.users = (0, 0) }
				XCTAssertFalse(stop ? desk.channel.withdraw() : desk.channel.sendRequest(), "\(look)")
				XCTAssertEqual(end.receive(1, within: 5), Data(), "\(look)")
				desk.look = nil; desk.fixture.users = (501, 501)
				try renew()
			}
		}
	}

	/// Two looks at the launcher and four at the helper, twice, before a byte of its report is taken.
	func testNothingIsTakenByALauncherThatWasLost() throws {
		for look in 1...12 {
			let end = try desk.enter(), number = try desk.number("stream")
			end.send(Data(count: 1))
			desk.look = Desk.at(look) { [desk] in desk!.fixture.users = (0, 0) }
			XCTAssertNil(desk.channel.receive(), "\(look)")
			var byte: UInt8 = 9
			XCTAssertEqual(Darwin.recv(number, &byte, 1, Int32(MSG_PEEK)), 1, "\(look): it is still there")
			desk.look = nil; desk.fixture.users = (501, 501)
			try renew()
		}
	}

	func testTheEndIsNotReadByALauncherThatWasLost() throws {
		_ = try desk.enter()
		desk.fixture.child.end(0)
		for look in 1...2 {
			desk.look = Desk.at(look) { [desk] in desk!.fixture.users = (0, 0) }
			XCTAssertNil(desk.channel.exited(), "\(look)")
			desk.look = nil; desk.fixture.users = (501, 501)
		}
		XCTAssertEqual(desk.channel.exited(), 0)
	}
}
#endif
