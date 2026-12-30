// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverSystemTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer System Tests
// DESCRIPTION:
// One look at the daemon when the system itself answers otherwise: a call cut by a
// signal, a piece instead of the whole, a disk or a socket that fails. An interrupted
// call is asked again, a piece is completed, and nothing else passes for success.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverSystemTests: XCTestCase {
	private typealias Stand = VHIDReportObserverStand
	private typealias Case = (name: String, answer: (Int, [Int]) -> SystemCall.Answer, expected: String, looks: Int)

	/// Plays each case on the calls that concern the socket, or on every one for a file; the number counts them.
	private func play(_ call: SystemCall, _ cases: [Case], only option: Int? = nil, words: Data? = nil, errors: Int32 = 0,
		finally: ((AdministratorRoom, Stand, String) -> Void)? = nil) throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [call])
			for one in cases {
				var number = 0
				let result = try stand.look(atLook: { _, _ in errno = errors }, prepare: { if let words { $0.words = words } }) { _, arguments in
					guard call == .pread || arguments[0] == Int(stand.socket) else { return .usual }
					if let option, arguments[call == .getsockopt ? 2 : 1] != option { return .usual }
					number += 1
					return one.answer(number, arguments)
				}
				room.equal(result.answer, one.expected, one.name)
				room.equal(result.looks, one.looks, "looks: \(one.name)")
				finally?(room, stand, one.name)
				try stand.finish()
			}
		}
	}

	// ======================
	// ===== The files =====
	// ======================

	func testAReadOfTheProgramIsWholeOrRefused() throws {
		let size = String(repeating: "daemon ", count: 20_000).utf8.count, piece = 50_000
		for errors in [0, EINTR] {
			try play(.pread, [
				(name: "cut by a signal", answer: { number, _ in number == 2 ? .fails(EINTR) : .usual }, expected: "report", looks: 59),
				(name: "a broken disk", answer: { number, _ in number == 2 ? .fails(EIO) : .usual }, expected: "unavailable signature", looks: 15),
				(name: "an early end", answer: { number, _ in number == 2 ? .gives(0) : .usual }, expected: "unavailable signature", looks: 15),
				(name: "more than was asked", answer: { number, asked in number == 1 ? .gives(asked[2] + 1) : .usual }, expected: "unavailable signature", looks: 13),
			], errors: errors)
		}
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.pread])
			var beyond = false
			let result = try stand.look { _, asked in
				if asked[2] + asked[3] > size { beyond = true }
				// The program comes in pieces; its description is shorter than one.
				return .gives(Darwin.pread(Int32(asked[0]), Stand.bytes(asked[1])!, min(asked[2], piece), off_t(asked[3])))
			}
			room.equal(result.answer, "report", "in pieces")
			room.check(!beyond, "nothing is asked beyond the file's known end")
			try stand.finish()
		}
	}

	// ================================
	// ===== The daemon's words =====
	// ================================

	private func once(_ wanted: Int, _ answer: SystemCall.Answer) -> (Int, [Int]) -> SystemCall.Answer {
		{ number, _ in number == wanted ? answer : .usual }
	}
	/// Really does a part of the call.
	private func part(_ asked: [Int], _ count: Int, read: Bool) -> SystemCall.Answer {
		let place = Stand.bytes(asked[1])!
		return .gives(read ? Darwin.read(Int32(asked[0]), place, min(count, asked[2])) : Darwin.write(Int32(asked[0]), place, min(count, asked[2])))
	}

	func testAWordIsReadWholeOrRefused() throws {
		for errors in [0, EINTR, EAGAIN] {
			var sizes: [Int] = []
			try play(.read, [
				(name: "cut by a signal", answer: once(1, .fails(EINTR)), expected: "report", looks: 61),
				(name: "not yet", answer: once(2, .fails(EAGAIN)), expected: "report", looks: 65),
				(name: "an error", answer: once(1, .fails(EIO)), expected: "unavailable transport", looks: 44),
				(name: "an end", answer: once(2, .gives(0)), expected: "unavailable transport", looks: 48),
				(name: "more than was left", answer: { [unowned self] number, asked in number == 1 ? part(asked, 1, read: true) : .gives(4) },
				 expected: "unavailable transport", looks: 48),
				(name: "byte by byte", answer: { [unowned self] _, asked in sizes.append(asked[2]); return part(asked, 1, read: true) }, expected: "report", looks: 57 + 21 * 4),
			], errors: errors) { room, _, name in
				guard name == "byte by byte" else { return }
				room.equal(sizes, [4, 3, 2, 1] + (1...19).reversed(), "only the rest is asked")
			}
		}
	}

	func testAnAnswerIsWrittenWholeOrRefused() throws {
		for errors in [0, EINTR, EAGAIN] {
			var sizes: [Int] = []
			try play(.write, [
				(name: "cut by a signal", answer: once(1, .fails(EINTR)), expected: "report", looks: 61),
				(name: "no room yet", answer: once(1, .fails(EAGAIN)), expected: "report", looks: 65),
				(name: "an error", answer: once(1, .fails(EIO)), expected: "unavailable transport", looks: 54),
				(name: "nothing", answer: once(1, .gives(0)), expected: "unavailable transport", looks: 54),
				(name: "more than was left", answer: { [unowned self] number, asked in number == 1 ? part(asked, 5, read: false) : .gives(9) },
				 expected: "unavailable transport", looks: 58),
				(name: "byte by byte", answer: { [unowned self] _, asked in sizes.append(asked[2]); return part(asked, 1, read: false) }, expected: "report", looks: 57 + 12 * 4),
			], errors: errors) { room, stand, name in
				guard name == "byte by byte" else { return }
				room.equal(sizes, (1...13).reversed(), "only the rest is written")
				room.equal(stand.scene?.end?.receive(14, within: 0), VHIDReportFixture.acknowledgment, "the whole answer, once")
			}
		}
	}

	/// The helper waits for its own socket alone, a fiftieth of a second at most, and then looks again.
	func testAWaitIsShortAndForTheSocketAlone() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.poll])
			for (name, answer, expected, looks) in [
				("cut by a signal", SystemCall.Answer.fails(EINTR), "report", 65), ("refused", .fails(EINVAL), "unavailable transport", 48), ("left alone", .usual, "report", 65)
			] as [(String, SystemCall.Answer, String, Int)] {
				var waits = 0
				let result = try stand.look(prepare: { $0.words = Data() }) { _, asked in
					guard asked[1] == 1, let item = Stand.bytes(asked[0])?.assumingMemoryBound(to: pollfd.self), item.pointee.fd == stand.socket else {
						room.check(false, "\(name): waits for something else"); return .usual
					}
					waits += 1
					room.equal(asked[2], 20, "\(name): how long")
					if waits == 1 { stand.scene?.end?.send(VHIDReportFixture.status([1, 1, 0, 1, 1])) }
					return waits == 1 ? answer : .usual
				}
				room.equal(result.answer, expected, name)
				room.equal(result.looks, looks, "looks: \(name)")
				try stand.finish()
			}
		}
	}

	// ==============================
	// ===== The connection =====
	// ==============================

	private func connect(_ asked: [Int]) -> Bool {
		Darwin.connect(Int32(asked[0]), Stand.bytes(asked[1])!.assumingMemoryBound(to: sockaddr.self), socklen_t(asked[2])) == 0
	}

	func testAConnectionUnderWayIsWaitedForAndAskedHowItEnded() throws {
		let cases: [(String, Int32, ([Int]) -> SystemCall.Answer, String, Int)] = [
			("under way", EINPROGRESS, { _ in .usual }, "report", 61), ("to be tried again", EAGAIN, { _ in .usual }, "report", 61),
			("nothing to say", EINPROGRESS, { _ in .gives(0) }, "report", 61),
			("refused", ECONNREFUSED, { _ in .usual }, "unavailable transport", 35), ("forbidden", EACCES, { _ in .usual }, "unavailable transport", 35),
			("no answer", EINPROGRESS, { _ in .fails(ENOBUFS) }, "unavailable transport", 39),
			("it failed", EINPROGRESS, { asked in
				Stand.bytes(asked[3])!.storeBytes(of: ECONNRESET, as: Int32.self); return .gives(0)
			}, "unavailable transport", 39),
			("half an answer", EINPROGRESS, { asked in
				Stand.bytes(asked[4])!.storeBytes(of: 2, as: socklen_t.self); return .gives(0)
			}, "unavailable transport", 39),
		]
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.connect, .getsockopt])
			for (name, error, ended, expected, looks) in cases {
				let result = try stand.look { [unowned self] call, asked in
					guard asked[0] == Int(stand.socket) else { return .usual }
					if call == .connect { room.check(connect(asked), "\(name): reached"); return .fails(error) }
					return asked[2] == Int(SO_ERROR) ? ended(asked) : .usual
				}
				room.equal(result.answer, expected, name)
				room.equal(result.looks, looks, "looks: \(name)")
				room.equal(stand.scene?.asked.peers == 0, expected != "report", "\(name): who is there")
				try stand.finish()
			}
		}
	}

	/// The socket must neither wait by itself nor end the whole program; if the system cannot promise it, it is not used.
	func testASocketThatCannotBePreparedIsNotUsed() throws {
		try play(.fcntl, [(name: "its state", answer: once(1, .fails(EIO)), expected: "unavailable transport", looks: 31),
			(name: "a state without any mark", answer: once(1, .gives(0)), expected: "report", looks: 57)], only: Int(F_GETFL))
		try play(.fcntl, [(name: "not to wait", answer: once(1, .fails(EIO)), expected: "unavailable transport", looks: 32)], only: Int(F_SETFL))
		try play(.fcntl, [(name: "not to end the program", answer: once(1, .fails(EIO)), expected: "unavailable transport", looks: 33)], only: Int(F_GETFD))
	}
}
#endif
