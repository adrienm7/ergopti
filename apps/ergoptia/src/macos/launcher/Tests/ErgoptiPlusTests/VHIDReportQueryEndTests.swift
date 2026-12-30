// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportQueryEndTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Query End Tests
// DESCRIPTION:
// The downloaded helper says what it is for and ends. It may end at any moment of
// the launcher's look at it: between two reads of its answer, or while its identity
// is asked. Its answer still counts; that of a program put in its place does not.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportQueryEndTests: XCTestCase {
	private typealias Fixture = VHIDReportLauncherFixture
	private var before: Set<Int32> = []

	override func setUp() { before = openDescriptors() }
	override func tearDown() { VHIDReportFixture.close(since: before) }

	/// A pipe the helper writes, and what the launcher keeps of it.
	private func capture(maximum: Int = 128) throws -> (writer: Int32, capture: OwnedVHDReportCapture) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		XCTAssertEqual(fcntl(ends[0], F_SETFL, O_NONBLOCK), 0)
		let reader = OwnedVHDReportDescriptor(ends[0])
		XCTAssertTrue(reader.capture())
		return (ends[1], OwnedVHDReportCapture(reader, maximum: maximum))
	}
	private func write(_ text: String, to writer: Int32) { XCTAssertEqual(Darwin.write(writer, text, text.utf8.count), text.utf8.count) }

	/// The moment that was refused: nothing was there at the last look, then the helper answered and ended.
	func testAnAnswerAndAnEndSinceTheLastLookAreBothRead() throws {
		var (writer, capture) = try capture()
		XCTAssertTrue(capture.read())
		XCTAssertEqual(capture.bytes, Data())
		write(Fixture.reply + "\n", to: writer)
		Darwin.close(writer)
		XCTAssertTrue(capture.readToEnd())
		XCTAssertTrue(capture.ended)
		XCTAssertEqual(capture.bytes, Data((Fixture.reply + "\n").utf8))
		XCTAssertTrue(capture.readToEnd(), "the end is read once")
	}

	/// Something else may still hold the pipe after the helper: that is no end, and it is not waited for.
	func testAPipeStillOpenHasNoEnd() throws {
		var (writer, capture) = try capture()
		XCTAssertFalse(capture.readToEnd())
		write("abc", to: writer)
		XCTAssertFalse(capture.readToEnd())
		XCTAssertEqual(capture.bytes, Data("abc".utf8))
		Darwin.close(writer)
		XCTAssertTrue(capture.readToEnd())
	}

	func testTheLimitHoldsToTheEnd() throws {
		for (maximum, accepted) in [(3, true), (2, false), (0, false)] {
			var (writer, capture) = try capture(maximum: maximum)
			write("abc", to: writer)
			Darwin.close(writer)
			XCTAssertEqual(capture.readToEnd(), accepted, "\(maximum)")
		}
	}

	/// Runs one request whose helper is looked at a second time, once started, by `look`.
	private func run(helper text: String, look: @escaping (Fixture, pid_t) -> SecCode?) throws -> (status: Int32, asked: Int, helper: pid_t) {
		let fixture = try Fixture(root: VHIDReportFixture.folder())
		defer { XCTAssertNoThrow(try fixture.remove()) }
		try fixture.writeHelper(text)
		try XCTSkipUnless(fixture.system.isolate(), "the test program must lead its own session")
		fixture.prompted = { try $0.answer([1, 1, 1, 0, 0, 0, 0, 0], 0); return nil }
		let native = fixture.system.report.guest
		var looks = 0, helper: pid_t = 0
		fixture.system.report.guest = { [unowned fixture] process in
			guard fixture.scripts.isEmpty else { return native(process) }
			looks += 1; helper = process
			return looks == 2 ? look(fixture, process) : native(process)
		}
		let status = try offMainThread { [system = fixture.system] in
			OwnedVirtualHIDDaemonReportMainOperation.run(arguments: ["launcher", Fixture.role], in: system)
		}
		XCTAssertGreaterThanOrEqual(looks, 2)
		return (status, fixture.scripts.count, helper)
	}

	/// The helper ends while the system is asked who it is: nobody answers, but its own owner knows how it ended.
	func testAHelperThatEndsWhileItIsLookedAtIsHeard() throws {
		let word = FileManager.default.temporaryDirectory.appendingPathComponent("query-end-" + UUID().uuidString).path
		defer { XCTAssertEqual(unlink(word), 0) }
		let result = try run(helper: "while [ ! -e '\(word)' ]; do sleep 0.01; done; echo '\(Fixture.reply)'") { _, process in
			XCTAssertTrue(FileManager.default.createFile(atPath: word, contents: nil))
			for _ in 0..<1_000 where !ergopti_owned_program_observe(process).nonlive { usleep(LauncherTimings.testFastPoll.microseconds) }
			return nil
		}
		XCTAssertEqual(result.status, 0)
		XCTAssertEqual(result.asked, 1)
	}

	/// A program put in its place still runs: it is ended, whatever it said.
	func testAProgramThatTookItsPlaceIsRefused() throws {
		let result = try run(helper: "echo '\(Fixture.reply)'; exec sleep 60") { fixture, _ in
			fixture.fields[kSecCodeInfoCdHashes as String] = [Data(repeating: 9, count: 32)]
			return fixture.helperCode
		}
		XCTAssertEqual(result.status, 77)
		XCTAssertEqual(result.asked, 0)
		XCTAssertNotEqual(kill(result.helper, 0), 0, "it is not left behind")
	}
}
#endif
