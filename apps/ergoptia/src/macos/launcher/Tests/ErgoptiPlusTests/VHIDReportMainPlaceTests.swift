// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainPlaceTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Place Tests
// DESCRIPTION:
// The private folder and socket the launcher makes for its helper: how they are
// made, what refuses them, and that ending the meeting removes exactly them or
// says that something is still owed.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainPlaceTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private typealias Channel = VHIDReportMainDesk.Channel
	private var desk: VHIDReportMainDesk!
	private var before: Set<Int32> = []

	override func setUpWithError() throws { before = openDescriptors(); desk = try Desk(); try desk.meet() }
	override func tearDownWithError() throws { try end() }
	private func end() throws { try desk?.remove(); desk = nil; VHIDReportFixture.close(since: before) }
	private func renew() throws { try end(); desk = try Desk(); try desk.meet() }
	/// A meeting place asked for while the folder of all of them is in this state.
	private func refusedPlace(_ name: String, line: UInt = #line) throws -> Channel {
		let made = try desk.another()
		XCTAssertTrue(made.failed(), name, line: line)
		XCTAssertFalse(made.current(), name, line: line)
		XCTAssertFalse(made.accept(expected: desk.expectation), name, line: line)
		return made
	}

	// ===============================
	// ===== How a place is made =====
	// ===============================

	func testAPlaceIsMadeForItsUserAlone() throws {
		let places = try desk.places(), other = try desk.another()
		XCTAssertFalse(other.failed()); XCTAssertTrue(other.current())
		XCTAssertEqual(try desk.places().count, places.count + 1)
		var folder = stat(), socket = stat()
		XCTAssertEqual(Darwin.lstat(URL(fileURLWithPath: other.path).deletingLastPathComponent().path, &folder), 0)
		XCTAssertEqual(Darwin.lstat(other.path, &socket), 0)
		XCTAssertEqual(folder.st_mode & 0o7777, 0o700); XCTAssertEqual(socket.st_mode & 0o7777, 0o600)
		XCTAssertFalse(other.retired())
		XCTAssertTrue(other.retire()); XCTAssertTrue(other.retired()); XCTAssertTrue(other.retire())
		XCTAssertFalse(other.current())
		XCTAssertEqual(try desk.places(), places)
	}

	func testNoPlaceIsMadeOnTheMainThreadOrForALostLauncher() throws {
		let places = try desk.places(), files = steadyOpenFileCount()
		XCTAssertTrue(Channel.acquire(from: desk.issuer).failed())
		desk.fixture.users = (0, 0)
		XCTAssertTrue(try desk.another().failed())
		XCTAssertEqual(try desk.places(), places)
		XCTAssertEqual(openFileCount(), files)
		desk.fixture.users = (501, 501)
	}

	/// The launcher is looked at once more when its place is ready.
	func testALauncherLostWhileThePlaceIsMadeHasNone() throws {
		var made: Channel?
		let looks = desk.looks { made = try? desk.another() }
		XCTAssertEqual(made?.retire(), true)
		desk.look = Desk.at(looks) { [desk] in desk!.fixture.users = (0, 0) }
		let lost = try desk.another()
		desk.fixture.users = (501, 501)
		XCTAssertTrue(lost.failed())
		XCTAssertFalse(lost.current(), "it is not made good afterwards")
		XCTAssertTrue(lost.retire())
	}

	func testAFolderThatTakesNoPlaceIsARefusal() throws {
		let root = desk.fixture.root.path, aside = root + "-aside"
		XCTAssertEqual(Darwin.rename(root, aside), 0)
		let absent = Result { try refusedPlace("absent") }
		XCTAssertEqual(Darwin.rename(aside, root), 0)
		XCTAssertTrue(try absent.get().retire(), "nothing was made")
		XCTAssertEqual(Darwin.chmod(root, 0o500), 0)
		let closed = Result { try refusedPlace("closed") }
		XCTAssertEqual(Darwin.chmod(root, 0o700), 0)
		XCTAssertTrue(try closed.get().retire(), "nothing was made")
	}

	/// The system may give a new folder fewer rights than were asked: its socket is not even opened.
	func testAFolderWithOtherRightsHasNoSocket() throws {
		let files = steadyOpenFileCount(), previous = umask(0o100)
		let made = Result { try refusedPlace("rights") }
		umask(previous)
		_ = try made.get()
		XCTAssertEqual(openFileCount(), files + 2, "the two folders, and nothing else")
	}

	/// Numbers for new files run out one step later each time: a place that is not refused is a whole one.
	func testAPlaceWithoutAllItsFilesIsRefused() throws {
		var whole = 0
		for spare in 0...7 {
			let made = try offMainThread { [desk] in Desk.sparing(spare) { Channel.acquire(from: desk!.issuer) } }
			if !made.failed() {
				whole += 1
				let waiting = try VHIDReportEnd.connect(made.path)
				XCTAssertTrue(made.accept(expected: desk.expectation) || !made.failed(), "\(spare)")
				waiting.close()
			}
			XCTAssertEqual(made.current(), !made.failed(), "\(spare)")
		}
		XCTAssertGreaterThan(whole, 0); XCTAssertLessThan(whole, 8)
	}

	/// The path of the place may not fit in the address of a socket, or in any path at all.
	func testAPlaceWhosePathIsTooLongIsRefused() throws {
		for length in [120, Int(PATH_MAX) - 20] {
			let fixture = desk.fixture, long = try Desk()
			var deep = fixture.root.path
			while deep.utf8.count < length { deep += "/" + String(repeating: "d", count: min(200, max(1, length - deep.utf8.count - 1))) }
			try FileManager.default.createDirectory(atPath: deep, withIntermediateDirectories: true)
			long.fixture.system.report.meetings = deep
			try long.begin()
			XCTAssertEqual(long.fixture.scripts, [], "\(length)")
			let place = try XCTUnwrap(long.channel)
			XCTAssertTrue(place.failed(), "\(length)")
			XCTAssertFalse(place.current(), "\(length)")
			// The folder that was made there has a path too long to be named whole.
			let held = Darwin.open(deep, O_RDONLY | O_DIRECTORY)
			for left in try FileManager.default.contentsOfDirectory(atPath: deep) { XCTAssertEqual(Darwin.unlinkat(held, left, AT_REMOVEDIR), 0) }
			Darwin.close(held)
			try long.remove()
		}
	}

	/// One helper is expected: the queue at the door is as short as this system can make it.
	func testTheQueueAtTheDoorIsForOne() throws {
		func queue(_ path: String) throws -> Int {
			var waiting: [VHIDReportEnd] = []
			for _ in 0..<16 {
				let end = VHIDReportEnd(Darwin.socket(AF_UNIX, SOCK_STREAM, 0))
				XCTAssertEqual(fcntl(end.descriptor, F_SETFL, O_NONBLOCK), 0)
				var address = VHIDReportEnd.address(path)
				let status = withUnsafePointer(to: &address) {
					$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(end.descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
				}
				if status != 0 { break }
				waiting.append(end)
			}
			return waiting.count
		}
		let one = try VHIDReportEnd.listen(desk.fixture.root.path + "/one.sock")
		defer { one.close() }
		XCTAssertEqual(try queue(desk.channel.path), try queue(desk.fixture.root.path + "/one.sock"))
	}

	/// The system may give the number of the standard input, when it is free, to the first folder.
	func testAPlaceHeldUnderTheNumberZeroIsWhole() throws {
		try Desk.withInputFree {
			Darwin.close(STDIN_FILENO)
			let made = try desk.another()
			XCTAssertEqual(try Desk.number(made, "parent"), STDIN_FILENO)
			XCTAssertTrue(made.current())
			XCTAssertTrue(made.retire())
		}
	}

	// ==========================================
	// ===== What the place is worth later =====
	// ==========================================

	func testAPlaceIsCurrentOnlyWhileEverythingIs() throws {
		XCTAssertTrue(desk.channel.current())
		desk.fixture.users = (0, 0)
		XCTAssertFalse(desk.channel.current()); XCTAssertFalse(desk.expectation.belongs(to: desk.channel))
		desk.fixture.users = (501, 501)
		XCTAssertTrue(desk.channel.current())
		XCTAssertEqual(Darwin.chmod(desk.place, 0o711), 0)
		XCTAssertFalse(desk.channel.current())
		XCTAssertEqual(Darwin.chmod(desk.place, 0o700), 0)
		XCTAssertTrue(desk.channel.current())
		XCTAssertEqual(Darwin.chmod(desk.channel.path, 0o666), 0)
		XCTAssertFalse(desk.channel.current())
		XCTAssertEqual(Darwin.chmod(desk.channel.path, 0o600), 0)
		XCTAssertTrue(desk.channel.current())
		let (reader, _) = Desk.pipe()
		Desk.replace(try desk.number("directory"), by: reader)
		XCTAssertFalse(desk.channel.current())
	}

	func testAWithdrawnPlaceIsNotCurrent() throws {
		XCTAssertFalse(desk.channel.withdraw(), "nobody is there to be told")
		XCTAssertFalse(desk.channel.current())
		XCTAssertFalse(desk.channel.failed())
	}

	// ==========================
	// ===== How it ends =====
	// ==========================

	func testAPlaceWithALivingHelperStays() throws {
		let end = try desk.enter(), path = desk.channel.path
		XCTAssertFalse(desk.channel.retire())
		XCTAssertFalse(desk.channel.retired())
		XCTAssertTrue(desk.channel.current()); XCTAssertTrue(desk.exists(path))
		XCTAssertTrue(desk.channel.sendRequest(), "it can still be spoken to")
		XCTAssertEqual(end.receive(64).count, 64)
		// The shell that waited for it has returned: nobody is met any more.
		XCTAssertTrue(desk.channel.retire(shellReturned: true))
		XCTAssertTrue(desk.channel.retired())
		XCTAssertTrue(desk.channel.retire(), "ended once and for all")
		XCTAssertFalse(desk.exists(path)); XCTAssertEqual(try desk.places(), [])
		XCTAssertEqual(end.receive(1), Data(), "the connection is closed")
	}

	func testAPlaceWhoseHelperEndedIsRemoved() throws {
		_ = try desk.enter()
		desk.fixture.child.end(0)
		XCTAssertTrue(desk.channel.retire())
		XCTAssertEqual(try desk.places(), [])
	}

	/// A file of the meeting that cannot be closed is a debt: the place stays and nobody meets there again.
	func testAFileThatCannotBeClosedKeepsThePlace() throws {
		let path = desk.channel.path, (reader, _) = Desk.pipe()
		Desk.replace(try desk.number("listener"), by: reader)
		for _ in 0..<2 {
			XCTAssertFalse(desk.channel.retire())
			XCTAssertTrue(desk.channel.failed())
			XCTAssertFalse(desk.channel.retired())
			XCTAssertTrue(desk.exists(path))
		}
	}

	/// Its socket is gone and its folder was not empty; then the folder itself is no longer held.
	func testAFolderNoLongerHeldIsNotRemoved() throws {
		for name in ["directory", "parent"] {
			let extra = desk.place + "/extra", place = desk.place, (reader, _) = Desk.pipe()
			XCTAssertTrue(FileManager.default.createFile(atPath: extra, contents: nil))
			XCTAssertFalse(desk.channel.retire())
			XCTAssertFalse(desk.exists(desk.channel.path))
			XCTAssertEqual(Darwin.unlink(extra), 0)
			Desk.replace(try desk.number(name), by: reader)
			XCTAssertFalse(desk.channel.retire(), name)
			XCTAssertFalse(desk.channel.retired(), name)
			XCTAssertTrue(desk.exists(place), name)
			try renew()
		}
	}

	func testASocketWhoseFolderIsNoLongerHeldIsNotRemoved() throws {
		let (reader, _) = Desk.pipe(), path = desk.channel.path
		Desk.replace(try desk.number("directory"), by: reader)
		XCTAssertFalse(desk.channel.retire())
		XCTAssertFalse(desk.channel.retired())
		XCTAssertTrue(desk.exists(path))
	}

	/// No place was made, and the folder of all of them can no longer be closed: that is still owed.
	func testAFolderOfAllPlacesThatCannotBeClosedIsOwed() throws {
		XCTAssertEqual(Darwin.chmod(desk.fixture.root.path, 0o500), 0)
		let made = Result { try refusedPlace("closed") }
		XCTAssertEqual(Darwin.chmod(desk.fixture.root.path, 0o700), 0)
		let refused = try made.get(), (reader, _) = Desk.pipe()
		Desk.replace(try Desk.number(refused, "parent"), by: reader)
		XCTAssertFalse(refused.retire())
		XCTAssertFalse(refused.retired())
	}

	// ==================================
	// ===== Who keeps it, and when =====
	// ==================================

	func testAPlaceIsKeptUntilItEnds() throws {
		weak var first: Channel?
		weak var second: Channel?
		do { first = Channel.acquire(from: desk.issuer); second = Channel.acquire(from: desk.issuer) }
		XCTAssertNotNil(first); XCTAssertNotNil(second)
		do { XCTAssertEqual(second?.retire(), true) }
		XCTAssertNil(second, "let go once it has ended")
		XCTAssertNotNil(first, "the other one is still owed")
		do { XCTAssertEqual(first?.retire(), true) }
		XCTAssertNil(first)
	}

	/// Places made and ended by several threads at once are all kept, then all let go.
	func testPlacesOfSeveralThreadsAreAllCounted() throws {
		desk.fixture.users = (0, 0)
		let result = Desk.crowd(make: { [desk] in Channel.acquire(from: desk!.issuer) }, end: { $0.retire() })
		XCTAssertEqual(result.lost, 0); XCTAssertEqual(result.refused, 0); XCTAssertEqual(result.kept, 0)
		desk.fixture.users = (501, 501)
	}

	/// While one thread is in the middle of a look, every other one waits: none of them sees half of a change.
	func testOneThreadAtATimeUsesThePlace() throws {
		let end = try desk.enter()
		let entered = DispatchSemaphore(value: 0), leave = DispatchSemaphore(value: 0)
		var holder: Thread?
		desk.look = { if Thread.current === holder { holder = nil; entered.signal(); leave.wait() } }
		let looked = DispatchSemaphore(value: 0), channel = desk.channel!, expectation = desk.expectation!
		let thread = Thread { _ = channel.current(); looked.signal() }
		holder = thread
		thread.start()
		entered.wait()
		let uses: [(String, () -> Void)] = [
			("current", { _ = channel.current() }), ("accept", { _ = channel.accept(expected: expectation) }), ("send", { _ = channel.sendRequest() }),
			("withdraw", { _ = channel.withdraw() }), ("receive", { _ = channel.receive() }), ("exited", { _ = channel.exited() }),
			("accepted", { _ = channel.hasAcceptedPeer() }), ("failed", { _ = channel.failed() }), ("retire", { _ = channel.retire() }), ("retired", { _ = channel.retired() }),
		]
		let lock = NSLock(), all = DispatchGroup()
		var answered: [String] = []
		for (name, use) in uses {
			all.enter()
			Thread.detachNewThread { use(); lock.withLock { answered.append(name) }; all.leave() }
		}
		usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
		XCTAssertEqual(lock.withLock { answered }, [])
		leave.signal()
		looked.wait()
		XCTAssertEqual(all.wait(timeout: .now() + 10), .success)
		XCTAssertEqual(lock.withLock { answered.sorted() }, uses.map(\.0).sorted())
		end.close()
	}
}
#endif
