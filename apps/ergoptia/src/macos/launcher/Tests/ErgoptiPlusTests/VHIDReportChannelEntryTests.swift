// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportChannelEntryTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Channel Entry Tests
// DESCRIPTION:
// How the administrator's helper enters the place its launcher named: which folder
// and which file it opens at all, whom it speaks to, and what a look that failed
// for one moment does to the whole meeting.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportChannelEntryTests: XCTestCase {
	private typealias Bench = VHIDReportStageBench
	private typealias Root = OwnedVirtualHIDDaemonReportRequestChannel.Root

	private func enter(_ bench: Bench) throws -> Root { try offMainThread { [system = bench.fixture.system] in Root.acquire(in: system) } }
	private func folder(_ bench: Bench) -> String { URL(fileURLWithPath: bench.fixture.route).deletingLastPathComponent().path }
	private func kind(_ number: Int32) -> mode_t { var value = stat(); return fstat(number, &value) == 0 ? value.st_mode & mode_t(S_IFMT) : 0 }

	func testAPlaceThatIsNotAMeetingIsLeftAlone() throws {
		let cases: [(name: String, opens: [mode_t], change: (Bench) throws -> Void)] = [
			("another name", [], { bench in
				let other = bench.fixture.root.path + "/other"
				XCTAssertEqual(Darwin.rename(self.folder(bench), other), 0)
				bench.fixture.system.route = { other + "/channel.sock" }
			}),
			("no folder", [], { bench in XCTAssertEqual(Darwin.rename(self.folder(bench), bench.fixture.root.path + "/other"), 0) }),
			("a plain file", [mode_t(S_IFDIR)], { bench in
				XCTAssertEqual(Darwin.unlink(bench.fixture.route), 0)
				try bench.fixture.write("", to: URL(fileURLWithPath: bench.fixture.route), mode: 0o600)
			}),
		]
		for (name, opens, change) in cases {
			try Bench.with { bench in
				try bench.fixture.openMeeting()
				try change(bench)
				let files = openDescriptors(), root = try enter(bench)
				XCTAssertFalse(root.current(), name)
				XCTAssertEqual(openDescriptors().subtracting(files).subtracting(bench.publisherFiles).map(kind), opens, name)
				XCTAssertNotNil(root.retire(), "\(name): nothing is owed")
				XCTAssertEqual(openDescriptors(), files, name)
			}
		}
	}

	func testAPublisherWrongAtFirstIsRefusedForGood() throws {
		try Bench.with { bench in
			try bench.fixture.openMeeting()
			let installer = bench.fixture.system.installer, route = bench.fixture.system.route
			bench.fixture.system.installer = { let found = installer(); bench.fixture.publisherUsers = (502, 502); return found }
			bench.fixture.system.route = { bench.fixture.publisherUsers = (501, 501); return route() }
			XCTAssertFalse(try enter(bench).current())
		}
	}

	func testALauncherThatWasAnotherAtTheEntryIsNeverAccepted() throws {
		try Bench.with { bench in
			try bench.fixture.openMeeting()
			let guest = bench.fixture.system.guest
			bench.fixture.system.guest = { bench.fixture.launcherSigner = Data("another".utf8); return guest($0) }
			let root = try enter(bench)
			bench.fixture.launcherSigner = bench.fixture.signer
			XCTAssertFalse(root.current())
			XCTAssertNil(root.receiveRequest())
		}
	}

	func testAPlaceNumberedZeroIsAPlace() throws {
		let saved = dup(STDIN_FILENO)
		defer { dup2(saved, STDIN_FILENO); Darwin.close(saved) }
		try Bench.with { bench in
			try bench.fixture.openMeeting()
			let route = bench.fixture.system.route
			bench.fixture.system.route = { Darwin.close(STDIN_FILENO); return route() }
			let root = try enter(bench)
			XCTAssertTrue(root.current())
			XCTAssertEqual(kind(STDIN_FILENO), mode_t(S_IFDIR))
			XCTAssertNotNil(root.retire())
			XCTAssertEqual(fcntl(STDIN_FILENO, F_GETFD), -1)
		}
	}

	// ===========================
	// ===== The connection =====
	// ===========================

	/// Counts what is asked while the helper enters, and does something at each question about the time.
	private func watch(_ bench: Bench, at clock: @escaping (Int) -> Void = { _ in }) -> () -> (clock: Int, peer: Int) {
		var asked = (clock: 0, peer: 0)
		let time = bench.fixture.system.clock
		bench.fixture.system.clock = { asked.clock += 1; clock(asked.clock); return time() }
		let native = bench.fixture.system.peer
		bench.fixture.system.peer = { asked.peer += 1; return native($0) }
		return { asked }
	}

	func testAPlaceWhereNobodyWaitsIsNotWaitedFor() throws {
		try Bench.with { bench in
			try bench.fixture.openMeeting()
			bench.fixture.meeting?.close()
			let asked = watch(bench), root = try enter(bench)
			XCTAssertFalse(root.current())
			XCTAssertEqual(asked().clock, 0, "no wait began")
			XCTAssertEqual(asked().peer, 0)
			XCTAssertNotNil(root.retire())
		}
	}

	/// The time only bounds a connection that is not made yet.
	func testAConnectionMadeAtOnceIsNotLate() throws {
		try Bench.with { bench in
			try bench.fixture.openMeeting()
			_ = watch(bench) { if $0 == 2 { bench.fixture.wait(seconds: 3) } }
			let root = try enter(bench)
			XCTAssertTrue(root.current())
			try XCTUnwrap(bench.fixture.meeting).accept().send(bench.fixture.word(1))
			XCTAssertNotNil(root.receiveRequest())
		}
	}

	/// Others already fill the queue of the launcher. One system says so and the helper looks again, the other
	/// refuses at once: nobody is spoken to in either case once the place or the time is lost.
	func testAFullPlaceIsLeftWhenItIsLost() throws {
		var undo: () -> Void = {}
		let away = { (bench: Bench) in
			let folder = self.folder(bench), other = bench.fixture.root.path + "/other"
			XCTAssertEqual(Darwin.rename(folder, other), 0)
			undo = { XCTAssertEqual(Darwin.rename(other, folder), 0) }
		}
		let taken = { (bench: Bench, sockets: Set<Int32>) in
			let own = openDescriptors().subtracting(sockets).subtracting(bench.publisherFiles).filter { self.kind($0) == mode_t(S_IFSOCK) }
			let other = Darwin.socket(AF_UNIX, SOCK_STREAM, 0), kept = own.map { dup($0) }
			for number in own { XCTAssertEqual(dup2(other, number), number) }
			Darwin.close(other)
			undo = { for (number, copy) in zip(own, kept) { XCTAssertEqual(dup2(copy, number), number); Darwin.close(copy) } }
		}
		let cases: [(name: String, asks: Bool, at: (Bench, Set<Int32>, Int) -> Void)] = [
			("nothing is lost", true, { _, _, _ in }),
			("too late", false, { bench, _, time in if time == 2 { bench.fixture.wait(seconds: 3) } }),
			("the place is gone", false, { bench, _, time in if time == 1 { away(bench) } }),
			("the place is gone for a moment", false, { bench, _, time in if time == 1 { away(bench) } else { undo(); undo = {} } }),
			("the place goes later", false, { bench, _, time in if time == 2 { away(bench) } }),
			("the socket is another for a moment", false, { bench, files, time in if time == 1 { taken(bench, files) } else { undo(); undo = {} } }),
			("the socket is another later", false, { bench, files, time in if time == 2 { taken(bench, files) } }),
		]
		for (name, asks, at) in cases {
			undo = {}
			try Bench.with { bench in
				try bench.fixture.openMeeting()
				let others = fill(bench.fixture.route), files = openDescriptors()
				let asked = watch(bench) { at(bench, files, $0) }, root = try enter(bench)
				XCTAssertFalse(root.current(), name)
				XCTAssertEqual(asked().peer > 0, asks && asked().clock > 0, name)
				undo()
				others.forEach { $0.close() }
			}
		}
	}
	/// Connects until no other connection is taken.
	private func fill(_ path: String) -> [VHIDReportEnd] {
		var ends: [VHIDReportEnd] = []
		while ends.count < 16 {
			let end = VHIDReportEnd(Darwin.socket(AF_UNIX, SOCK_STREAM, 0))
			XCTAssertEqual(fcntl(end.descriptor, F_SETFL, O_NONBLOCK), 0)
			var address = VHIDReportEnd.address(path)
			let status = withUnsafePointer(to: &address) {
				$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(end.descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
			}
			guard status == 0 else { return ends }
			ends.append(end)
		}
		XCTFail("the queue never fills")
		return ends
	}

	// ===========================
	// ===== While they meet =====
	// ===========================

	/// Each is lost when the publisher is looked at, and is back when the other process is named.
	func testAMeetingLostForAMomentIsNotTheMeeting() throws {
		var undo: () -> Void = {}
		let cases: [(String, (Bench, Int32) -> Void)] = [
			("the place", { bench, _ in
				let folder = self.folder(bench), other = bench.fixture.root.path + "/other"
				XCTAssertEqual(Darwin.rename(folder, other), 0)
				undo = { XCTAssertEqual(Darwin.rename(other, folder), 0) }
			}),
			("the socket", { _, number in
				let other = Darwin.socket(AF_UNIX, SOCK_STREAM, 0), kept = dup(number)
				XCTAssertEqual(dup2(other, number), number)
				Darwin.close(other)
				undo = { XCTAssertEqual(dup2(kept, number), number); Darwin.close(kept) }
			}),
		]
		for (name, lose) in cases {
			try Bench.with { bench in
				try bench.fixture.openMeeting()
				let files = openDescriptors(), root = try enter(bench)
				XCTAssertTrue(root.current())
				let own = openDescriptors().subtracting(files).subtracting(bench.publisherFiles).filter { self.kind($0) == mode_t(S_IFSOCK) }.sorted()
				let number = try XCTUnwrap(own.first)
				var lost = false
				undo = {}
				bench.publisherMoment = { if !lost { lost = true; lose(bench, number) } }
				bench.fixture.peer = { undo(); undo = {}; return $0 }
				XCTAssertFalse(root.current(), name)
				XCTAssertTrue(lost)
				undo()
			}
		}
	}

	func testTheHeldPlaceIsTheOneThatWasOpened() throws {
		try Bench.with { bench in
			try bench.fixture.openMeeting()
			let root = try enter(bench), undo = bench.swap(folder(bench), for: bench.fixture.root.path)
			XCTAssertFalse(root.current())
			undo()
		}
	}

	/// A launcher that was not itself for one moment is told nothing then; the meeting is not over for that.
	func testAWordNotSaidIsSaidLater() throws {
		try Bench.with { bench in
			let (root, _, end) = try bench.fixture.meet()
			bench.fixture.launcherSigner = Data("another".utf8)
			XCTAssertFalse(root.send(observation: .unavailable(.stopped)))
			bench.fixture.launcherSigner = bench.fixture.signer
			XCTAssertTrue(root.current())
			XCTAssertTrue(root.send(observation: .unavailable(.stopped)))
			XCTAssertEqual(end.receive(64), bench.fixture.frame([1, 1, 2, 0, 0, 0, 0, 0]))
			XCTAssertFalse(root.send(observation: .unavailable(.stopped)), "only once")
		}
	}
}
#endif
