// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageLogCaptureEdgeTests.swift

// ==============================================================================
// MODULE: Suspended Image Log Capture Edge Tests
// DESCRIPTION:
// The pipes that keep the local AI engine's words: how much one turn reads, the
// first failure that is kept, the pipes that cannot be made, and a sink whose
// unfinished write is never tried again.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageLogCaptureEdgeTests: XCTestCase {
	private var folder: URL!

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func capture(sink: LoggerRecordSink = LoggerRecordSink(),
		close: @escaping (Int32) -> Int32 = { Darwin.close($0) }) -> SuspendedImageLogCapture {
		let value = SuspendedImageLogCapture(directory: folder.path, sink: sink, closeOperation: close)
		XCTAssertEqual(value.setupError, 0)
		return value
	}
	private func write(_ data: Data, _ descriptor: Int32) {
		XCTAssertEqual(data.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, data.count) }, data.count)
	}
	private func write(_ text: String, _ descriptor: Int32) { write(Data(text.utf8), descriptor) }
	private func logged() throws -> [String] {
		try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted().flatMap {
			try String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8).split(separator: "\n").map { line in
				String(line.drop(while: { $0 != "]" }).dropFirst(2))
			}
		}
	}
	private func finish(_ value: SuspendedImageLogCapture) {
		value.closeWriters()
		XCTAssertTrue(value.settleAfterRetirement())
	}

	func testEachStreamHasAPipeOfItsOwnThatNoOtherProgramInherits() {
		let value = capture()
		let reads = value.readDescriptors, writes = [value.outputDescriptor, value.errorDescriptor]
		XCTAssertEqual(reads.count, 2)
		XCTAssertEqual(Set(reads + writes).count, 4)
		for descriptor in reads + writes { XCTAssertEqual(fcntl(descriptor, F_GETFD) & FD_CLOEXEC, FD_CLOEXEC) }
		for descriptor in reads { XCTAssertNotEqual(fcntl(descriptor, F_GETFL) & O_NONBLOCK, 0) }
		value.closeWriters()
		XCTAssertEqual([value.outputDescriptor, value.errorDescriptor], [-1, -1])
		value.drain()
		XCTAssertEqual(value.readDescriptors, [], "nothing is left to watch")
		XCTAssertTrue(value.settleAfterRetirement())
	}

	/// One turn of the guardian reads sixteen kilobytes of a stream, no more and no less.
	func testOneTurnReadsABoundedAmount() throws {
		for (length, kept) in [(16_384, 1), (16_385, 0)] {
			let value = capture()
			write(String(repeating: "a", count: length - 1) + "\n", value.outputDescriptor)
			value.drain()
			XCTAssertEqual(try logged().count, kept, "\(length) bytes after one turn")
			value.drain()
			XCTAssertEqual(try logged().count, 1, "\(length) bytes after two turns")
			finish(value)
			for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
				try FileManager.default.removeItem(at: folder.appendingPathComponent(name))
			}
		}
	}

	func testAByteThatComesAloneIsKept() throws {
		let value = capture()
		write("x", value.outputDescriptor); value.drain()
		write("\n", value.outputDescriptor); value.drain()
		XCTAssertEqual(try logged(), ["x"])
		finish(value)
	}

	/// The first failure stands: what follows it is neither kept nor renames it.
	func testNothingIsKeptAfterTheFirstFailure() throws {
		let value = capture()
		write("held back", value.errorDescriptor); value.drain()
		write(Data([0xff, 10]), value.outputDescriptor); value.drain()
		XCTAssertEqual(value.writeError, EILSEQ)
		for _ in 0..<14 { write(String(repeating: "y", count: 4_096), value.outputDescriptor); value.drain() }
		XCTAssertEqual(value.writeError, EILSEQ)
		finish(value)
		XCTAssertEqual(try logged(), [])
	}

	/// A line may be as long as the log allows while its end is awaited, not one byte longer.
	func testALineLongerThanTheLogAllowsIsRefused() {
		let value = capture()
		for _ in 0..<12 { write(String(repeating: "a", count: 4_096), value.outputDescriptor); value.drain() }
		XCTAssertEqual(LoggerRecordSink.maximumLineBytes, 12 * 4_096)
		XCTAssertEqual(value.writeError, 0)
		write("a", value.outputDescriptor); value.drain()
		XCTAssertEqual(value.writeError, EOVERFLOW)
		finish(value)
	}

	/// A stream that cannot be read is a failure, never its end.
	func testAStreamThatCannotBeReadNeverSettles() throws {
		for earlier in [false, true] {
			let value = capture()
			if earlier { write(Data([0xff, 10]), value.errorDescriptor); value.drain() }
			let read = value.readDescriptors[0]
			let saved = fcntl(read, F_DUPFD_CLOEXEC, 10), unreadable = open("/dev/null", O_WRONLY | O_CLOEXEC)
			XCTAssertEqual(dup2(unreadable, read), read)
			value.drain()
			XCTAssertEqual(value.writeError, earlier ? EILSEQ : EBADF)
			value.closeWriters()
			XCTAssertFalse(value.settleAfterRetirement())
			XCTAssertEqual(dup2(saved, read), read)
			Darwin.close(saved); Darwin.close(unreadable)
			XCTAssertTrue(value.settleAfterRetirement())
		}
	}

	func testARefusedCloseWithoutAReasonIsStillARefusal() {
		let value = capture(close: { _ = Darwin.close($0); errno = 0; return -1 })
		value.closeWriters()
		XCTAssertEqual(value.closeError, EIO)
		XCTAssertFalse(value.settleAfterRetirement())
	}

	/// With no room for a pipe, the reason is the system's own.
	func testNoRoomForAPipeIsSaidWithTheSystemsReason() {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		var reasons: [Int32] = []
		for room in 0..<8 {
			var small = former, fillers: [Int32] = []
			small.rlim_cur = 256
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &small), 0)
			while true {
				let descriptor = open("/dev/null", O_RDONLY | O_CLOEXEC)
				if descriptor < 0 { break }
				fillers.append(descriptor)
			}
			for _ in 0..<min(room, fillers.count) { Darwin.close(fillers.removeLast()) }
			let value = SuspendedImageLogCapture(directory: folder.path)
			for descriptor in fillers { Darwin.close(descriptor) }
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
			reasons.append(value.setupError)
			value.closeWriters()
		}
		XCTAssertTrue(reasons.contains(EMFILE), "\(reasons)")
		XCTAssertTrue(reasons.allSatisfy { [0, EIO, EMFILE].contains($0) }, "\(reasons)")
	}

	/// A write left half done at the end stays owed: no later call settles it.
	func testASettlementThatFailedIsNeverTriedAgain() throws {
		var writes = 0, truncations = 0
		let sink = LoggerRecordSink(
			writeOperation: { descriptor, bytes, count in
				writes += 1
				if writes == 1 { return Darwin.write(descriptor, bytes, 1) }
				errno = EIO; return -1
			},
			truncateOperation: { descriptor, size in
				truncations += 1
				if truncations <= 2 { errno = EIO; return -1 }
				return Darwin.ftruncate(descriptor, size)
			})
		let value = capture(sink: sink)
		write("line\n", value.outputDescriptor)
		value.closeWriters()
		XCTAssertFalse(value.settleAfterRetirement())
		XCTAssertEqual(value.writeError, EIO)
		XCTAssertFalse(value.settleAfterRetirement())
		XCTAssertFalse(value.settled)
		XCTAssertTrue(sink.settleOwnedResources(), "only the test settles the debt it made")
	}
}
