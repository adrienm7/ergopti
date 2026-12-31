// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportCaptureTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Capture Tests
// DESCRIPTION:
// One look at what the downloaded helper wrote: it reads only the pipe it was
// given, a small part at a time, and tells « nothing yet » from « it cannot be
// read ».
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportCaptureTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private var open: Set<Int32> = []

	private var former: sig_t?

	override func setUp() { former = Darwin.signal(SIGPIPE, SIG_IGN) }
	override func tearDown() {
		for number in open { Darwin.close(number) }
		open = []
		_ = Darwin.signal(SIGPIPE, former)
	}

	private func ends(waits: Bool = false) -> (reader: Int32, writer: Int32) {
		let ends = Desk.pipe()
		open.formUnion([ends.reader, ends.writer])
		if !waits { XCTAssertEqual(fcntl(ends.reader, F_SETFL, O_NONBLOCK), 0) }
		return ends
	}
	private func shut(_ number: Int32) { open.remove(number); XCTAssertEqual(Darwin.close(number), 0) }
	private func put(_ bytes: Data, to writer: Int32) { XCTAssertEqual(bytes.withUnsafeBytes { Darwin.write(writer, $0.baseAddress, $0.count) }, bytes.count) }
	private func capture(_ number: Int32, maximum: Int = 1_000) -> OwnedVHDReportCapture {
		let reader = OwnedVHDReportDescriptor(number)
		XCTAssertTrue(reader.capture())
		return OwnedVHDReportCapture(reader, maximum: maximum)
	}

	/// Once the end was read there is nothing more to look at: the pipe may be closed meanwhile.
	func testAnEndThatWasReadStaysTrue() {
		let (reader, writer) = ends()
		var capture = capture(reader)
		shut(writer)
		XCTAssertTrue(capture.read()); XCTAssertTrue(capture.ended)
		shut(reader)
		XCTAssertTrue(capture.read()); XCTAssertTrue(capture.ended)
		XCTAssertEqual(capture.bytes, Data())
	}

	/// Another file came under the number of the pipe: not one of its bytes is taken.
	func testAnotherPipeUnderTheSameNumberIsNotRead() {
		let (reader, _) = ends(), other = ends()
		var capture = capture(reader)
		put(Data("foreign".utf8), to: other.writer)
		Desk.replace(reader, by: other.reader)
		XCTAssertFalse(capture.read())
		XCTAssertEqual(capture.bytes, Data()); XCTAssertFalse(capture.ended)
		var bytes = [UInt8](repeating: 0, count: 16)
		XCTAssertEqual(Darwin.read(other.reader, &bytes, bytes.count), 7, "they are all still there")
	}

	/// The same, while the look is waiting for the first byte.
	func testAPipeReplacedDuringTheLookIsRefused() {
		let (reader, writer) = ends(waits: true), other = ends()
		let done = DispatchSemaphore(value: 0), first = capture(reader)
		var answer = true, kept = Data([1])
		Thread.detachNewThread {
			var capture = first
			answer = capture.read(); kept = capture.bytes
			done.signal()
		}
		usleep(LauncherTimings.testGuardianRetireSettle.microseconds)
		Desk.replace(reader, by: other.reader)
		_ = Darwin.write(writer, "late", 4)
		XCTAssertEqual(done.wait(timeout: .now() + 10), .success)
		XCTAssertFalse(answer)
		XCTAssertEqual(kept, Data())
	}

	func testOneLookTakesOneSmallPart() {
		let (reader, writer) = ends(), text = Data((0..<200).map { UInt8($0) })
		var capture = capture(reader)
		put(text, to: writer)
		XCTAssertTrue(capture.read()); XCTAssertEqual(capture.bytes, text.prefix(128))
		XCTAssertTrue(capture.read()); XCTAssertEqual(capture.bytes, text)
		XCTAssertTrue(capture.read(), "nothing more yet"); XCTAssertFalse(capture.ended)
	}

	/// The limit is for all the looks together, not for each.
	func testAllThatWasReadCountsForTheLimit() {
		let (reader, writer) = ends()
		var capture = capture(reader, maximum: 10)
		put(Data(count: 6), to: writer); XCTAssertTrue(capture.read())
		put(Data(count: 5), to: writer); XCTAssertFalse(capture.read())
		XCTAssertEqual(capture.bytes, Data(count: 6))
	}

	/// A signal that cuts the look is « nothing yet »: the helper is not refused for it.
	func testAnInterruptedLookIsNotARefusal() throws {
		let (reader, writer) = ends(waits: true)
		var capture = capture(reader)
		let first = capture
		XCTAssertTrue(try Desk.interrupting { var capture = first; return capture.read() && capture.bytes.isEmpty && !capture.ended })
		put(Data("abc".utf8), to: writer)
		XCTAssertTrue(capture.read())
		XCTAssertEqual(capture.bytes, Data("abc".utf8))
	}

	/// A folder is a file that is there and that cannot be read.
	func testWhatCannotBeReadIsARefusal() throws {
		let folder = Darwin.open(FileManager.default.temporaryDirectory.path, O_RDONLY | O_DIRECTORY)
		XCTAssertGreaterThan(folder, STDERR_FILENO)
		open.insert(folder)
		var capture = capture(folder)
		XCTAssertFalse(capture.read())
		XCTAssertFalse(capture.ended); XCTAssertEqual(capture.bytes, Data())
	}
}
#endif
