// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverRefusalTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Refusal Tests
// DESCRIPTION:
// What a look that failed says and leaves: the first thing that was wrong keeps its
// name when the closing fails too, what is still owed stays held, and no more is
// done with the daemon once a single look at the helper's own things was wrong.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverRefusalTests: XCTestCase {
	private typealias Stand = VHIDReportObserverStand
	private typealias Scene = VHIDReportObserverScene
	private typealias Observer = OwnedVirtualHIDDaemonReportObserver
	private static let everythingOpen = 40

	// ===================================
	// ===== The vendor's own words =====
	// ===================================

	/// The first bytes of a longer program may be the vendor's; the program is not.
	func testAProgramOfAnotherSizeIsNotRead() throws {
		let text = String(repeating: "daemon ", count: 20_000)
		for (name, other) in [("longer", text + "\n"), ("shorter", String(text.dropLast()))] {
			try Scene.play { scene in
				try scene.fixture.write(other, to: scene.fixture.vendor.appendingPathComponent("App/daemon"))
				XCTAssertEqual(try scene.look(), "unavailable signature", name)
				XCTAssertEqual(scene.looks, 11, name)
			}
		}
	}

	/// A word that begins otherwise is refused at once: its end is not waited for.
	func testAnUnknownWordIsRefusedAtOnce() throws {
		for (name, words) in [("one byte that is no heartbeat", Data([0, 0, 0, 1, 9])), ("a length nobody uses", Data([0, 0, 0, 20]))] {
			try Scene.play { scene in
				scene.words = words
				XCTAssertEqual(try scene.look(), "unavailable protocolFrame", name)
				XCTAssertEqual(scene.end?.receive(1, within: 0), Data(), name)
			}
		}
	}

	// ============================
	// ===== The first name =====
	// ============================

	/// Each failure is followed by a socket that does not close: both are true, and the first is the one to repair.
	func testTheFirstFailureKeepsItsNameWhenTheClosingFailsToo() throws {
		let cases: [(String, SystemCall, Int?, ([Int]) -> SystemCall.Answer)] = [
			("its state", .fcntl, Int(F_GETFL), { _ in .fails(EIO) }), ("not to wait", .fcntl, Int(F_SETFL), { _ in .fails(EIO) }),
			("not to end the program", .fcntl, Int(F_GETFD), { _ in .fails(EIO) }), ("nobody there", .connect, nil, { _ in .fails(ECONNREFUSED) }),
			("how it ended", .getsockopt, Int(SO_ERROR), { _ in .fails(ENOBUFS) }), ("the wait", .poll, nil, { _ in .fails(EINVAL) }),
			("a hang-up", .poll, nil, { asked in
				Stand.bytes(asked[0])!.assumingMemoryBound(to: pollfd.self).pointee.revents = Int16(POLLHUP); return .gives(1)
			}),
			("the answer", .write, nil, { _ in .fails(EIO) }),
		]
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.fcntl, .connect, .getsockopt, .poll, .write, .close])
			for (name, call, option, answer) in cases {
				let result = try stand.look(prepare: { if call == .poll { $0.words = Data() } }) { asking, asked in
					if asking == .poll { return call == .poll ? answer(asked) : .usual }
					guard asked[0] == Int(stand.socket) else { return .usual }
					if asking == .close { return .fails(EIO) }
					if call == .getsockopt, asking == .connect {
						_ = Darwin.connect(stand.socket, Stand.bytes(asked[1])!.assumingMemoryBound(to: sockaddr.self), socklen_t(asked[2]))
						return .fails(EINPROGRESS)
					}
					guard asking == call, option == nil || asked[call == .getsockopt ? 2 : 1] == option else { return .usual }
					return answer(asked)
				}
				room.equal(result.answer, "pending transport", name)
				try stand.finish()
			}
		}
	}

	/// The daemon is another process for one question, then itself again.
	func testADaemonThatWasAnotherForAMomentIsNotTheOneAdmitted() throws {
		try Scene.play { scene in
			let peer = scene.fixture.system.peer
			var questions = 0
			scene.fixture.system.peer = { questions += 1; return questions == 2 ? nil : peer($0) }
			XCTAssertEqual(try scene.look(), "unavailable identity")
		}
	}

	/// Somebody ends the look from inside, while one of its numbers is another's: that is what is owed.
	func testAnEndFromInsideThatCannotCloseSaysSo() throws {
		let cases: [(String, (Scene) -> Int32?)] = [
			("the socket", { $0.sockets.first }), ("its witness", { $0.sockets.last }), ("the program", { $0.descriptor(of: "App/daemon") }),
		]
		for (name, find) in cases {
			try Scene.play { scene in
				var ended: Bool?
				scene.atLook = { now in
					guard now == Self.everythingOpen, let target = find(scene) else { return }
					let another = name == "the program" ? Darwin.open(scene.fixture.vendor.path, O_RDONLY) : Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
					XCTAssertEqual(Darwin.dup2(another, target), target, name)
					Darwin.close(another)
					ended = scene.observer?.retire()
				}
				XCTAssertEqual(try scene.look(), "pending cleanup", name)
				XCTAssertEqual(ended, false, name)
			}
		}
	}

	/// Ended from inside, its number is not its own any more, even when the very same folder is under it again.
	func testANumberGivenBackIsNotItsOwnAnyMore() throws {
		for isSameFolder in [false, true] {
			try Scene.play { scene in
				var ended: Bool?, number: Int32 = -1
				scene.atLook = { now in
					// Only the vendor's folder is open yet.
					guard now == 3 else { return }
					number = scene.held(mode_t(S_IFDIR)).last ?? -1
					ended = scene.observer?.retire()
					guard isSameFolder else { return }
					let again = Darwin.open(scene.fixture.vendor.path, O_RDONLY | O_DIRECTORY)
					if again != number { Darwin.dup2(again, number); Darwin.close(again) }
				}
				XCTAssertEqual(try scene.look(), "unavailable identity", "\(isSameFolder)")
				XCTAssertEqual(ended, true)
				XCTAssertEqual(scene.looks, 3)
				if isSameFolder { XCTAssertNotEqual(Darwin.fcntl(number, F_GETFD), -1, "what is there now is somebody else's") }
			}
		}
	}

	// ===============================
	// ===== What stays, or goes =====
	// ===============================

	/// A proof that could not be closed is still held, as long as the look owes it.
	func testAProofThatDoesNotCloseStaysHeld() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.close])
			weak var proof: OwnedRuntimePublisherIdentity?
			var own: Set<Int32> = []
			let result = try stand.look(prepare: { scene in
				let installer = scene.fixture.system.installer
				scene.fixture.system.installer = {
					let before = Scene.numbers(), found = installer()
					own = Scene.numbers().subtracting(before); proof = found
					return found
				}
			}) { _, asked in own.contains(Int32(truncatingIfNeeded: asked[0])) ? .fails(EIO) : .usual }
			room.check(!own.isEmpty, "it holds something")
			room.equal(result.answer, "pending cleanup", "owed")
			room.check(proof != nil, "still held")
			room.equal(stand.scene?.observer?.retire(), false, "it stays owed")
			try stand.finish()
		}
	}

	#if os(Linux)
	/// The running daemon's code is let go with the look. (A Mac's own code object takes no weak reference.)
	func testTheDaemonsCodeIsLetGoWithTheLook() throws {
		weak var held: SecCode?
		try Scene.play { scene in
			let system = scene.fixture.system, answers = system.surroundings.system, known = try XCTUnwrap(system.guest(getppid()))
			scene.fixture.system.guest = { process in
				var code: SecCode?
				_ = SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid as String: NSNumber(value: getpid())] as CFDictionary, [], &code)
				held = code
				return process == getppid() ? code : nil
			}
			scene.fixture.system.surroundings.system.staticCode = { answers.staticCode($0 === held ? known : $0) }
			scene.fixture.system.surroundings.system.running = { answers.running($0 === held ? known : $0, $1) }
			var during = false
			scene.atLook = { if $0 == Self.everythingOpen { during = held != nil } }
			XCTAssertEqual(try scene.look(), "report")
			XCTAssertTrue(during)
			XCTAssertNotNil(scene.observer)
			XCTAssertNil(held)
		}
	}
	#endif

	/// While the helper closes, a number is given to a folder that got the same number on the disk again.
	func testAFolderUnderTheNumberOfAFileIsNotClosed() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.fstat])
			var target: Int32 = -1, armed = false
			let result = try stand.look(atLook: { scene, now in
				guard now == Self.everythingOpen else { return }
				target = scene.descriptor(of: "App/daemon") ?? -1
				scene.afterwards = { scene.fixture.users = (501, 501); armed = true }
			}) { _, asked in
				guard armed, asked[0] == Int(target) else { return .usual }
				let value = Stand.bytes(asked[1])!.assumingMemoryBound(to: stat.self), answer = Darwin.fstat(target, value)
				value.pointee.st_mode = mode_t(S_IFDIR) | 0o755
				return .gives(Int(answer))
			}
			room.check(armed, "it was at its end")
			room.equal(result.answer, "pending authority", "owed")
			room.check(Darwin.fcntl(target, F_GETFD) != -1, "not closed")
			try stand.finish()
		}
	}

	// ============================
	// ===== The lowest number =====
	// ============================

	/// Every number the system gives is good, the first one too; and the socket is of the ordinary kind.
	func testTheWitnessMayBeTheVeryFirstNumber() throws {
		let making = SystemCall(number: 41)
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [making])
			var made: [[Int]] = [], first = false
			let result = try stand.look(atLook: { _, now in
				if now == 28 { Darwin.close(0) }
				guard now == 29 else { return }
				var value = stat()
				first = Darwin.fstat(0, &value) == 0 && value.st_mode & mode_t(S_IFMT) == mode_t(S_IFSOCK)
			}) { _, asked in made.append(Array(asked[0...2])); return .usual }
			room.equal(result.answer, "report", "its answer")
			room.check(first, "number 0 is used")
			#if os(Linux)
			room.equal(made, [[Int(AF_UNIX), 1, 0]], "one ordinary socket")
			#endif
			try stand.finish()
		}
	}
}
#endif
