// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportWireDefaultsTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Wire And Defaults Tests
// DESCRIPTION:
// What the launcher and its administrator helper trust on a real Mac, the exact
// words and places they accept, the time they allow, and what is kept of the
// downloaded helper's own two pipes.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportWireDefaultsTests: XCTestCase {
	private typealias Wire = OwnedVHDReportWire
	private typealias Channel = OwnedVirtualHIDDaemonReportRequestChannel
	private typealias Clock = OwnedVirtualHIDDaemonReportClock
	private var before: Set<Int32> = []
	override func setUp() { before = openDescriptors(); _ = Darwin.signal(SIGPIPE, SIG_IGN) }
	override func tearDown() { VHIDReportFixture.close(since: before) }

	func testARealMacIsAskedByTheAdministratorInTheFixedPlaces() throws {
		let system = OwnedVHDReportSystem()
		XCTAssertEqual(system.administrator, 0, "root owns the stage, the vendor's files and the helper's end")
		XCTAssertTrue(system.protected)
		XCTAssertEqual(system.meetings, "/private/tmp")
		XCTAssertEqual(system.patience, .seconds(120))
		XCTAssertEqual(system.vendor.folder, "")
		XCTAssertEqual(system.vendor.endpoint, "/Library/Application Support/org.pqrs/tmp/rootonly/karabiner_virtual_hid_device_service.sock")
		XCTAssertEqual(system.vendor.information, OwnedVirtualHIDDaemonReportReference.daemon + "/Contents/Info.plist")
		XCTAssertNotNil(system.guest(getpid()), "a running process has its code")
		XCTAssertEqual(setenv("ERGOPTI_VHD_REPORT_ROUTE", "the place", 1), 0)
		defer { unsetenv("ERGOPTI_VHD_REPORT_ROUTE") }
		XCTAssertEqual(system.route(), "the place", "the name the administrator's shell gives the place")
	}

	func testAProgramThatSecurityRefusesHasNoImage() throws {
		let fixture = try VHIDReportFixture()
		defer { XCTAssertNoThrow(try fixture.remove()) }
		var system = fixture.system
		let code = try XCTUnwrap(system.guest(getpid()))
		XCTAssertNotNil(system.image(code, .launcher))
		let answer = system.surroundings.system.staticCode
		system.surroundings.system.staticCode = { (errSecCSReqFailed, answer($0).1) }
		XCTAssertNil(system.image(code, .launcher), "a refusal is not overlooked for the file that came with it")
	}

	private func frame(_ direction: UInt8, _ operation: UInt8, _ result: UInt8, _ nonce: Data) -> Data {
		Data("EGRVHR01".utf8) + Data([direction, operation, result, 0, 0, 0, 0, 0]) + Data(count: 16) + nonce
	}

	func testAFrameSaysItsOwnDirection() {
		let nonce = Data(1...32)
		XCTAssertNil(Wire.decode(frame(1, 1, 0, nonce), direction: 0), "a word of the helper is not a request")
		XCTAssertNil(Wire.decode(frame(2, 1, 2, nonce), direction: 2), "there are two directions")
		XCTAssertNotNil(Wire.decode(frame(0, 1, 0, Data([9]) + Data(count: 31)), direction: 0), "any byte of the number names the request")
	}

	func testTheTimeIsTheMonotonicClockInNanoseconds() throws {
		func kernel() -> UInt64 {
			var value = timespec()
			XCTAssertEqual(clock_gettime(CLOCK_MONOTONIC, &value), 0)
			return UInt64(value.tv_sec) * 1_000_000_000 + UInt64(value.tv_nsec)
		}
		// A second at least since the start, so that a wrong scale shows.
		while kernel() < 1_000_000_000 { usleep(LauncherTimings.testFastPoll.microseconds) }
		for _ in 0..<100 {
			let first = kernel(), now = try XCTUnwrap(Clock.now()), last = kernel()
			XCTAssertGreaterThanOrEqual(now, first)
			XCTAssertLessThanOrEqual(now, last)
		}
	}

	func testAPlaceWithAnotherBeginningOrEndIsNotTheMeeting() {
		let token = "0123456789abcdef0123456789abcdef"
		XCTAssertTrue(Channel.validRoute("/private/tmp/.ergopti-vhd-report-\(token)/channel.sock"))
		for path in ["/private/tmq/.ergopti-vhd-report-\(token)/channel.sock", "/private/tmp/.ergopti-vhd-repors-\(token)/channel.sock",
					 "/private/tmp/.ergopti-vhd-report-\(token)/channel.sork", "/private/tmp/.ergopti-vhd-report-\(token)/chbnnel.sock"] {
			XCTAssertFalse(Channel.validRoute(path), path)
		}
	}

	/// A socket address holds only so many bytes: the longest that fits is used, one more is refused.
	func testThePlaceFillsTheAddressAndNoMore() throws {
		let room = MemoryLayout.size(ofValue: sockaddr_un().sun_path), tail = "/.ergopti-vhd-report-0123456789abcdef0123456789abcdef/channel.sock"
		let meetings = "/" + String(repeating: "m", count: room - tail.utf8.count - 2)
		let address = try XCTUnwrap(Channel.address(meetings + tail, in: meetings))
		XCTAssertEqual(Int(address.sun_len), MemoryLayout<sockaddr_un>.size)
		XCTAssertNil(Channel.address(meetings + "m" + tail, in: meetings + "m"))
	}

	// ===============================
	// ===== Held files =====
	// ===============================

	private func held(_ descriptor: Int32, socket: Bool = false) throws -> OwnedVHDReportDescriptor {
		OwnedVHDReportDescriptor(try XCTUnwrap(descriptor >= 0 ? descriptor : nil), socket: socket)
	}
	private func file() throws -> Int32 { open("/dev/null", O_RDONLY | O_CLOEXEC) }

	func testAFileIsNoSocket() throws {
		let wrong = try held(file(), socket: true)
		XCTAssertFalse(wrong.capture())
		XCTAssertNotEqual(wrong.error, 0, "why it was refused is kept")
		XCTAssertFalse(wrong.current())
	}

	func testAHeldFileThatWasClosedStaysClosed() throws {
		let one = try held(file())
		XCTAssertTrue(one.capture())
		let copy = dup(one.number)
		XCTAssertTrue(one.close())
		XCTAssertEqual(dup2(copy, one.number), one.number)
		XCTAssertFalse(one.current(), "the same file under the same number is not held any more")
		Darwin.close(one.number); Darwin.close(copy)
	}

	func testALossThatWasSeenIsNotForgotten() throws {
		let one = try held(file())
		XCTAssertTrue(one.capture())
		let copy = dup(one.number), other = open("/dev/zero", O_RDONLY | O_CLOEXEC)
		XCTAssertEqual(dup2(other, one.number), one.number)
		XCTAssertFalse(one.current())
		XCTAssertEqual(dup2(copy, one.number), one.number)
		XCTAssertFalse(one.current(), "it was another file meanwhile")
		Darwin.close(one.number); Darwin.close(copy); Darwin.close(other)
	}

	func testASocketHasOneWitnessWhichIsOwedToo() throws {
		let early = try held(Darwin.socket(AF_UNIX, SOCK_STREAM, 0), socket: true)
		XCTAssertFalse(early.retainSocketWitness(), "it was not looked at yet")
		XCTAssertTrue(early.capture())
		XCTAssertTrue(early.current(), "asking too early took nothing from it")
		let opened = openDescriptors()
		XCTAssertTrue(early.retainSocketWitness())
		let witness = openDescriptors().subtracting(opened)
		XCTAssertEqual(witness.count, 1)
		XCTAssertFalse(early.retainSocketWitness(), "one is enough")
		XCTAssertEqual(openDescriptors().subtracting(opened), witness)
		XCTAssertEqual(Darwin.close(try XCTUnwrap(witness.first)), 0)
		XCTAssertFalse(early.close())
		XCTAssertFalse(early.close(), "a witness that could not be closed stays owed")
	}

	private func pair() throws -> (OwnedVHDReportDescriptor, Int32) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
		let one = try held(ends[0])
		XCTAssertTrue(one.capture())
		XCTAssertTrue(Channel.configure(one))
		return (one, ends[1])
	}
	private func send(_ bytes: Data, _ end: Int32) { XCTAssertEqual(bytes.withUnsafeBytes { Darwin.write(end, $0.baseAddress, bytes.count) }, bytes.count) }

	func testTheTwoSecondsRunFromTheFirstPiece() throws {
		let (one, end) = try pair()
		let whole = frame(0, 1, 0, Data(1...32))
		var buffer = Data(), start: UInt64?, refused = false
		send(whole.prefix(10), end)
		XCTAssertNil(Channel.read(fd: one, buffer: &buffer, start: &start, refused: &refused) { true })
		let first = try XCTUnwrap(Clock.now()) - 1_000_000_000
		start = first
		send(whole.dropFirst(10).prefix(10), end)
		XCTAssertNil(Channel.read(fd: one, buffer: &buffer, start: &start, refused: &refused) { true })
		XCTAssertEqual(start, first, "a later piece gives no more time")
		XCTAssertFalse(refused)
		Darwin.close(end)
	}

	func testAFrameCompletedTooLateIsNotHeard() throws {
		let (one, end) = try pair()
		let whole = frame(0, 1, 0, Data(1...32))
		let began = try XCTUnwrap(Clock.now())
		var buffer = Data(whole.prefix(10)), start: UInt64? = began, refused = false
		send(Data(whole.dropFirst(10)), end)
		var asked = 0
		let heard = Channel.read(fd: one, buffer: &buffer, start: &start, refused: &refused) {
			asked += 1
			// The second look comes after the bytes are read: the time runs out there.
			while asked == 2 && Clock.remains(began) { usleep(LauncherTimings.testFastPoll.microseconds) }
			return true
		}
		XCTAssertNil(heard)
		XCTAssertEqual(buffer.count, 64)
		Darwin.close(end)
	}

	// ========================================
	// ===== The downloaded helper's pipes =====
	// ========================================

	private func capture(_ reader: Int32) throws -> OwnedVHDReportCapture {
		let one = try held(reader)
		XCTAssertTrue(one.capture())
		return OwnedVHDReportCapture(one, maximum: 128)
	}
	private func ends() -> [Int32] {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		XCTAssertEqual(fcntl(ends[0], F_SETFL, O_NONBLOCK), 0)
		return ends
	}

	func testOneByteIsAnAnswerNotAnEnd() throws {
		let ends = ends()
		var answer = try capture(ends[0])
		XCTAssertEqual(Darwin.write(ends[1], "a", 1), 1)
		XCTAssertTrue(answer.read())
		XCTAssertFalse(answer.ended)
		XCTAssertEqual(answer.bytes, Data("a".utf8))
		Darwin.close(ends[1])
		XCTAssertTrue(answer.read())
		XCTAssertTrue(answer.ended)
		XCTAssertTrue(answer.reader.close())
		XCTAssertTrue(answer.read(), "an end that was read stays read")
		XCTAssertEqual(answer.bytes, Data("a".utf8))
	}

	func testAPipeThatIsNotHeldOrCannotBeReadIsRefused() throws {
		let ends = ends()
		var unknown = OwnedVHDReportCapture(try held(ends[0]), maximum: 128)
		XCTAssertEqual(Darwin.write(ends[1], "a", 1), 1)
		XCTAssertFalse(unknown.read(), "it was not looked at")
		XCTAssertEqual(unknown.bytes, Data())
		var folder = try capture(open("/tmp", O_RDONLY | O_CLOEXEC))
		XCTAssertFalse(folder.read(), "a folder is not read")
		Darwin.close(ends[0]); Darwin.close(ends[1])
	}
}
#endif
