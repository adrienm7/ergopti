// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainAcceptTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Accept Tests
// DESCRIPTION:
// Who is let in at the launcher's meeting place: one helper of the administrator,
// known before and after it is held. A look that finds something changed lets
// nobody in, asks nothing more, and says that the meeting is over.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainAcceptTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private var desk: VHIDReportMainDesk!
	private var before: Set<Int32> = []

	override func setUpWithError() throws { before = openDescriptors(); desk = try Desk(); try desk.meet() }
	override func tearDownWithError() throws { try end() }
	private func end() throws { try desk?.remove(); desk = nil; VHIDReportFixture.close(since: before) }
	private func renew() throws { try end(); desk = try Desk(); try desk.meet() }
	private func accept() -> Bool { desk.channel.accept(expected: desk.expectation) }

	func testNobodyAtTheDoorIsNoRefusal() throws {
		for _ in 0..<2 {
			XCTAssertFalse(accept())
			XCTAssertFalse(desk.channel.failed())
			XCTAssertFalse(desk.channel.hasAcceptedPeer())
		}
		XCTAssertTrue(desk.channel.current())
		_ = try desk.enter()
		XCTAssertTrue(desk.channel.hasAcceptedPeer())
		XCTAssertFalse(desk.channel.failed())
	}

	/// The wait at the door may be cut by a signal: that is no refusal either.
	func testAnInterruptedWaitIsNoRefusal() throws {
		// A door that waits, so that the signal comes during the wait.
		XCTAssertEqual(fcntl(try desk.number("listener"), F_SETFL, 0), 0)
		XCTAssertFalse(try Desk.interrupting { [desk] in desk!.channel.accept(expected: desk!.expectation) })
		XCTAssertFalse(desk.channel.failed())
	}

	/// Any other end of the wait is one, for good.
	func testADoorThatCannotOpenIsARefusal() throws {
		let door = try desk.number("listener")
		if shutdown(door, Int32(SHUT_RDWR)) == 0 {
			// This system closes a door that nobody is connected to: its wait ends with an error.
			XCTAssertEqual(fcntl(door, F_SETFL, 0), 0)
			XCTAssertFalse(accept())
		} else {
			// Another one does not: there, no number is left for who comes in.
			_ = try VHIDReportEnd.connect(desk.channel.path)
			XCTAssertFalse(Desk.sparing(0) { accept() })
		}
		XCTAssertTrue(desk.channel.failed())
		XCTAssertFalse(desk.channel.current())
	}

	/// What is wrong before the door opens leaves the helper outside, and is not yet a refusal.
	func testWhatIsWrongBeforehandLetsNobodyIn() throws {
		let changes: [(String, () throws -> Void)] = [
			("rights", { XCTAssertEqual(Darwin.chmod(self.desk.place, 0o755), 0) }), ("launcher", { self.desk.fixture.users = (0, 0) }),
			("publisher", { self.desk.fixture.publisherUsers = (502, 502) }),
		]
		for (name, change) in changes {
			let waiting = try VHIDReportEnd.connect(desk.channel.path)
			try change()
			let files = steadyOpenFileCount()
			XCTAssertFalse(accept(), name)
			XCTAssertEqual(openFileCount(), files, name)
			XCTAssertFalse(desk.channel.failed(), name)
			waiting.close()
			try renew()
		}
	}

	func testAnotherDoorUnderTheSameNumberIsNotOpened() throws {
		let path = desk.fixture.root.path + "/other.sock"
		let other = try VHIDReportEnd.listen(path)
		XCTAssertEqual(fcntl(other.descriptor, F_SETFL, O_NONBLOCK), 0)
		let waiting = try VHIDReportEnd.connect(path)
		Desk.replace(try desk.number("listener"), by: other.descriptor)
		XCTAssertFalse(accept())
		XCTAssertFalse(desk.channel.failed())
		let accepted = Darwin.accept(other.descriptor, nil, nil)
		XCTAssertGreaterThanOrEqual(accepted, 0, "who waits there is still there")
		waiting.close()
	}

	/// The helper is expected at one meeting place, not at every one of the same request.
	func testTheHelperOfAnotherMeetingIsNotLetIn() throws {
		let other = try desk.another()
		XCTAssertTrue(other.current())
		let waiting = try VHIDReportEnd.connect(other.path), files = steadyOpenFileCount()
		XCTAssertFalse(desk.expectation.belongs(to: other))
		XCTAssertFalse(desk.expectation.matches(desk.fixture.helperCode, channel: other))
		XCTAssertFalse(other.accept(expected: desk.expectation))
		XCTAssertEqual(openFileCount(), files)
		waiting.close()
		XCTAssertTrue(desk.expectation.belongs(to: desk.channel))
		XCTAssertTrue(desk.expectation.matches(desk.fixture.helperCode, channel: desk.channel))
		XCTAssertTrue(other.retire())
	}

	func testASecondHelperIsNotLetIn() throws {
		let first = try desk.enter()
		let second = try VHIDReportEnd.connect(desk.channel.path), files = steadyOpenFileCount()
		XCTAssertFalse(accept())
		XCTAssertEqual(openFileCount(), files)
		XCTAssertFalse(desk.channel.failed())
		XCTAssertTrue(desk.channel.sendRequest())
		XCTAssertEqual(first.receive(64).count, 64)
		XCTAssertEqual(second.receive(1, within: 50), Data())
	}

	/// Changed between the last look and the door: the meeting is over, even if everything is put back.
	func testAChangeWhileTheDoorOpensEndsTheMeeting() throws {
		let changes: [(String, () throws -> Void)] = [
			("rights", { XCTAssertEqual(Darwin.chmod(self.desk.place, 0o755), 0) }),
			("door", {
				let other = try VHIDReportEnd.listen(self.desk.fixture.root.path + "/other.sock")
				XCTAssertEqual(fcntl(other.descriptor, F_SETFL, O_NONBLOCK), 0)
				self.desk.replace("listener", by: other.descriptor)
			}),
		]
		for (index, change) in changes.enumerated() {
			let last = desk.looks { XCTAssertFalse(accept()) }
			XCTAssertGreaterThan(last, 0)
			desk.look = Desk.at(last) { do { try change.1() } catch { XCTFail("\(error)") } }
			XCTAssertFalse(accept(), change.0)
			XCTAssertTrue(desk.channel.failed(), change.0)
			guard index == 0 else { continue }
			desk.look = nil
			XCTAssertEqual(Darwin.chmod(desk.place, 0o700), 0)
			let waiting = try VHIDReportEnd.connect(desk.channel.path), files = steadyOpenFileCount()
			XCTAssertFalse(accept())
			XCTAssertEqual(openFileCount(), files, "nobody is let in any more")
			waiting.close()
			try renew()
		}
	}

	/// The system may give the number of the standard input, when it is free, to who comes in.
	func testAHelperHeldUnderTheNumberZeroIsHeard() throws {
		let waiting = try VHIDReportEnd.connect(desk.channel.path)
		try Desk.withInputFree {
			Darwin.close(STDIN_FILENO)
			XCTAssertTrue(accept())
			XCTAssertEqual(try desk.number("stream"), STDIN_FILENO)
			XCTAssertTrue(desk.channel.sendRequest())
			XCTAssertEqual(waiting.receive(64).count, 64)
		}
	}

	func testAHelperWhoseEndIsWatchedUnderTheNumberZeroIsHeard() throws {
		let waiting = try VHIDReportEnd.connect(desk.channel.path)
		try Desk.withInputFree {
			// The second question about the other end comes just before its watch is opened.
			desk.peered = Desk.at(2) { Darwin.close(STDIN_FILENO) }
			XCTAssertTrue(accept())
			XCTAssertEqual(try desk.number("monitor"), STDIN_FILENO)
			desk.fixture.child.end(4)
			XCTAssertEqual(desk.channel.exited(), 4 << 8)
		}
		waiting.close()
	}

	/// Somebody who is not the administrator is not even looked up.
	func testAStrangerIsNotLookedUp() throws {
		for (name, change) in [("another user", { var found = $0; found.uid += 1; return found }), ("nobody", { _ in nil })]
			as [(String, (ergopti_vhd_report_peer_identity) -> ergopti_vhd_report_peer_identity?)] {
			desk.change = change
			let asked = desk.guests, waiting = try VHIDReportEnd.connect(desk.channel.path)
			XCTAssertFalse(accept(), name)
			XCTAssertEqual(desk.guests, asked, name)
			XCTAssertTrue(desk.channel.failed(), name)
			XCTAssertFalse(desk.channel.hasAcceptedPeer(), name)
			waiting.close()
			try renew()
		}
	}

	/// Who came is asked again before its end is watched, then once more: another process at either moment is refused.
	func testAnotherProcessAfterTheFirstQuestionIsRefused() throws {
		let changes: [(String, (inout ergopti_vhd_report_peer_identity) -> Void)] = [
			("process", { $0.pid += 1 }), ("user", { $0.uid += 1 }), ("birth", { $0.start_seconds += 1 }), ("exact birth", { $0.start_microseconds += 1 }),
		]
		for (name, change) in changes {
			for question in [2, 3] {
				var asked = 0
				desk.change = { var found = $0; asked += 1; if asked == question { change(&found) }; return found }
				let waiting = try VHIDReportEnd.connect(desk.channel.path)
				XCTAssertFalse(accept(), "\(name) \(question)")
				XCTAssertTrue(desk.channel.failed(), "\(name) \(question)")
				XCTAssertEqual(desk.channel.hasAcceptedPeer(), question == 3, "\(name) \(question)")
				XCTAssertFalse(desk.channel.sendRequest(), "\(name) \(question)")
				waiting.close()
				try renew()
			}
		}
	}

	/// The connection itself is looked at after the last question about who is there.
	func testAnotherConnectionUnderTheSameNumberIsRefused() throws {
		for question in [2, 3] {
			let (mine, other) = Desk.pair(), waiting = try VHIDReportEnd.connect(desk.channel.path)
			desk.peered = Desk.at(question) { [desk] in desk!.replace("stream", by: mine.descriptor) }
			XCTAssertFalse(accept(), "\(question)")
			XCTAssertTrue(desk.channel.failed(), "\(question)")
			XCTAssertEqual(desk.channel.hasAcceptedPeer(), question == 3, "\(question)")
			waiting.close(); other.close()
			try renew()
		}
	}

	/// Nothing is asked about the helper's program once the launcher is no longer itself.
	func testALostLauncherAsksNothingAboutTheHelper() throws {
		let steps = desk.looks { XCTAssertTrue(desk.expectation.matches(desk.fixture.helperCode, channel: desk.channel)) }
		for step in 1...steps {
			desk.look = Desk.at(step) { [desk] in desk!.fixture.users = (0, 0) }
			let asked = desk.codes
			XCTAssertFalse(desk.expectation.matches(desk.fixture.helperCode, channel: desk.channel), "\(step) of \(steps)")
			if step < steps { XCTAssertEqual(desk.codes, asked, "\(step) of \(steps)") }
			desk.fixture.users = (501, 501)
		}
	}
}
#endif
