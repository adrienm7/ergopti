// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportChannelSystemEntryTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Channel System Entry Tests
// DESCRIPTION:
// The helper enters the meeting place while the system answers otherwise at one
// call: the place or the connection is another one just before, during or just after
// the connection is made. Nobody is spoken to then, and nobody is met.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportChannelSystemEntryTests: XCTestCase {
	private typealias Bench = VHIDReportStageBench
	private typealias System = VHIDReportStageSystem
	private typealias Root = OwnedVirtualHIDDaemonReportRequestChannel.Root
	private static let makesSocket = SystemCall(number: 41)

	/// The helper's entry, with a hand on its connection and on what it is then told.
	private final class Entry {
		let bench: Bench, system: System, folder: String
		/// The number of the connection, once it is made.
		var number: Int32 = -1
		var connects = 0, polls = 0, answers = 0, clocks = 0, peers = 0
		/// Called at each connection, wait, answer about it, look at the time and look at the other side.
		var atConnect = {}, atPoll = {}, atAnswer = {}, atClock = { (_: Int) in }, atPeer = {}
		/// What the system says of the connection once it was tried, and what it says later; the last is said again.
		var says: Int32 = 0, later: [Int32] = [0]
		var refusesToAnswer = false, answerSize: UInt32 = 4
		var protocols: [Int] = [], waits: [[Int]] = []
		private var restore: () -> Void = {}

		init(_ bench: Bench, _ system: System) throws {
			(self.bench, self.system) = (bench, system)
			try bench.fixture.openMeeting()
			folder = URL(fileURLWithPath: bench.fixture.route).deletingLastPathComponent().path
			let clock = bench.fixture.system.clock, peer = bench.fixture.system.peer
			bench.fixture.system.clock = { [unowned self] in clocks += 1; atClock(clocks); return clock() }
			bench.fixture.system.peer = { [unowned self] in peers += 1; atPeer(); return peer($0) }
			system.other = { [unowned self] call, arguments in answer(call, arguments) }
		}
		private func answer(_ call: SystemCall, _ arguments: [Int]) -> SystemCall.Answer {
			if call == VHIDReportChannelSystemEntryTests.makesSocket {
				protocols.append(arguments[2])
				number = Darwin.socket(Int32(arguments[0]), Int32(arguments[1]), Int32(arguments[2]))
				return .gives(Int(number))
			}
			guard number >= 0 else { return .usual }
			if call == .connect && arguments[0] == Int(number) {
				connects += 1
				let status = Darwin.connect(number, UnsafePointer(bitPattern: arguments[1])!, socklen_t(arguments[2])), error = errno
				atConnect()
				return says != 0 ? .fails(says) : status == 0 ? .gives(0) : .fails(error)
			}
			if call == .poll { polls += 1; waits.append([arguments[1], arguments[2]]); atPoll(); return .usual }
			if call == .getsockopt && arguments[0] == Int(number) && arguments[2] == Int(SO_ERROR) {
				answers += 1
				atAnswer()
				if refusesToAnswer && answers == 1 { return .fails(EIO) }
				UnsafeMutablePointer<Int32>(bitPattern: arguments[3])?.pointee = later[min(answers, later.count) - 1]
				UnsafeMutablePointer<UInt32>(bitPattern: arguments[4])?.pointee = answerSize
				return .gives(0)
			}
			return .usual
		}
		/// The place has another name until it is given back.
		func losePlace() {
			let away = bench.fixture.root.path + "/away", folder = folder
			XCTAssertEqual(Darwin.rename(folder, away), 0)
			restore = { XCTAssertEqual(Darwin.rename(away, folder), 0) }
		}
		/// The number of the connection is another file's until it is given back.
		func loseConnection() {
			let own = System.inode(number)
			system.look = { name, value in if name.isEmpty && value.st_ino == own { value.st_ino += 1 } }
			restore = { [system] in system.look = nil }
		}
		func giveBack() { restore(); restore = {} }
		/// Whether somebody is met.
		func enter() throws -> Bool {
			let root = try offMainThread { [system = bench.fixture.system] in Root.acquire(in: system) }
			giveBack()
			system.usual()
			return root.current()
		}
	}
	private func enter(_ name: String, _ prepare: @escaping (Entry) -> Void, _ check: @escaping (AdministratorRoom, Entry, Bool) -> Void) throws {
		try System.run(also: System.connection) { room, system in
			try Bench.with { bench in
				let entry = try Entry(bench, system)
				prepare(entry)
				check(room, entry, try entry.enter())
			}
		}
	}

	func testTheConnectionIsAPlainLocalOne() throws {
		try enter("plain", { _ in }) { room, entry, met in
			room.check(met, "met")
			room.equal(entry.protocols, [0], "no protocol of its own")
			room.equal([entry.connects, entry.polls, entry.answers], [1, 0, 0], "nothing to wait for")
		}
	}

	func testAPlaceWhoseSocketIsSomebodyElsesIsNotTheMeeting() throws {
		let marks: [(String, (inout stat) -> Void)] = [
			("its owner", { $0.st_uid += 1 }), ("its kind", { $0.st_mode ^= mode_t(S_IFSOCK) ^ mode_t(S_IFREG) }), ("its rights", { $0.st_mode |= 0o020 }),
		]
		for (name, change) in marks {
			try enter(name, { entry in entry.system.look = { if $0 == "channel.sock" { change(&$1) } } }) { room, entry, met in
				room.check(!met, name)
				room.equal(entry.connects, 0, "\(name): nobody is spoken to")
			}
		}
	}

	/// The place or the connection is lost once it was made ready, just before anybody is spoken to.
	func testWhatIsLostBeforeTheConnectionIsNotConnected() throws {
		for part in ["the place", "the connection"] {
			try enter(part, { entry in
				var ready = false
				entry.system.control = { number, command, _ in
					if command == F_SETFL && number == entry.number { ready = true; if part == "the place" { entry.losePlace() } }
					return .usual
				}
				if part == "the connection" {
					// The place is looked at first, then the connection.
					entry.system.look = { name, _ in if ready && name == "channel.sock" { ready = false; entry.loseConnection() } }
				}
				entry.atConnect = { entry.giveBack() }
			}) { room, entry, met in
				room.check(!met, part)
				room.equal(entry.connects, 0, "\(part): nobody is spoken to")
				room.equal(entry.protocols, [0], "\(part): the connection was made ready")
			}
		}
	}

	func testWhatIsLostWhileItConnectsIsNotMet() throws {
		for part in ["the place", "the connection"] {
			try enter(part, { entry in
				entry.atConnect = { if part == "the place" { entry.losePlace() } else { entry.loseConnection() } }
				entry.atClock = { _ in entry.giveBack() }
			}) { room, entry, met in
				room.check(!met, part)
				room.equal([entry.connects, entry.clocks, entry.peers], [1, 0, 0], "\(part): nothing more is asked")
			}
		}
	}

	/// The connection is not there yet: it is waited for, and what comes of it is heard.
	func testAConnectionThatComesLaterIsWaitedFor() throws {
		let cases: [(name: String, says: Int32, later: [Int32], met: Bool, answers: Int)] = [
			("in progress", EINPROGRESS, [0], true, 1), ("again", EAGAIN, [0], true, 1), ("still in progress", EINPROGRESS, [EINPROGRESS, EINPROGRESS, 0], true, 3),
			("then refused", EINPROGRESS, [ECONNREFUSED, 0], false, 1),
			("refused after a while", EAGAIN, [EINPROGRESS, EPERM, 0], false, 2), ("refused at once", ECONNREFUSED, [0], false, 0),
		]
		for one in cases {
			try enter(one.name, { $0.says = one.says; $0.later = one.later }) { room, entry, met in
				room.equal(met, one.met, one.name)
				room.equal(entry.answers, one.answers, "\(one.name): answers")
				room.equal(entry.polls, one.answers, "\(one.name): it waits before each")
				for wait in entry.waits {
					room.equal(wait[0], 1, "one number is waited for")
					room.check(wait[1] > 0 && wait[1] <= 20, "the meeting is looked at again soon")
				}
			}
		}
	}

	func testAnAnswerThatIsNoneIsNotAConnection() throws {
		try enter("no answer", { $0.says = EINPROGRESS; $0.refusesToAnswer = true }) { room, entry, met in
			room.check(!met, "no answer")
			room.equal(entry.answers, 1, "asked once")
		}
		try enter("half an answer", { $0.says = EINPROGRESS; $0.answerSize = 2 }) { room, _, met in room.check(!met, "half an answer") }
	}

	/// While it waits, each thing is lost for one moment only and is back at the next one.
	func testWhatIsLostWhileItWaitsIsNotMet() throws {
		let moments: [(String, (Entry, @escaping () -> Void) -> Void, polls: Int, answers: Int)] = [
			("before the wait", { entry, lose in
				entry.atClock = { if $0 == 1 { lose() } }
				entry.atPoll = { entry.giveBack() }
			}, 0, 0),
			("during the wait", { entry, lose in
				entry.atPoll = lose
				entry.atAnswer = { entry.giveBack() }
			}, 1, 0),
		]
		for (moment, plan, polls, answers) in moments {
			for part in ["the place", "the connection"] {
				let name = "\(part), \(moment)"
				try enter(name, { entry in
					entry.says = EINPROGRESS
					plan(entry) { if part == "the place" { entry.losePlace() } else { entry.loseConnection() } }
				}) { room, entry, met in
					room.check(!met, name)
					room.equal([entry.polls, entry.answers, entry.peers], [polls, answers, 0], "\(name): nothing more is asked")
				}
			}
		}
		try enter("the connection, at the answer", { entry in
			entry.says = EINPROGRESS
			entry.atAnswer = { entry.loseConnection() }
			entry.atPeer = { entry.giveBack() }
		}) { room, entry, met in
			room.check(!met, "the connection, at the answer")
			room.equal(entry.peers, 0, "the other side is not looked at")
		}
		try enter("too late", { entry in
			entry.says = EINPROGRESS
			entry.atClock = { if $0 == 2 { entry.bench.fixture.wait(seconds: 3) } }
		}) { room, entry, met in
			room.check(!met, "too late")
			room.equal(entry.polls, 0, "not waited for")
		}
	}

	/// A connection that broke once is not listened to again, even if all looks right afterwards.
	func testAMeetingWhoseWordsBrokeIsOver() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let (root, _, end) = try bench.fixture.meet()
				room.check(root.receiveRequest() == nil && root.current(), "nothing said yet")
				var broken = 0
				system.hear = { _, _, size in
					if size != 64 { return .usual }
					broken += 1
					return .fails(ECONNRESET)
				}
				room.check(root.receiveRequest() == nil, "broken")
				system.usual()
				room.equal(broken, 1, "once")
				room.check(!root.current(), "over")
				end.close()
			}
		}
	}

	/// The system refused to close one of the meeting's own numbers: it is over, so its publisher is not asked again.
	func testAMeetingWhoseEndWasRefusedAsksNothingMore() throws {
		try System.run(also: System.connection) { room, system in
			try Bench.with { bench in
				let (root, _, end) = try bench.fixture.meet()
				var asked = 0, refused = 0
				bench.publisherMoment = { asked += 1 }
				room.check(root.current() && asked > 0, "asked while it is held")
				system.other = { call, arguments in
					guard call == .close, refused == 0 else { return .usual }
					room.check(!bench.publisherFiles.contains(Int32(arguments[0])), "a number of the meeting")
					refused += 1
					return .fails(EIO)
				}
				room.check(root.retire() == nil, "refused")
				system.usual()
				room.equal(refused, 1, "one number stays open")
				asked = 0
				room.check(!root.current(), "over")
				room.equal(asked, 0, "its publisher is not asked")
				end.close()
			}
		}
	}

	/// The first look at a number is wrong, and all that follows is right again.
	func testANumberWrongAtItsFirstLookOnlyIsNotTheMeeting() throws {
		try System.run(also: System.connection) { room, system in
			for isPlace in [true, false] {
				try Bench.with { bench in
					try bench.fixture.openMeeting()
					let folder = URL(fileURLWithPath: bench.fixture.route).deletingLastPathComponent().path, own = Bench.state(folder).st_ino
					let root = try offMainThread { [system = bench.fixture.system] in Root.acquire(in: system) }
					room.check(root.current(), "met")
					let peer = bench.fixture.peer
					bench.fixture.peer = { system.usual(); return peer($0) }
					var passed = false
					bench.publisherMoment = {
						bench.publisherMoment = nil
						system.look = { name, value in
							if !name.isEmpty { passed = passed || isPlace && value.st_ino == own; return }
							let isIt = isPlace ? value.st_ino == own : value.st_mode & mode_t(S_IFMT) == mode_t(S_IFSOCK)
							if isIt && !passed { value.st_ino += 1 }
						}
					}
					room.check(!root.current(), isPlace ? "the place" : "the connection")
					system.usual()
				}
			}
		}
	}

	/// The place is another folder for the first look only; the last one finds it again.
	func testAPlaceLostForOneLookIsNotTheMeeting() throws {
		try System.run(also: System.connection) { room, system in
			try Bench.with { bench in
				try bench.fixture.openMeeting()
				let folder = URL(fileURLWithPath: bench.fixture.route).deletingLastPathComponent().path, own = Bench.state(folder).st_ino
				let root = try offMainThread { [system = bench.fixture.system] in Root.acquire(in: system) }
				room.check(root.current(), "met")
				var looks = 0
				bench.publisherMoment = {
					bench.publisherMoment = nil
					system.look = { name, value in if name.isEmpty && value.st_ino == own { looks += 1; if looks == 1 { value.st_ino += 1 } } }
				}
				room.check(!root.current(), "another folder")
				system.usual()
				room.equal(looks, 1, "one look is enough")
				room.check(!root.current(), "for good")
			}
		}
	}
}
#endif
