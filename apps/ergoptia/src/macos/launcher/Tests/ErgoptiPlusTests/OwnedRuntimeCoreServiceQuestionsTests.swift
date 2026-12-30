// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreServiceQuestionsTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Service Questions Tests
// DESCRIPTION:
// A Core that ended, or whose number another process has got since, is refused at
// once: nobody is asked anything more about it. An observation given back while
// launchd answers is given back once, and well.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreServiceQuestionsTests: XCTestCase {
	private typealias Fixture = OwnedRuntimeHelperFixture
	private typealias Owner = OwnedRuntimeCoreServiceOwner
	private typealias Provision = OwnedRuntimeCoreProvisionOwner

	/// Counts what the helper's identity and Security are asked from the moment it is armed.
	private final class Questions {
		var isArmed = false
		private(set) var identity = 0, code = 0
		/// Called when Security is asked for the running code of the Core.
		var atTheCode: () -> Void = {}

		func listen(to fixture: Fixture) {
			let here = fixture.site.helper.surroundings, guest = fixture.site.guest
			fixture.site.helper.publisher = { [unowned self] in
				var user = here
				user.users = { [unowned self] in
					if isArmed { identity += 1 }
					return (501, 501)
				}
				return try? OwnedRuntimePublisherIdentity.acquire(role: .installer, protected: false, in: user).get()
			}
			fixture.site.guest = { [unowned self] process in
				if isArmed { code += 1 }
				atTheCode()
				return guest(process)
			}
		}
	}

	func testACoreThatEndsWhileItsCodeIsAskedForIsAskedAboutNoMore() throws {
		let fixture = try Fixture(), questions = Questions()
		defer { XCTAssertNoThrow(try fixture.remove()) }
		try fixture.writeInstalled()
		try fixture.startCore()
		questions.listen(to: fixture)
		questions.atTheCode = { fixture.stopCore(); questions.isArmed = true }
		XCTAssertNil(try offMainThread { Owner.acquire(fixture.site) })
		XCTAssertTrue(questions.isArmed)
		XCTAssertEqual(questions.identity, 0)
	}

	/// Gives the Core, from the moment it is armed, the start of a later process under the same number.
	private final class Successor {
		private static let ticks = sysconf(Int32(_SC_CLK_TCK))
		let process: pid_t, laterBySeconds: Bool
		var isArmed = false
		private(set) var told = 0
		private var number = -1

		init(of process: pid_t, laterBySeconds: Bool) { self.process = process; self.laterBySeconds = laterBySeconds }
		func answer(_ call: SystemCall, _ arguments: [Int]) -> SystemCall.Answer {
			if call == .openat {
				guard let path = UnsafePointer<CChar>(bitPattern: arguments[1]).map({ String(cString: $0) }), path == "/proc/\(process)/stat" else { return .usual }
				number = Int(Darwin.openat(Int32(truncatingIfNeeded: arguments[0]), path, Int32(truncatingIfNeeded: arguments[2])))
				return number < 0 ? .fails(errno) : .gives(number)
			}
			guard arguments[0] == number, let buffer = UnsafeMutableRawPointer(bitPattern: arguments[1]) else { return .usual }
			if call == .close { number = -1; return .usual }
			let count = Darwin.read(Int32(number), buffer, arguments[2])
			guard count > 0 else { return count < 0 ? .fails(errno) : .gives(0) }
			guard isArmed else { return .gives(count) }
			// The start is the twentieth word after the name, in parts of a second.
			let line = String(decoding: UnsafeRawBufferPointer(start: buffer, count: count), as: UTF8.self)
			guard let name = line.lastIndex(of: ")") else { return .gives(count) }
			var words = line[line.index(after: name)...].split(separator: " ", omittingEmptySubsequences: false).map(String.init)
			guard words.count > 20, let start = Int(words[20]) else { return .gives(count) }
			let within = start % Self.ticks == Self.ticks - 1 ? start - 1 : start + 1
			words[20] = String(laterBySeconds ? start + Self.ticks : within)
			let changed = Array((String(line[...name]) + words.joined(separator: " ")).utf8)
			guard changed.count <= arguments[2] else { return .fails(EIO) }
			changed.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
			told += 1
			return .gives(changed.count)
		}
	}
	/// Runs the body in a room where the number of the running Core passes to another process once it is armed.
	private func succeeded(_ body: @escaping (AdministratorRoom, Fixture, Questions, Successor) throws -> Void) throws {
		for laterBySeconds in [true, false] {
			try AdministratorRoom.run(as: .sameUser) { room in
				let fixture = try Fixture(), questions = Questions()
				try fixture.writeInstalled()
				try fixture.startCore()
				questions.listen(to: fixture)
				guard let core = fixture.core else { return room.check(false, "a Core") }
				let successor = Successor(of: core, laterBySeconds: laterBySeconds)
				room.answers([.openat, .read, .close]) { successor.answer($0, $1) }
				try body(room, fixture, questions, successor)
				try fixture.remove()
			}
		}
	}

	func testANumberThatPassedOnWhileTheCodeWasAskedForIsAskedAboutNoMore() throws {
		try succeeded { room, fixture, questions, successor in
			questions.atTheCode = { successor.isArmed = true; questions.isArmed = true }
			room.check(try offMainThread { Owner.acquire(fixture.site) } == nil, "it is another process")
			room.check(successor.told > 0, "it was looked at again")
			room.equal(questions.identity, 0, "questions about the helper")
		}
	}

	func testTheSuccessorOfAHeldCoreIsShownToNobody() throws {
		try succeeded { room, fixture, questions, successor in
			guard let owner = try offMainThread({ Owner.acquire(fixture.site) }) else { return room.check(false, "a held Core") }
			fixture.forgetAsked()
			successor.isArmed = true
			questions.isArmed = true
			room.check(try offMainThread { !owner.requestRetirement() }, "it is another process")
			room.check(successor.told > 0, "it was looked at")
			room.equal(questions.code, 0, "questions about its code")
			room.equal(fixture.asked, [], "questions to launchd")
		}
	}

	/// launchd's answer brings the same request again: both callers learn that everything was given back.
	func testAnObservationGivenBackMeanwhileIsToldAsGivenBack() throws {
		let fixture = try Fixture()
		defer { XCTAssertNoThrow(try fixture.remove()) }
		try fixture.writeInstalled()
		try FileManager.default.removeItem(at: fixture.services.appendingPathComponent(Fixture.corePlist))
		let provision = try XCTUnwrap(try offMainThread { Provision.acquire(fixture.site) })
		let owner = try offMainThread { try provision.provisionAndStartCore() }
		var inner: Bool?
		fixture.instead = { _ in
			fixture.instead = { _ in nil }
			inner = owner.retireStartedObservation(forProvision: provision)
			return nil
		}
		XCTAssertTrue(try offMainThread { owner.retireStartedObservation(forProvision: provision) })
		XCTAssertEqual(inner, true)
	}
}
#endif
