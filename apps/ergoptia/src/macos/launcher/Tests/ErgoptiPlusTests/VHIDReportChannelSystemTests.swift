// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportChannelSystemTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Channel System Tests
// DESCRIPTION:
// A held number, and the words that go through it, when the system answers
// otherwise at one call: the number names something else for one look, the call is
// interrupted, refused or says more than it was asked. One wrong look is enough.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportChannelSystemTests: XCTestCase {
	private typealias Channel = OwnedVirtualHIDDaemonReportRequestChannel
	private typealias Held = OwnedVHDReportDescriptor
	private typealias System = VHIDReportStageSystem
	private let word = Data(1...64)

	private func pair(_ room: AdministratorRoom, socket: Bool = false) -> (held: Held, end: Int32) {
		var ends: [Int32] = [-1, -1]
		room.equal(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0, "pair")
		let held = Held(ends[0], socket: socket)
		room.check(held.capture(), "held")
		return (held, ends[1])
	}
	/// Only this look at the number names another file; counts them all.
	private func look(_ system: System, at number: Int32, wrong: Int) -> () -> Int {
		var looks = 0
		let own = System.inode(number)
		system.look = { name, value in
			guard name.isEmpty, value.st_ino == own else { return }
			looks += 1
			if looks == wrong { value.st_ino += 1 }
		}
		return { looks }
	}

	// ==========================
	// ===== A held number =====
	// ==========================

	func testANumberIsKnownByEachOfItsMarks() throws {
		let marks: [(String, (inout stat) -> Void)] = [
			("another disk", { $0.st_dev += 1 }), ("another file", { $0.st_ino += 1 }), ("another kind", { $0.st_mode ^= mode_t(S_IFSOCK) ^ mode_t(S_IFREG) }),
		]
		try System.run { room, system in
			for (name, change) in marks {
				let held = self.pair(room).held
				system.look = { _, value in change(&value) }
				room.check(!held.current(), name)
				system.usual()
				room.equal(held.error, ESTALE, "\(name): why")
				room.check(!held.current(), "\(name): for good")
			}
		}
	}

	/// A look that fails says nothing, whatever it left in the place of its answer.
	func testALookThatFailsIsNoAnswer() throws {
		try System.run { room, system in
			let held = self.pair(room).held
			system.failing = true
			room.check(!held.current(), "not known")
			system.usual()
			room.equal(held.error, EIO, "why")
		}
	}

	/// The kernel does not know this number as the same connection, while its file is the same.
	func testAConnectionTheKernelDoesNotKnowIsNotHeld() throws {
		try System.run(also: System.connection) { room, system in
			let held = self.pair(room, socket: true).held
			system.other = { call, arguments in call == .getsockopt && arguments[2] == Int(SO_TYPE) ? .fails(EIO) : .usual }
			room.check(!held.current(), "not known")
			system.usual()
			room.equal(held.error, ESTALE, "why")
			room.check(!held.current(), "for good")
		}
	}

	func testAWitnessIsTheSameConnection() throws {
		try System.run { room, system in
			let one = self.pair(room, socket: true).held, other = self.pair(room, socket: true).held
			system.control = { _, command, _ in command == F_DUPFD_CLOEXEC ? .gives(Int(dup(other.number))) : .usual }
			room.check(!one.retainSocketWitness(), "the witness is another connection")
			room.equal(one.error, ESTALE, "why")
			let last = self.pair(room, socket: true).held
			system.control = { number, command, _ in
				if command != F_DUPFD_CLOEXEC { return .usual }
				let copy = dup(number)
				room.equal(dup2(other.number, number), number, "replaced")
				return .gives(Int(copy))
			}
			room.check(!last.retainSocketWitness(), "the connection itself is another one by then")
		}
	}

	func testANumberThatCouldNotBeClosedIsNotClosed() throws {
		try System.run(also: System.connection) { room, system in
			let held = self.pair(room).held
			system.other = { call, arguments in call == .close && arguments[0] == Int(held.number) ? .fails(EIO) : .usual }
			room.check(!held.close(), "refused")
			system.usual()
			room.check(!held.closed, "not closed")
			room.equal(held.error, EIO, "why")
			room.check(!held.close(), "nor later")
		}
	}

	// =============================
	// ===== To make it ready =====
	// =============================

	func testANumberIsLookedAtAroundEachCallThatMakesItReady() throws {
		try System.run { room, system in
			for wrong in 0...4 {
				let held = self.pair(room).held, looks = self.look(system, at: held.number, wrong: wrong)
				room.equal(Channel.configure(held), wrong == 0, "look \(wrong)")
				system.usual()
				room.equal(looks(), wrong == 0 ? 4 : wrong, "looks")
			}
		}
	}

	func testANumberWhoseFlagsAreUnknownIsNotReady() throws {
		try System.run { room, system in
			for refused in [F_GETFL, F_SETFL] {
				let held = self.pair(room).held
				var changed = false
				system.control = { _, command, _ in
					if command == F_SETFL { changed = true }
					return command == refused ? .fails(EIO) : .usual
				}
				room.check(!Channel.configure(held), "\(refused)")
				room.equal(changed, refused == F_SETFL, "\(refused): nothing is changed from what is not known")
			}
		}
	}

	// =====================
	// ===== To write =====
	// =====================

	/// What the system says to each write in turn, then to each wait; the word goes to nobody meanwhile.
	private func write(_ system: System, _ held: Held, _ answers: [SystemCall.Answer], _ waits: [(Int, Int16)] = [],
					   fails: Int32? = nil) -> (sent: Bool, sizes: [Int], waits: [[Int]]) {
		var sizes: [Int] = [], waited: [[Int]] = []
		system.other = { call, arguments in
			guard call == .write || call == .poll else { return .usual }
			if call == .write {
				guard arguments[0] == Int(held.number) else { return .usual }
				sizes.append(arguments[2])
				return sizes.count <= answers.count ? answers[sizes.count - 1] : .gives(arguments[2])
			}
			waited.append([arguments[1], arguments[2]])
			if let fails { return .fails(fails) }
			let (status, events) = waited.count <= waits.count ? waits[waited.count - 1] : (1, Int16(POLLOUT))
			UnsafeMutablePointer<pollfd>(bitPattern: arguments[0])?.pointee.revents = events
			return .gives(status)
		}
		let sent = Channel.write(word, fd: held) { sizes.count < 20 }
		system.usual()
		return (sent, sizes, waited)
	}

	func testAWordIsWrittenAsTheSystemTakesIt() throws {
		typealias Case = (name: String, answers: [SystemCall.Answer], sent: Bool, sizes: [Int], waits: Int)
		let whole: [Case] = [("at once", [], true, [64], 0), ("byte after byte", [.gives(1), .gives(1), .gives(60)], true, [64, 63, 62, 2], 0)]
		let again: [Case] = [("interrupted", [.fails(EINTR), .gives(10), .fails(EINTR)], true, [64, 64, 54, 54], 0),
							 ("no room", [.gives(4), .fails(EAGAIN)], true, [64, 60, 60], 1)]
		let refused: [Case] = [
			("nothing taken", [.gives(0)], false, [64], 0), ("nothing taken after an interruption", [.fails(EINTR), .gives(0)], false, [64, 64], 0),
			("nothing taken after no room", [.fails(EAGAIN), .gives(0)], false, [64, 64], 1), ("a broken disk", [.fails(EIO)], false, [64], 0),
			("nobody there", [.gives(3), .fails(EPIPE)], false, [64, 61], 0),
		]
		try System.run(also: System.connection) { room, system in
			for one in whole + again + refused {
				let found = self.write(system, self.pair(room).held, one.answers)
				room.equal(found.sent, one.sent, one.name)
				room.equal(found.sizes, one.sizes, "\(one.name): what is left is asked for")
				room.equal(found.waits.count, one.waits, "\(one.name): waits")
			}
		}
	}

	func testAWaitForRoomIsShortAndHearsTheEnd() throws {
		try System.run(also: System.connection) { room, system in
			let full: [SystemCall.Answer] = [.fails(EAGAIN)]
			for (events, sent) in [(POLLOUT, true), (POLLERR, false), (POLLHUP, false), (POLLNVAL, false), (POLLOUT | POLLHUP, false)] {
				let found = self.write(system, self.pair(room).held, full, [(1, Int16(events))])
				room.equal(found.sent, sent, "event \(events)")
				room.equal(found.sizes.count, sent ? 2 : 1, "event \(events): writes")
			}
			let slow = self.write(system, self.pair(room).held, full + full, [(0, 0), (1, Int16(POLLOUT))])
			room.check(slow.sent, "nothing happened during the first wait")
			for wait in slow.waits {
				room.equal(wait[0], 1, "one number is waited for")
				room.check(wait[1] > 0 && wait[1] <= 20, "the meeting is looked at again soon")
			}
			room.check(self.write(system, self.pair(room).held, full, fails: EINTR).sent, "an interrupted wait")
			room.check(!self.write(system, self.pair(room).held, full, fails: EINVAL).sent, "a refused wait")
		}
	}

	/// The reason to speak is asked for as often, and is lost for one moment only.
	func testAReasonLostForAMomentStopsTheWord() throws {
		try System.run(also: System.connection) { room, system in
			for (waits, count) in [(false, 3), (true, 6)] {
				for lost in 0...count {
					let held = self.pair(room).held
					var written = 0, asked = 0
					system.other = { call, arguments in
						if call == .write && arguments[0] == Int(held.number) { written += 1; return waits && written == 1 ? .fails(EAGAIN) : .gives(arguments[2]) }
						return .usual
					}
					room.equal(Channel.write(self.word, fd: held) { asked += 1; return asked != lost }, lost == 0, "waits \(waits), question \(lost)")
					system.usual()
					room.equal(asked, lost == 0 ? count : lost, "questions")
				}
			}
		}
	}

	func testANumberIsLookedAtAroundEachWriteAndEachWait() throws {
		try System.run(also: System.connection) { room, system in
			// Before the write, after it, then at the end; the wait adds one look on each side.
			for (waits, count) in [(false, 3), (true, 7)] {
				for wrong in 0...count {
					let held = self.pair(room).held, looks = self.look(system, at: held.number, wrong: wrong)
					var written = 0
					system.other = { call, arguments in
						if call == .write && arguments[0] == Int(held.number) { written += 1; return waits && written == 1 ? .fails(EAGAIN) : .gives(arguments[2]) }
						return .usual
					}
					room.equal(Channel.write(self.word, fd: held) { true }, wrong == 0, "waits \(waits), look \(wrong)")
					system.usual()
					room.equal(looks(), wrong == 0 ? count : wrong, "looks")
				}
			}
		}
	}

	// ====================
	// ===== To read =====
	// ====================

	func testAReadIsWhatTheSystemSays() throws {
		let cases: [(name: String, before: Int, answer: SystemCall.Answer, refused: Bool, kept: Int)] = [
			("interrupted", 0, .fails(EINTR), false, 0), ("nothing yet", 0, .fails(EAGAIN), false, 0), ("a broken connection", 0, .fails(ECONNRESET), true, 0),
			("a broken disk", 10, .fails(EIO), true, 10), ("the end", 10, .gives(0), true, 10), ("one byte", 10, .gives(1), false, 11),
			("one more than was asked", 10, .gives(55), true, 10), ("much more than was asked", 10, .gives(64), true, 10),
		]
		try System.run { room, system in
			for one in cases {
				let held = self.pair(room).held
				var buffer = Data(count: one.before), start = one.before == 0 ? nil : OwnedVirtualHIDDaemonReportClock.now(), refused = false, asked: [Int] = []
				system.hear = { number, _, size in
					if number != held.number { return .usual }
					asked.append(size)
					return one.answer
				}
				room.check(Channel.read(fd: held, buffer: &buffer, start: &start, refused: &refused) { true } == nil, one.name)
				system.usual()
				room.equal(refused, one.refused, "\(one.name): refused")
				room.equal(buffer.count, one.kept, "\(one.name): kept")
				room.equal(asked, [64 - one.before], "\(one.name): asked for what is missing")
			}
		}
	}

	func testANumberIsLookedAtBeforeAndAfterItIsRead() throws {
		try System.run { room, system in
			for wrong in 0...2 {
				let (held, end) = self.pair(room), looks = self.look(system, at: held.number, wrong: wrong)
				room.equal(self.word.withUnsafeBytes { Darwin.write(end, $0.baseAddress, 64) }, 64, "said")
				var buffer = Data(), start: UInt64?, refused = false
				let heard = Channel.read(fd: held, buffer: &buffer, start: &start, refused: &refused) { true }
				system.usual()
				room.equal(heard, wrong == 0 ? self.word : nil, "look \(wrong)")
				room.equal(refused, wrong != 0, "look \(wrong): refused")
				room.equal(looks(), wrong == 0 ? 2 : wrong, "looks")
			}
		}
	}

	/// A word that is already whole is not one to be completed: nothing is asked any more.
	func testAWholeWordIsNotReadFurther() throws {
		var buffer = word, start = OwnedVirtualHIDDaemonReportClock.now(), refused = false, asked = 0
		XCTAssertNil(Channel.read(fd: Held(-1), buffer: &buffer, start: &start, refused: &refused) { asked += 1; return true })
		XCTAssertTrue(refused)
		XCTAssertEqual(asked, 0)
		XCTAssertEqual(buffer, word)
	}

	func testARequestCarriesNothingElse() throws {
		let nonce = Data(1...32), request = try XCTUnwrap(OwnedVHDReportWire.encode(direction: 0, operation: 1, nonce: nonce))
		XCTAssertEqual(Array(request[8..<16]), [0, 1, 0, 0, 0, 0, 0, 0])
	}
}
#endif
