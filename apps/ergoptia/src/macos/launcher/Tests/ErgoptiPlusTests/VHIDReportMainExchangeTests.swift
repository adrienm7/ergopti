// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainExchangeTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Exchange Tests
// DESCRIPTION:
// What the launcher says to the helper it let in, what it hears, and what it knows
// of its end. Once anything changed, not one more byte is sent and no report is
// believed.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainExchangeTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private typealias Fixture = VHIDReportLauncherFixture
	private var desk: VHIDReportMainDesk!, end: VHIDReportEnd!
	private var before: Set<Int32> = []
	private let good: [UInt8] = [1, 1, 1, 1, 0, 1, 0, 1]

	override func setUpWithError() throws { before = openDescriptors(); try begin() }
	override func tearDownWithError() throws { try finish() }
	private func begin() throws { desk = try Desk(); try desk.meet(); end = try desk.enter() }
	private func finish() throws { try desk?.remove(); desk = nil; end = nil; VHIDReportFixture.close(since: before) }
	private func renew() throws { try finish(); try begin() }
	private var channel: Desk.Channel { desk.channel }
	/// The helper's words of its request: it was asked, and answers this.
	private func ask() throws -> Data {
		XCTAssertTrue(channel.sendRequest())
		let request = end.receive(64)
		XCTAssertEqual(request.count, 64)
		return request
	}
	private func assertSilent(_ name: String, line: UInt = #line) { XCTAssertEqual(end.receive(1, within: 30), Data(), name, line: line) }

	/// Every way the helper, its launcher or their meeting may stop being the ones that met.
	private func changes() -> [(name: String, change: () throws -> Void)] {
		func peer(_ change: @escaping (inout ergopti_vhd_report_peer_identity) -> Void) -> () -> Void {
			{ self.desk.change = { var found = $0; change(&found); return found } }
		}
		return [
			("process", peer { $0.pid += 1 }), ("user", peer { $0.uid += 1 }), ("birth", peer { $0.start_seconds += 1 }), ("exact birth", peer { $0.start_microseconds += 1 }),
			("nobody", { self.desk.change = { _ in nil } }), ("rights", { XCTAssertEqual(Darwin.chmod(self.desk.place, 0o755), 0) }), ("launcher", { self.desk.fixture.users = (0, 0) }),
			("signer", { self.desk.fixture.signer = Data("another".utf8) }),
			("place", {
				let aside = self.desk.fixture.root.path + "/aside", place = self.desk.place
				XCTAssertEqual(Darwin.rename(place, aside), 0); XCTAssertEqual(Darwin.mkdir(place, 0o700), 0)
				XCTAssertEqual(link(aside + "/channel.sock", place + "/channel.sock"), 0)
			}),
			("socket", {
				XCTAssertEqual(Darwin.unlink(self.channel.path), 0)
				try Data().write(to: URL(fileURLWithPath: self.channel.path))
			}),
		]
	}

	func testTheReportIsAskedOnce() throws {
		let request = try ask()
		XCTAssertEqual(request[request.startIndex + 9], 1)
		XCTAssertFalse(channel.sendRequest())
		assertSilent("once")
		XCTAssertFalse(channel.failed())
	}

	func testNothingIsSaidOnceSomethingChanged() throws {
		for (name, change) in changes() {
			try change()
			XCTAssertFalse(channel.sendRequest(), name)
			assertSilent(name)
			XCTAssertFalse(channel.failed(), "\(name): nothing was tried")
			XCTAssertFalse(channel.withdraw(), name)
			assertSilent(name)
			try renew()
		}
	}

	/// The launcher is not run by its user at the first question of a step: that step asks the helper for nothing.
	func testAStepThatBeginsBadlySaysNothing() throws {
		for (first, heard) in [(501, 64), (0, 0)] as [(uid_t, Int)] {
			desk.look = { [desk] in desk!.fixture.users = (first, first); desk!.look = { desk!.fixture.users = (501, 501); desk!.look = nil } }
			// The administrator's shell is over, so the meeting ends with this step in both cases.
			XCTAssertEqual(try desk.poll(), "cleanupPending", "\(first)")
			XCTAssertNil(desk.look, "it went on after \(first)")
			XCTAssertEqual(end.receive(64).count, heard, "\(first)")
			try renew()
		}
	}

	func testNothingIsSaidThroughAnotherConnection() throws {
		let (mine, other) = Desk.pair()
		Desk.replace(try desk.number("stream"), by: mine.descriptor)
		XCTAssertFalse(channel.sendRequest())
		XCTAssertFalse(channel.withdraw())
		XCTAssertFalse(channel.failed())
		XCTAssertEqual(other.receive(1, within: 30), Data())
	}

	func testAWithdrawnRequestIsNotAsked() throws {
		XCTAssertTrue(channel.withdraw())
		let word = end.receive(64)
		XCTAssertEqual(word.count, 64)
		XCTAssertEqual(word[word.startIndex + 9], 2)
		XCTAssertFalse(channel.current())
		XCTAssertFalse(channel.sendRequest())
		assertSilent("withdrawn")
		XCTAssertFalse(channel.failed())
	}

	/// The helper left before it heard its request, and the system still names it: the meeting is over.
	func testARequestNobodyHearsEndsTheMeeting() throws {
		desk.keepsPeer = true
		XCTAssertTrue(desk.channel.current())
		end.close()
		XCTAssertFalse(channel.sendRequest())
		XCTAssertTrue(channel.failed())
	}

	// ===========================
	// ===== What is heard =====
	// ===========================

	func testTheReportIsHeardOnceAndKept() throws {
		XCTAssertNil(channel.receive())
		XCTAssertFalse(channel.failed(), "nothing was said yet")
		let request = try ask()
		end.send(Fixture.frame(good, to: request))
		let heard = try XCTUnwrap(channel.receive())
		XCTAssertEqual(heard.result, 1); XCTAssertEqual(heard.fields, [1, 0, 1, 0, 1])
		end.send(Fixture.frame([1, 1, 2, 0, 0, 0, 0, 0], to: request))
		XCTAssertEqual(channel.receive()?.result, 1)
		XCTAssertFalse(channel.failed())
		XCTAssertFalse(channel.withdraw(), "there is nothing to give up any more")
		assertSilent("after the report")
	}

	func testWordsThatAreNoReportEndTheMeeting() throws {
		let request = try ask()
		end.send(Data(repeating: 7, count: 64))
		XCTAssertNil(channel.receive())
		XCTAssertTrue(channel.failed())
		XCTAssertFalse(channel.current())
		end.send(Fixture.frame(good, to: request))
		XCTAssertNil(channel.receive(), "too late")
		// Even when the helper's own end is known by now.
		desk.fixture.child.end(0)
		XCTAssertEqual(channel.exited(), 0)
		XCTAssertNil(channel.receive())
		XCTAssertFalse(channel.withdraw())
		assertSilent("after the end")
	}

	func testWordsThatAreNoReportStopTheRequest() throws {
		end.send(Data(repeating: 7, count: 64))
		XCTAssertNil(channel.receive())
		XCTAssertFalse(channel.sendRequest())
		assertSilent("after the end")
	}

	func testAHelperThatLeavesWithoutAWordEndsTheMeeting() throws {
		end.close()
		desk.fixture.child.end(0)
		XCTAssertEqual(channel.exited(), 0)
		XCTAssertNil(channel.receive())
		XCTAssertTrue(channel.failed())
	}

	/// The report said just before the end is heard after it, when the process is no longer there to be asked.
	func testAReportSaidBeforeTheEndIsHeardAfterIt() throws {
		end.send(Fixture.frame(good, to: try ask()))
		desk.fixture.child.end(0)
		desk.change = { _ in nil }
		XCTAssertEqual(channel.receive()?.result, 1)
	}

	func testAReportIsNotHeardOnceSomethingChanged() throws {
		// The helper lives, or its end is already known: then only the meeting itself still counts.
		for ended in [false, true] {
			for (name, change) in changes() where !ended || ["rights", "launcher", "place", "socket"].contains(name) {
				end.send(Fixture.frame(good, to: try ask()))
				if ended { desk.fixture.child.end(0); XCTAssertEqual(channel.exited(), 0) }
				try change()
				XCTAssertNil(channel.receive(), "\(name) \(ended)")
				XCTAssertFalse(channel.failed(), "\(name) \(ended): it was not read")
				try renew()
			}
		}
	}

	func testAReportIsNotHeardThroughAnotherConnection() throws {
		let request = try ask()
		desk.fixture.child.end(0)
		XCTAssertEqual(channel.exited(), 0)
		let (mine, other) = Desk.pair()
		other.send(Fixture.frame(good, to: request))
		Desk.replace(try desk.number("stream"), by: mine.descriptor)
		XCTAssertNil(channel.receive())
		XCTAssertFalse(channel.failed(), "it was not read")
	}

	// =============================
	// ===== The helper's end =====
	// =============================

	func testTheEndOfTheHelperIsKnownOnceItIsThere() throws {
		XCTAssertNil(channel.exited())
		XCTAssertFalse(channel.failed())
		desk.fixture.child.end(3)
		XCTAssertEqual(channel.exited(), 3 << 8)
		XCTAssertEqual(channel.exited(), 3 << 8)
		XCTAssertEqual(Darwin.chmod(desk.place, 0o755), 0)
		XCTAssertEqual(channel.exited(), 3 << 8, "it stays known")
		XCTAssertFalse(channel.failed())
	}

	func testTheEndIsNotAskedOnceTheMeetingChanged() throws {
		for name in ["rights", "launcher", "place", "socket"] {
			desk.fixture.child.end(0)
			try XCTUnwrap(changes().first { $0.name == name }).change()
			XCTAssertNil(channel.exited(), name)
			XCTAssertFalse(channel.failed(), name)
			try renew()
		}
	}

	/// The watch on the helper's end is another file by now: before the look, or right after it.
	func testAnEndReadFromAnotherFileIsNotBelieved() throws {
		let reader = Desk.pipe().reader
		let last = desk.looks { XCTAssertNil(channel.exited()) }
		XCTAssertGreaterThan(last, 0)
		desk.look = Desk.at(last) { [desk] in desk!.replace("monitor", by: reader) }
		XCTAssertNil(channel.exited())
		XCTAssertTrue(channel.failed())
		try renew()
		Desk.replace(try desk.number("monitor"), by: Desk.pipe().reader)
		XCTAssertNil(channel.exited())
		XCTAssertFalse(channel.failed(), "it was not asked")
	}
}
#endif
