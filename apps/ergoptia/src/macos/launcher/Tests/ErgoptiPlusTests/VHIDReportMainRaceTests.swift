// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainRaceTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Race Tests
// DESCRIPTION:
// Another program changes the meeting place between two calls of the launcher
// that follow each other: the launcher sees it before its next step, takes
// nothing that is not its own and removes nothing that is not its own.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainRaceTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private typealias Channel = VHIDReportMainDesk.Channel
	private typealias Gate = VHIDReportMainGate
	private var desk: VHIDReportMainDesk!
	private var before: Set<Int32> = [], other: VHIDReportEnd!

	override func setUpWithError() throws { before = openDescriptors(); try begin() }
	override func tearDownWithError() throws { try end() }
	private func begin() throws {
		desk = try Desk(); try desk.meet()
		other = try VHIDReportEnd.listen(desk.fixture.root.path + "/other.sock")
	}
	private func end() throws { try desk?.remove(); desk = nil; other = nil; VHIDReportFixture.close(since: before) }
	private func renew() throws { try end(); try begin() }

	// =======================================
	// ===== While the place is made =====
	// =======================================

	/// A place in the making, for who changes it: its folder once it is asked for, then how many times each thing was.
	private struct Making { var folder = "", users = 0, sockets = 0, listener: Int32 = -1 }
	private typealias Change = (Gate.Question, inout Making) -> Gate.Answer
	private struct Case { let name: String, next: Gate.Call, change: Change }

	/// Makes a place while this answers for the system, and tells everything the launcher asked it for.
	private func make(_ change: Change) throws -> (made: Channel, asked: [Gate.Call]) {
		var making = Making(), asked: [Gate.Call] = []
		let issuer = desk.issuer!
		let made = try Gate.run([.socket, .bind, .listen, .control, .chmod, .user, .open, .stat], answer: { question in
			let path = question.path
			if question.call == .open, path.contains("/.ergopti-vhd-report-") { making.folder = path }
			guard !making.folder.isEmpty else { return .goOn }
			asked.append(question.call)
			if question.call == .user { making.users += 1 }
			if question.call == .stat, path.hasSuffix("channel.sock") { making.sockets += 1 }
			if question.call == .control, making.listener < 0 { making.listener = Int32(question.words[0]) }
			return change(question, &making)
		}, during: { Channel.acquire(from: issuer) })
		return (made, asked)
	}

	/// On a Mac, a local socket has one protocol only, and its number is 0.
	func testAPlaceNobodyTouchesIsWhole() throws {
		var protocols: [Int] = []
		let (made, asked) = try make { question, _ in
			if question.call == .socket { protocols.append(question.words[2]) }
			return .goOn
		}
		XCTAssertFalse(made.failed()); XCTAssertTrue(made.current())
		XCTAssertEqual(protocols, [0])
		XCTAssertEqual(asked.filter { [.socket, .bind, .chmod, .listen].contains($0) }, [.socket, .bind, .chmod, .listen])
		XCTAssertTrue(made.retire())
	}

	/// Each change is seen before the launcher asks for the thing named here.
	func testAPlaceChangedWhileItIsMadeGoesNoFurther() throws {
		for one in folderCases() + socketCases() + doorCases() {
			let (made, asked) = try make(one.change)
			XCTAssertFalse(asked.contains(one.next), one.name)
			XCTAssertTrue(made.failed(), one.name)
			XCTAssertFalse(made.current(), one.name)
		}
	}
	private func folderCases() -> [Case] {
		let stranger = Int(getuid()) + 1
		return [
			Case(name: "another folder", next: .socket) { question, making in
				guard question.call == .open else { return .goOn }
				XCTAssertEqual(Darwin.rename(making.folder, making.folder + "-aside"), 0)
				XCTAssertEqual(Darwin.mkdir(making.folder, 0o700), 0)
				return .goOn
			},
			Case(name: "the folder of another user", next: .socket) { question, _ in question.call == .user ? .give(stranger) : .goOn },
			Case(name: "a folder open to others", next: .bind) { question, making in
				if question.call == .control, question.words[1] == Int(F_SETFL) { XCTAssertEqual(Darwin.chmod(making.folder, 0o711), 0) }
				return .goOn
			},
			Case(name: "a folder open to others once the rights are given", next: .listen) { question, making in
				if question.call == .stat, making.sockets == 2 { XCTAssertEqual(Darwin.chmod(making.folder, 0o711), 0) }
				return .goOn
			},
		]
	}
	private func socketCases() -> [Case] {
		let stranger = Int(getuid()) + 1
		return [
			Case(name: "no room for a socket", next: .chmod) { question, _ in question.call == .bind ? .refuse(ENOSPC) : .goOn },
			Case(name: "a socket that is gone", next: .chmod) { question, making in question.call == .stat && making.sockets == 1 ? .refuse(ENOENT) : .goOn },
			Case(name: "the socket of another user", next: .chmod) { question, making in question.call == .user && making.users == 2 ? .give(stranger) : .goOn },
			Case(name: "rights that cannot be given", next: .listen) { question, _ in question.call == .chmod ? .refuse(EPERM) : .goOn },
		]
	}
	private func doorCases() -> [Case] {
		let later = other.descriptor
		return [
			Case(name: "another door before its rights", next: .chmod) { question, making in
				if question.call == .user, making.users == 2 { Desk.replace(making.listener, by: later) }
				return .goOn
			},
			Case(name: "another door before it opens", next: .listen) { question, making in
				if question.call == .stat, making.sockets == 3 { Desk.replace(making.listener, by: later) }
				return .goOn
			},
		]
	}

	/// The socket is no longer the one that was made when it gets its rights: nobody listens there.
	func testASocketThatIsNoLongerTheSameIsNotOpened() throws {
		let changes: [(String, (inout stat) -> Void)] = [
			("volume", { $0.st_dev += 1 }), ("number", { $0.st_ino += 1 }), ("owner", { $0.st_uid += 1 }),
			("kind", { $0.st_mode = mode_t(S_IFREG) | 0o600 }), ("rights", { $0.st_mode = mode_t(S_IFSOCK) | 0o644 }),
		]
		for (name, change) in changes {
			let (made, asked) = try make { question, making in
				let again = question.call == .stat && question.path.hasSuffix("channel.sock") && making.sockets > 1
				return again ? question.answered(changing: change) : .goOn
			}
			XCTAssertTrue(asked.contains(.chmod), name); XCTAssertFalse(asked.contains(.listen), name)
			XCTAssertTrue(made.failed(), name); XCTAssertFalse(made.current(), name)
		}
	}

	/// The door has just opened: the launcher and the door are looked at once more.
	func testAPlaceChangedAsItOpensIsRefusedForGood() throws {
		let later = other.descriptor, fixture = desk.fixture
		let door = try make { question, making in
			if question.call == .listen { Desk.replace(making.listener, by: later) }
			return .goOn
		}
		XCTAssertTrue(door.made.failed(), "another door"); XCTAssertFalse(door.made.current())
		let lost = try make { question, _ in
			if question.call == .listen { fixture.users = (0, 0) }
			return .goOn
		}
		fixture.users = (501, 501)
		XCTAssertTrue(lost.made.failed(), "another launcher"); XCTAssertFalse(lost.made.current())
	}

	/// What was made before the refusal is still the launcher's: it removes it.
	func testAPlaceRefusedHalfwayIsRemoved() throws {
		let places = try desk.places()
		for call in [Gate.Call.bind, .chmod] {
			let (made, _) = try make { question, _ in question.call == call ? .refuse(EPERM) : .goOn }
			XCTAssertTrue(made.failed(), "\(call)")
			XCTAssertEqual(try desk.places().count, places.count + 1, "\(call)")
			XCTAssertTrue(made.retire(), "\(call)")
			XCTAssertEqual(try desk.places(), places, "\(call)")
		}
	}

	/// The name of a place and the word that opens it are drawn: when nothing was drawn, no place is made.
	func testNoPlaceIsMadeWithoutRandomNumbers() throws {
		let issuer = desk.issuer!, places = try desk.places()
		var asked = 0
		let made = try Gate.run([.random], answer: { asked += 1; return .give($0.words[1]) }, during: { Channel.acquire(from: issuer) })
		XCTAssertGreaterThan(asked, 0)
		XCTAssertTrue(made.failed()); XCTAssertFalse(made.current())
		XCTAssertEqual(try desk.places(), places)
		XCTAssertTrue(made.retire())
	}

	/// The system cannot tell when the launcher was born, neither at first nor later: it is not taken for itself.
	func testALauncherWhoseBirthIsNeverToldMayNotAsk() throws {
		let fresh = try Desk()
		defer { XCTAssertNoThrow(try fresh.remove()) }
		let system = fresh.fixture.system
		var asked = 0
		let started = try Gate.run([.open], answer: { question in
			guard question.path.hasPrefix("/proc/"), question.path.hasSuffix("/stat") else { return .goOn }
			asked += 1
			return .refuse(EMFILE)
		}, during: { () -> Bool in
			let operation = Desk.Operation.acquire(in: system), started = operation.start()
			_ = started || operation.retire()
			return started
		})
		XCTAssertGreaterThan(asked, 0)
		XCTAssertFalse(started)
	}

	/// The process is not the one that made the request: it may not start it, and nothing is asked about its user.
	func testAnotherProcessMayNotStartTheRequest() throws {
		let own = Int(getpid())
		for (number, starts) in [(own, true), (own + 1, false)] {
			let fresh = try Desk()
			defer { XCTAssertNoThrow(try fresh.remove()) }
			fresh.fixture.prompted = { _ in [NSAppleScript.errorNumber: -128] }
			try fresh.acquire()
			let operation = fresh.operation!
			var looks = 0
			fresh.look = { looks += 1 }
			let started = try Gate.run([.process], answer: { _ in .give(number) }, during: { operation.start() })
			XCTAssertEqual(started, starts)
			if started { LeaseGuardianFixture.until("it ends") { Desk.part(operation, "scriptFinished") == true } }
			XCTAssertEqual(looks > 0, starts)
		}
	}

	/// The system names another session at the second question than at the first: the launcher does not lead it.
	func testASessionThatChangesIsNotLed() throws {
		let isolate = Desk.Operation.System().isolate
		for (second, alone) in [(Int(getpid()), true), (1, false)] {
			var asked = 0
			let isolated = try Gate.run([.session], answer: { _ in asked += 1; return .give(asked == 1 ? Int(getpid()) : second) }, during: { isolate() })
			XCTAssertEqual(asked, 2)
			XCTAssertEqual(isolated, alone, "\(second)")
		}
	}

	/// The system says that the launcher has already ended: it is not taken for itself, and asks nothing.
	func testALauncherSaidToHaveEndedMayNotAsk() throws {
		for (state, starts) in [("R", true), ("Z", false)] {
			let fresh = try Desk()
			defer { XCTAssertNoThrow(try fresh.remove()) }
			fresh.fixture.prompted = { _ in [NSAppleScript.errorNumber: -128] }
			try fresh.acquire()
			let operation = fresh.operation!
			var asked = 0
			let started = try Gate.run([.open], answer: { question in
				guard question.path == "/proc/\(getpid())/stat" else { return .goOn }
				asked += 1
				return question.answered(in: fresh.fixture.root) { $0[0] = state }
			}, during: { operation.start() })
			XCTAssertGreaterThan(asked, 0, state)
			XCTAssertEqual(started, starts, state)
			if started { LeaseGuardianFixture.until("it ends") { Desk.part(operation, "scriptFinished") == true } }
			XCTAssertEqual(try fresh.poll(), starts ? "cancelled" : "unavailable", state)
		}
	}

	// =========================================
	// ===== While the helper comes in =====
	// =========================================

	/// The launcher waits for the helper's end through a file: this one was replaced as soon as it was held.
	func testAWatchReplacedAsItIsMadeIsRefused() throws {
		_ = try VHIDReportEnd.connect(desk.channel.path)
		let channel = desk.channel!, expectation = desk.expectation!, reader = Desk.pipe().reader
		var watch = -1, looks = 0
		let accepted = try Gate.run([.monitor, .stat, .statNumber], answer: { question in
			if question.call == .monitor {
				let answer = question.answered()
				if case .give(let number) = answer { watch = number }
				return answer
			}
			guard question.path.isEmpty, question.words[0] == watch else { return .goOn }
			looks += 1
			guard looks == 2 else { return .goOn }
			let answer = question.answered()
			Desk.replace(Int32(watch), by: reader)
			return answer
		}, during: { channel.accept(expected: expectation) })
		XCTAssertGreaterThan(watch, 0); XCTAssertGreaterThan(looks, 1)
		XCTAssertFalse(accepted); XCTAssertTrue(channel.failed())
	}

	// =================================
	// ===== While it is removed =====
	// =================================

	/// A folder of somebody else, with a socket and a folder of the same names, and its number.
	private func makeStranger() throws -> (path: String, number: Int32) {
		let path = desk.fixture.root.path + "/stranger", folder = path + "/" + URL(fileURLWithPath: desk.place).lastPathComponent
		try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		XCTAssertTrue(FileManager.default.createFile(atPath: path + "/channel.sock", contents: nil))
		let number = Darwin.open(path, O_RDONLY | O_DIRECTORY)
		XCTAssertGreaterThan(number, STDERR_FILENO)
		return (path, number)
	}

	/// A folder's number is taken by another folder just after the launcher recognized what it is about to remove.
	func testNothingIsRemovedFromAnotherFolder() throws {
		let cases: [(socket: Bool, held: String)] = [(true, "directory"), (false, "directory"), (false, "parent")]
		for (socket, held) in cases {
			let stranger = try makeStranger(), channel = desk.channel!, place = desk.place
			let folder = URL(fileURLWithPath: place).lastPathComponent, wanted = socket ? "channel.sock" : folder
			let number = try desk.number(held)
			var reached = false
			let retired = try Gate.run([.stat], answer: { question in
				guard question.path == wanted, !reached else { return .goOn }
				reached = true
				let answer = question.answered()
				Desk.replace(number, by: stranger.number)
				return answer
			}, during: { channel.retire() })
			XCTAssertTrue(reached, wanted)
			XCTAssertFalse(retired, "\(wanted) \(held)"); XCTAssertFalse(channel.retired())
			XCTAssertTrue(desk.exists(place), "\(wanted) \(held)")
			XCTAssertTrue(desk.exists(stranger.path + "/channel.sock"), "\(wanted) \(held)")
			XCTAssertTrue(desk.exists(stranger.path + "/" + folder), "\(wanted) \(held)")
			try renew()
		}
	}
}
#endif
