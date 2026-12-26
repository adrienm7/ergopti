// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportChannelTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Channel Tests
// DESCRIPTION:
// The words the launcher and its administrator helper exchange about the virtual
// keyboard: one exact frame each way, over a socket that must stay the one that
// was opened, within two seconds.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportChannelTests: XCTestCase {
	private typealias Wire = OwnedVHDReportWire
	private typealias Channel = OwnedVirtualHIDDaemonReportRequestChannel
	private typealias Clock = OwnedVirtualHIDDaemonReportClock
	private let nonce = Data(1...32)
	private var folder: URL!, files = 0

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("report-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		_ = Darwin.signal(SIGPIPE, SIG_IGN)
		files = openFileCount()
	}
	override func tearDownWithError() throws {
		XCTAssertEqual(openFileCount(), files, "every file is closed")
		try FileManager.default.removeItem(at: folder)
	}

	// ====================
	// ===== The words =====
	// ====================

	private func frame(_ direction: UInt8, _ operation: UInt8, _ result: UInt8 = 0, _ fields: [UInt8] = [0, 0, 0, 0, 0]) -> Data {
		Data("EGRVHR01".utf8) + Data([direction, operation, result] + fields) + Data(count: 16) + nonce
	}

	func testEachWordHasOneExactFrame() throws {
		let words: [(UInt8, UInt8, UInt8, [UInt8])] = [
			(0, 1, 0, [0, 0, 0, 0, 0]), (0, 2, 0, [0, 0, 0, 0, 0]), (1, 1, 1, [0, 1, 0, 1, 1]), (1, 1, 1, [0, 0, 0, 0, 0]), (1, 1, 2, [0, 0, 0, 0, 0]), (1, 1, 3, [0, 0, 0, 0, 0]),
		]
		for (direction, operation, result, fields) in words {
			let bytes = try XCTUnwrap(Wire.encode(direction: direction, operation: operation, result: result, fields: fields, nonce: nonce))
			XCTAssertEqual(bytes, frame(direction, operation, result, fields))
			for expected in [nil, nonce] {
				let read = try XCTUnwrap(Wire.decode(bytes, direction: direction, nonce: expected))
				XCTAssertEqual([read.operation, read.result] + read.fields, [operation, result] + fields)
				XCTAssertEqual(read.nonce, nonce)
			}
			XCTAssertNil(Wire.decode(bytes, direction: 1 - direction))
			XCTAssertNil(Wire.decode(bytes, direction: direction, nonce: Data(2...33)), "the answer to another request")
		}
	}

	func testAWordThatIsNotExactIsNeitherSaidNorHeard() {
		let wrong: [(UInt8, UInt8, UInt8, [UInt8])] = [
			(0, 0, 0, [0, 0, 0, 0, 0]), (0, 3, 0, [0, 0, 0, 0, 0]), (0, 1, 1, [0, 0, 0, 0, 0]), (0, 1, 0, [1, 0, 0, 0, 0]), (1, 2, 1, [0, 0, 0, 0, 0]), (1, 0, 1, [0, 0, 0, 0, 0]),
			(1, 1, 0, [0, 0, 0, 0, 0]), (1, 1, 4, [0, 0, 0, 0, 0]), (1, 1, 1, [2, 0, 0, 0, 0]), (1, 1, 2, [0, 0, 1, 0, 0]), (1, 1, 3, [0, 0, 0, 0, 1]), (2, 1, 0, [0, 0, 0, 0, 0]),
		]
		for (direction, operation, result, fields) in wrong {
			XCTAssertNil(Wire.encode(direction: direction, operation: operation, result: result, fields: fields, nonce: nonce), "\(direction) \(operation) \(result) \(fields)")
			XCTAssertNil(Wire.decode(frame(direction, operation, result, fields), direction: direction), "\(direction) \(operation) \(result) \(fields)")
		}
		XCTAssertNil(Wire.encode(direction: 0, operation: 1, fields: [0, 0, 0, 0], nonce: nonce))
		for size in [0, 31, 33] { XCTAssertNil(Wire.encode(direction: 0, operation: 1, nonce: Data(repeating: 1, count: size))) }
		XCTAssertNil(Wire.encode(direction: 0, operation: 1, nonce: Data(count: 32)), "a number of zeros names nothing")
		let good = frame(0, 1)
		for index in Array(0..<8) + Array(16..<32) {
			var bytes = good; bytes[index] ^= 1
			XCTAssertNil(Wire.decode(bytes, direction: 0), "\(index)")
		}
		for bytes in [Data(), Data(good.dropLast()), good + Data([0])] { XCTAssertNil(Wire.decode(bytes, direction: 0)) }
	}

	// ====================
	// ===== The clock =====
	// ====================

	func testTheTimeIsCountedFromAMomentThatHasPassed() throws {
		let now = try XCTUnwrap(Clock.now())
		let before = ProcessInfo.processInfo.systemUptime
		while ProcessInfo.processInfo.systemUptime - before < 0.02 { usleep(LauncherTimings.testFastPoll.microseconds) }
		let passed = try XCTUnwrap(Clock.now()) - now
		XCTAssertGreaterThanOrEqual(passed, 20_000_000, "in nanoseconds")
		XCTAssertLessThan(passed, 1_000_000_000)
		XCTAssertTrue(Clock.remains(now))
		XCTAssertTrue(Clock.remains(now - 1_000_000_000))
		XCTAssertFalse(Clock.remains(now - 2_000_000_000))
		XCTAssertFalse(Clock.remains(now + 60_000_000_000), "a moment to come")
		XCTAssertFalse(Clock.remains(now, limit: 0))
		for (now, left) in [(9, false), (10, true), (14, true), (15, false), (16, false)] as [(UInt64, Bool)] {
			XCTAssertEqual(Clock.remains(10, limit: 5, now: now), left, "\(now)")
		}
		XCTAssertFalse(Clock.remains(10, limit: 5, now: nil))
		XCTAssertTrue(Clock.remains(0, now: 1_999_999_999))
		XCTAssertFalse(Clock.remains(0, now: 2_000_000_000))
	}

	// ====================
	// ===== The place =====
	// ====================

	func testTheMeetingPlaceHasOneShape() throws {
		let token = "0123456789abcdef0123456789abcdef", route = "/private/tmp/.ergopti-vhd-report-\(token)/channel.sock"
		XCTAssertTrue(Channel.validRoute(route))
		XCTAssertNotNil(Channel.address(route))
		for path in ["", "/tmp/.ergopti-vhd-report-\(token)/channel.sock", "/private/tmp/.ergopti-vhd-report-\(token)/other.sock", "/private/tmp/.ergopti-vhd-report-/channel.sock",
					 route.replacingOccurrences(of: "f/", with: "/"), route.replacingOccurrences(of: "f/", with: "ff/"), route.replacingOccurrences(of: "f/", with: "F/"),
					 route.replacingOccurrences(of: "f/", with: "g/"), route.replacingOccurrences(of: "f/", with: "`/"), route.replacingOccurrences(of: "f/", with: "://"),
					 route.replacingOccurrences(of: "9ab", with: "/ab"), route.replacingOccurrences(of: "9ab", with: ":ab"), "/private/tmp/.ergopti-vhd-report-../channel.sock"] {
			XCTAssertFalse(Channel.validRoute(path), path)
			XCTAssertNil(Channel.address(path), path)
		}
		var address = try XCTUnwrap(Channel.address(route))
		XCTAssertEqual(address.sun_family, sa_family_t(AF_UNIX))
		XCTAssertEqual(withUnsafeBytes(of: &address.sun_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }, route)
	}

	// ==========================
	// ===== A held file =====
	// ==========================

	private func opened(_ name: String) throws -> Int32 {
		let path = folder.appendingPathComponent(name).path
		let descriptor = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
		return try XCTUnwrap(descriptor >= 0 ? descriptor : nil)
	}

	func testAHeldFileIsTheOneThatWasOpened() throws {
		let held = OwnedVHDReportDescriptor(try opened("a"))
		XCTAssertFalse(held.current(), "it was not looked at yet")
		XCTAssertFalse(held.close())
		XCTAssertTrue(held.capture())
		XCTAssertTrue(held.current())
		XCTAssertNotNil(held.identity)
		XCTAssertFalse(held.retainSocketWitness(), "this is no socket")
		let other = try opened("b")
		XCTAssertEqual(dup2(other, held.number), held.number)
		XCTAssertFalse(held.current(), "its number now names another file")
		XCTAssertEqual(held.error, ESTALE)
		XCTAssertFalse(held.close(), "which is not its own to close")
		XCTAssertNotEqual(fcntl(held.number, F_GETFD), -1)
		Darwin.close(held.number); Darwin.close(other)
		let gone = OwnedVHDReportDescriptor(try opened("c"))
		XCTAssertTrue(gone.capture())
		Darwin.close(gone.number)
		XCTAssertFalse(gone.current())
		XCTAssertEqual(gone.error, EBADF)
		let never = OwnedVHDReportDescriptor(-1)
		XCTAssertFalse(never.capture())
		XCTAssertEqual(never.error, EBADF)
		let done = OwnedVHDReportDescriptor(try opened("d"))
		XCTAssertTrue(done.capture())
		XCTAssertTrue(done.close())
		XCTAssertTrue(done.closed)
		XCTAssertFalse(done.current())
		XCTAssertTrue(done.close(), "a second end closes nothing")
		XCTAssertEqual(fcntl(done.number, F_GETFD), -1)
	}

	func testTwoFilesAreTheSameByAllTheirMarks() {
		var one = stat()
		XCTAssertEqual(lstat(folder.path, &one), 0)
		XCTAssertTrue(OwnedVHDReportDescriptor.same(one, one))
		for change in [{ $0.st_dev += 1 }, { $0.st_ino += 1 }, { $0.st_uid += 1 }, { $0.st_gid += 1 }, { $0.st_mode ^= 1 }] as [(inout stat) -> Void] {
			var other = one
			change(&other)
			XCTAssertFalse(OwnedVHDReportDescriptor.same(one, other))
		}
	}

	// ==============================
	// ===== Through the socket =====
	// ==============================

	private func pair() throws -> (OwnedVHDReportDescriptor, Int32) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
		let held = OwnedVHDReportDescriptor(ends[0])
		XCTAssertTrue(held.capture())
		XCTAssertTrue(Channel.configure(held))
		XCTAssertNotEqual(fcntl(held.number, F_GETFL) & O_NONBLOCK, 0)
		return (held, ends[1])
	}
	private var incoming = Data(), started: UInt64?, refused = false
	private func read(_ held: OwnedVHDReportDescriptor, current: () -> Bool = { true }) -> Data? {
		Channel.read(fd: held, buffer: &incoming, start: &started, refused: &refused, current: current)
	}
	private func send(_ bytes: Data, _ end: Int32) { XCTAssertEqual(bytes.withUnsafeBytes { Darwin.write(end, $0.baseAddress, bytes.count) }, bytes.count) }
	private func forget() { incoming = Data(); started = nil; refused = false }

	func testAFrameIsReadWholeWhateverItsPieces() throws {
		let (held, end) = try pair()
		defer { Darwin.close(end); XCTAssertTrue(held.close()) }
		XCTAssertNil(read(held)); XCTAssertFalse(refused, "nothing came yet")
		XCTAssertNil(started)
		let whole = frame(0, 1)
		send(whole.prefix(10), end)
		XCTAssertNil(read(held))
		XCTAssertNotNil(started)
		send(whole.dropFirst(10) + frame(0, 2), end)
		XCTAssertEqual(read(held), whole)
		XCTAssertNil(started)
		XCTAssertEqual(incoming, Data())
		XCTAssertEqual(read(held), frame(0, 2), "the next one is left for the next read")
		XCTAssertFalse(refused)
	}

	func testAReadThatCannotGoOnIsRefused() throws {
		let (held, end) = try pair()
		send(frame(0, 1).prefix(10), end)
		XCTAssertNil(read(held))
		started = try XCTUnwrap(Clock.now()) - 2_000_000_000
		send(Data(count: 54), end)
		XCTAssertNil(read(held)); XCTAssertTrue(refused, "its pieces took too long")
		forget(); incoming = Data(count: 3)
		XCTAssertNil(read(held)); XCTAssertTrue(refused, "pieces without their moment")
		forget(); incoming = Data(count: 64)
		XCTAssertNil(read(held)); XCTAssertTrue(refused)
		for lost in 1...2 {
			forget()
			var asked = 0
			XCTAssertNil(read(held) { asked += 1; return asked != lost })
			XCTAssertTrue(refused, "\(lost)")
			XCTAssertEqual(incoming, Data(), "\(lost)")
		}
		forget()
		Darwin.close(end)
		while read(held) != nil || !refused {}
		XCTAssertTrue(refused, "the other side left")
		XCTAssertTrue(held.close())
		forget()
		XCTAssertNil(read(held)); XCTAssertTrue(refused)
	}

	func testAFrameIsWrittenWholeOrNotSaidToBe() throws {
		let (held, end) = try pair()
		let whole = frame(1, 1, 2)
		XCTAssertTrue(Channel.write(whole, fd: held) { true })
		var bytes = [UInt8](repeating: 0, count: 80)
		XCTAssertEqual(Darwin.read(end, &bytes, bytes.count), 64)
		XCTAssertEqual(Data(bytes.prefix(64)), whole)
		for size in [0, 63, 65] { XCTAssertFalse(Channel.write(Data(count: size), fd: held) { true }) }
		for lost in 1...3 {
			var asked = 0
			XCTAssertFalse(Channel.write(whole, fd: held) { asked += 1; return asked != lost }, "\(lost)")
		}
		// The other side reads nothing: the socket fills, then two seconds are the most it waits.
		let filler = [UInt8](repeating: 0, count: 65_536)
		while Darwin.write(held.number, filler, filler.count) > 0 {}
		let began = ProcessInfo.processInfo.systemUptime
		XCTAssertFalse(Channel.write(whole, fd: held) { true })
		let waited = ProcessInfo.processInfo.systemUptime - began
		XCTAssertGreaterThanOrEqual(waited, 1.9)
		XCTAssertLessThan(waited, 10)
		Darwin.close(end)
		XCTAssertFalse(Channel.write(whole, fd: held) { true }, "nobody is left")
		XCTAssertTrue(held.close())
		XCTAssertFalse(Channel.write(whole, fd: held) { true })
		XCTAssertFalse(Channel.configure(held))
	}
}
