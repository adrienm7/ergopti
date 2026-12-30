// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverGlimpseTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Glimpse Tests
// DESCRIPTION:
// A thing of the helper is another one for a single look, and itself again at the
// next. Each look counts alone: nothing is said to the daemon after a wrong one. Also
// what a held file says of itself when the system refuses to show or to close it.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT && os(Linux)
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverGlimpseTests: XCTestCase {
	private typealias Stand = VHIDReportObserverStand
	private typealias Observer = OwnedVirtualHIDDaemonReportObserver
	private static let readlink = SystemCall(number: 89)
	/// The looks just before the connection, a read and the answer.
	private static let uses = [34, 42, 52]

	private func show(_ asked: [Int]) -> Int { Int(Darwin.fstat(Int32(asked[0]), Stand.bytes(asked[1])!.assumingMemoryBound(to: stat.self))) }
	private func name(_ asked: [Int], socket number: Int) -> SystemCall.Answer {
		let text = Array("socket:[\(number)]".utf8)
		Stand.bytes(asked[1])!.copyMemory(from: text, byteCount: text.count)
		return .gives(text.count)
	}

	// ============================
	// ===== A single look =====
	// ============================

	/// The socket and its witness are each looked at twice before a use, and the kernel names them twice at each look.
	func testTheKernelsNameIsRightAtEachOfTheLooks() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [Self.readlink, .stat, .connect, .read, .write])
			for number in Self.uses {
				for (isWitness, wrong) in [(false, 1), (false, 3), (true, 1), (true, 3)] {
					let title = "\(number) \(isWitness ? "witness" : "socket") \(wrong)"
					var armed = 0, seen = 0, used = 0
					let result = try stand.look(atLook: { _, now in if now == number { armed = 1 } }) { [unowned self] call, asked in
						if call == .stat { if armed == 1, Stand.text(asked[1]) == "d.sock" { armed = 2 } }
						else if call == Self.readlink {
							guard armed == 2, Stand.text(asked[0]).hasSuffix("/fd/\(isWitness ? stand.witness : stand.socket)") else { return .usual }
							seen += 1
							if seen == wrong { return name(asked, socket: 1) }
						} else if armed == 2, asked[0] == Int(stand.socket) { used += 1 }
						return .usual
					}
					room.equal(result.answer, "unavailable identity", title)
					room.equal(result.looks, number, "looks: \(title)")
					room.equal(used, 0, "\(title): used")
					try stand.finish()
				}
			}
		}
	}

	/// Another socket under the number just while the system shows it.
	func testAnotherSocketForOneLookIsSeen() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.fstat, .stat, .connect, .read, .write])
			for number in Self.uses {
				var armed = 0, used = 0
				let result = try stand.look(atLook: { _, now in if now == number { armed = 1 } }) { [unowned self] call, asked in
					if call == .stat { if armed == 1, Stand.text(asked[1]) == "d.sock" { armed = 2 }; return .usual }
					guard asked[0] == Int(stand.socket) else { return .usual }
					guard call == .fstat else { if armed >= 2 { used += 1 }; return .usual }
					guard armed == 2 else { return .usual }
					armed = 3
					let own = Darwin.dup(stand.socket), other = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
					Darwin.dup2(other, stand.socket)
					let answer = show(asked)
					Darwin.dup2(own, stand.socket); Darwin.close(own); Darwin.close(other)
					return .gives(answer)
				}
				room.equal(armed, 3, "\(number): exchanged")
				room.equal(result.answer, "unavailable identity", "\(number)")
				room.equal(result.looks, number, "looks: \(number)")
				room.equal(used, 0, "\(number): used")
				try stand.finish()
			}
		}
	}

	/// The daemon's name shows something else just before a use: the use does not take place.
	func testAnotherNameForOneLookIsSeenBeforeTheUse() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.stat, .connect, .read, .write])
			for number in Self.uses {
				var armed = false, wrong = false, used = 0
				let result = try stand.look(atLook: { _, now in if now == number { armed = true } }) { call, asked in
					guard call == .stat else { if wrong, asked[0] == Int(stand.socket) { used += 1 }; return .usual }
					guard armed, Stand.text(asked[1]) == "d.sock" else { return .usual }
					armed = false; wrong = true
					let value = Stand.bytes(asked[2])!.assumingMemoryBound(to: stat.self)
					let answer = Darwin.fstatat(Int32(asked[0]), "d.sock", value, Int32(asked[3]))
					value.pointee.st_ino += 1
					return .gives(Int(answer))
				}
				room.equal(result.answer, "unavailable endpoint", "\(number)")
				room.equal(result.looks, number, "looks: \(number)")
				room.equal(used, 0, "\(number): used")
				try stand.finish()
			}
		}
	}

	/// A folder that was another one when it should have been closed is not trusted again, though it is back.
	func testAFolderThatCouldNotBeClosedIsNotUsedAgain() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.openat])
			var ended: Bool?, opened = 0
			let result = try stand.look(atLook: { scene, now in
				guard now == 3, let folder = scene.held(mode_t(S_IFDIR)).last else { return }
				let own = Darwin.dup(folder), other = Darwin.open(scene.fixture.root.path, O_RDONLY)
				Darwin.dup2(other, folder); Darwin.close(other)
				ended = scene.observer?.retire()
				Darwin.dup2(own, folder); Darwin.close(own)
			}) { _, asked in
				if ended != nil, Stand.text(asked[1]) == "rootonly" { opened += 1 }
				return .usual
			}
			room.equal(ended, false, "it could not be closed then")
			room.equal(result.answer, "unavailable cleanup", "what was wrong first")
			room.equal(opened, 0, "nothing is opened in it")
			try stand.finish()
		}
	}

	/// The kernel may number its sockets from one.
	func testTheFirstSocketOfAllIsASocket() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [Self.readlink])
			let result = try stand.look { [unowned self] _, asked in
				Stand.text(asked[0]).contains("/fd/") && stand.scene?.looks ?? 0 >= 27 ? name(asked, socket: 1) : .usual
			}
			room.equal(result.answer, "report", "its answer")
			try stand.finish()
		}
	}

	// ===================================
	// ===== What a held file says =====
	// ===================================

	/// The report on a held file whose content changes names the first error, the system's own when there is one.
	func testAHeldFileNamesTheFirstError() throws {
		// The looks at the file: two when it is taken, one before the change, one after, one before it is closed.
		typealias Case = (name: String, look: Int?, unseen: Bool, closes: Bool, error: Int32)
		let cases: [Case] = [
			("nothing", nil, true, true, 0), ("the change", nil, false, true, ESTALE), ("no look at the end", 5, true, true, EIO),
			("the change, then no look", 5, false, true, ESTALE), ("no closing", nil, true, false, EIO), ("the change, then no closing", nil, false, false, ESTALE),
			("another at the end", -5, true, true, ESTALE),
		]
		try AdministratorRoom.run(as: .sameUser) { room in
			var current: Case?, looks = 0, before = stat(), file = -1
			room.answers([.fstat, .close]) { [unowned self] call, asked in
				guard let one = current else { return .usual }
				if call == .close {
					guard asked[0] == file, looks == 5, !one.closes else { return .usual }
					Darwin.close(Int32(file)); return .fails(EIO)
				}
				looks += 1
				if looks == 1 { file = asked[0] }
				if looks == one.look { return .fails(EIO) }
				let value = Stand.bytes(asked[1])!.assumingMemoryBound(to: stat.self), answer = show(asked)
				if looks == 3 { before = value.pointee }
				if looks == 4, one.unseen { value.pointee = before }
				if looks == 5, one.look == -5 { value.pointee.st_ino += 1 }
				return .gives(answer)
			}
			for one in cases {
				looks = 0; file = -1; current = one
				errno = ENOSPC
				let found = try Observer.fixtureChangedFileRetirement()
				current = nil
				room.equal(found.wasCurrent, true, one.name)
				room.equal(found.rejectedMutation, !one.unseen, one.name)
				room.equal(found.failure, one.error, one.name)
				room.equal(found.firstClose, one.look == nil && one.closes, one.name)
			}
			for look in [1, 2] {
				looks = 0; file = -1; current = ("no look", look, false, true, EIO)
				do { _ = try Observer.fixtureChangedFileRetirement(); room.check(false, "taken without look \(look)") }
				catch { room.equal((error as NSError).code, Int(EIO), "look \(look)") }
				current = nil
			}
		}
	}
}
#endif
