// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedBootstrapDescriptorTests.swift

// ==============================================================================
// MODULE: Managed Bootstrap Descriptor Tests
// DESCRIPTION:
// The waiting file of a fresh machine's download when the system answers late,
// in parts or with a refusal, and when the numbers it held belong to others.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedBootstrapDescriptorTests: XCTestCase {
	private var folder: URL!
	private let body = Data("artifact".utf8)
	private var size: Int64 { Int64(body.count) }
	private var output: String { folder.path + "/archive" }

	override func setUpWithError() throws { folder = try makeFolder("bootstrap-descriptors-") }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func makeFolder(_ prefix: String) throws -> URL {
		let made = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
			.appendingPathComponent(prefix + UUID().uuidString)
		try FileManager.default.createDirectory(at: made, withIntermediateDirectories: false,
			attributes: [.posixPermissions: 0o700])
		return made
	}

	private func digest(_ bytes: Data) -> String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }

	private func written(_ bytes: Data? = nil) throws -> ManagedBootstrapSpool {
		let spool = try XCTUnwrap(ManagedBootstrapSpool(output: output))
		XCTAssertTrue(spool.write(bytes ?? body, remaining: { 1 }))
		return spool
	}

	private func capture() throws -> String {
		let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
		return folder.path + "/" + (try XCTUnwrap(names.first { $0.hasPrefix(".ergopti-bootstrap.") }))
	}

	/// A file outside the download's folder, opened for reading.
	private func other(_ bytes: Data) throws -> Int32 {
		let path = NSTemporaryDirectory() + "/bootstrap-other-" + UUID().uuidString
		try bytes.write(to: URL(fileURLWithPath: path))
		defer { unlink(path) }
		return Darwin.open(path, O_RDONLY)
	}

	/// The empty device, when this system refuses to flush it.
	private func unflushable() throws -> Int32 {
		let device = Darwin.open("/dev/null", O_RDWR)
		guard Darwin.fsync(device) != 0 else { Darwin.close(device); throw XCTSkip("this system flushes the empty device") }
		return device
	}

	private func makePipe() -> (read: Int32, write: Int32) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		return (ends[0], ends[1])
	}

	// MARK: - Writing

	func testASingleByteIsAWholeWrite() throws {
		let spool = try written(Data("a".utf8))
		XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: capture())), Data("a".utf8))
		XCTAssertTrue(spool.close(success: false))
	}

	/// The system takes three bytes, then the rest once its limit on the size of a file is lifted.
	func testAWriteTakenInPartsKeepsEachByteOnce() throws {
		let spool = try XCTUnwrap(ManagedBootstrapSpool(output: output))
		let previous = signal(SIGXFSZ, SIG_IGN)
		defer { signal(SIGXFSZ, previous) }
		var limit = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &limit), 0)
		let usual = limit
		limit.rlim_cur = 3
		var asked = 0
		let whole = spool.write(body) {
			asked += 1
			var now = asked == 1 ? limit : usual
			setrlimit(RLIMIT_FSIZE, &now)
			return 1
		}
		var restored = usual
		XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &restored), 0)
		XCTAssertTrue(whole)
		XCTAssertEqual(asked, 2)
		XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: capture())), body)
		_ = spool.close(success: false)
	}

	/// An older interruption is not this write's: its bytes are not written again.
	func testAnOlderInterruptionWritesNothingTwice() throws {
		let spool = try XCTUnwrap(ManagedBootstrapSpool(output: output))
		var asked = 0
		XCTAssertTrue(spool.write(body) { asked += 1; errno = EINTR; return asked < 50 ? 1 : 0 })
		XCTAssertEqual(asked, 1)
		XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: capture())), body)
		_ = spool.close(success: false)
	}

	func testAnInterruptedWriteGoesOn() throws {
		let spool = try XCTUnwrap(ManagedBootstrapSpool(output: output))
		let held = try HeldDescriptor.of(try capture()), ends = makePipe()
		defer { Darwin.close(ends.read) }
		// A full pipe makes the next write wait.
		_ = fcntl(ends.write, F_SETFL, O_NONBLOCK)
		let block = [UInt8](repeating: 0, count: 4096)
		while Darwin.write(ends.write, block, block.count) > 0 {}
		_ = fcntl(ends.write, F_SETFL, 0)
		HeldDescriptor.replace(held, by: ends.write)
		let sent = try InterruptedCall.during({ spool.write(self.body, remaining: { 1 }) }, release: {
			var drained = [UInt8](repeating: 0, count: 1 << 20)
			_ = Darwin.read(ends.read, &drained, drained.count)
		})
		XCTAssertTrue(sent)
		_ = spool.close(success: false)
	}

	// MARK: - Reading it again

	/// The bytes a pipe still holds. At its end a Mac calls it readable and Linux does not: only the number tells.
	private func waiting(in pipe: Int32) -> Int32 {
		#if os(Linux)
		let question: UInt = 0x541B
		#else
		// FIONREAD, which Swift does not import: _IOR('f', 127, int).
		let question: UInt = 0x4004_667F
		#endif
		var count: Int32 = -1
		XCTAssertEqual(ioctl(pipe, question, &count), 0)
		return count
	}

	/// A pipe takes the file's place while its bytes are read: only a pipe makes a reader wait.
	func testAnInterruptedReadGoesOn() throws {
		let spool = try written(), held = try HeldDescriptor.of(try capture()), ends = makePipe()
		let original = dup(held), bytes = body
		var asked = 0, emptied = 0
		let verified = try InterruptedCall.during({
			spool.verify(digest: self.digest(bytes), bytes: self.size) {
				asked += 1
				if asked == 2 { HeldDescriptor.replace(held, by: ends.read) }
				var look = pollfd(fd: held, events: Int16(POLLIN), revents: 0)
				if asked > 2, poll(&look, 1, 0) == 1, self.waiting(in: held) == 0 {
					emptied += 1
					if emptied == 2 { HeldDescriptor.replace(held, by: original) }
				}
				return 1
			}
		}, release: {
			_ = bytes.withUnsafeBytes { Darwin.write(ends.write, $0.baseAddress!, bytes.count) }
			Darwin.close(ends.write)
		})
		XCTAssertTrue(verified)
		_ = spool.close(success: false)
	}

	func testAnOlderInterruptionReadsNothingTwice() throws {
		let spool = try written()
		var asked = 0
		XCTAssertTrue(spool.verify(digest: digest(body), bytes: size) { asked += 1; errno = EINTR; return asked < 50 ? 1 : 0 })
		XCTAssertEqual(asked, 4)
		_ = spool.close(success: false)
	}

	/// A file that never stops growing would otherwise be read for ever.
	func testAFileThatGrowsWhileItIsReadStopsTheReadingAtOnce() throws {
		let spool = try written(), path = try capture()
		var asked = 0
		XCTAssertFalse(spool.verify(digest: digest(body), bytes: size) {
			asked += 1
			if let file = FileHandle(forWritingAtPath: path), asked < 50 { file.seekToEndOfFile(); file.write(self.body); try? file.close() }
			return asked < 50 ? 1 : 0
		})
		XCTAssertEqual(asked, 1, "its size is already another one")
		asked = 0
		let longer = Int64(try Data(contentsOf: URL(fileURLWithPath: path)).count)
		XCTAssertFalse(spool.verify(digest: digest(body), bytes: longer) {
			asked += 1
			if asked > 1, let file = FileHandle(forWritingAtPath: path), asked < 50 { file.seekToEndOfFile(); file.write(self.body); try? file.close() }
			return asked < 50 ? 1 : 0
		})
		XCTAssertEqual(asked, 2)
		asked = 0
		let longest = Int64(try Data(contentsOf: URL(fileURLWithPath: path)).count)
		XCTAssertFalse(spool.verify(digest: digest(body), bytes: longest) {
			asked += 1
			if asked > 2, let file = FileHandle(forWritingAtPath: path), asked < 50 { file.seekToEndOfFile(); file.write(self.body); try? file.close() }
			return asked < 50 ? 1 : 0
		})
		XCTAssertEqual(asked, 3, "the bytes already read count too")
		_ = spool.close(success: false)
	}

	/// Each time the bytes read are the right ones, but not those of a file of the announced size.
	func testTheSizeCountsBesideTheDigest() throws {
		for (waiting, read) in [(Data("artifact!".utf8), body), (body, Data("art".utf8))] {
			let spool = try written(waiting), held = try HeldDescriptor.of(try capture()), original = dup(held)
			var asked = 0
			XCTAssertFalse(spool.verify(digest: digest(read), bytes: size) {
				asked += 1
				if asked == 2, let file = try? self.other(read) { HeldDescriptor.replace(held, by: file) }
				if asked == 4 { HeldDescriptor.replace(held, by: dup(original)) }
				return 1
			}, "\(waiting.count) bytes waiting, \(read.count) read")
			Darwin.close(original)
			_ = spool.close(success: false)
		}
	}

	/// The name must be the waiting file's before the first byte is read and after the last.
	func testANameLostAtEitherLookRefusesTheFile() throws {
		let elsewhere = try makeFolder("bootstrap-elsewhere-")
		defer { try? FileManager.default.removeItem(at: elsewhere) }
		for (lost, found) in [(1, 2), (3, 9)] {
			let spool = try written(), held = try HeldDescriptor.of(folder.path), original = dup(held)
			var asked = 0
			XCTAssertFalse(spool.verify(digest: digest(body), bytes: size) {
				asked += 1
				if asked == lost { HeldDescriptor.replace(held, by: Darwin.open(elsewhere.path, O_RDONLY)) }
				if asked == found { HeldDescriptor.replace(held, by: dup(original)) }
				return 1
			}, "lost at \(lost)")
			HeldDescriptor.replace(held, by: original)
			XCTAssertTrue(spool.close(success: false))
		}
	}

	// MARK: - A flush the system refuses

	func testBytesThatCannotBeFlushedAreNeitherVerifiedNorPublished() throws {
		for publishes in [false, true] {
			let device = try unflushable(), spool = try written(Data())
			HeldDescriptor.replace(try HeldDescriptor.of(try capture()), by: device)
			if publishes {
				XCTAssertFalse(spool.publish(bytes: 0, remaining: { 1 }))
				XCTAssertFalse(FileManager.default.fileExists(atPath: output))
			} else {
				XCTAssertFalse(spool.verify(digest: digest(Data()), bytes: 0, remaining: { 1 }))
			}
			_ = spool.close(success: false)
		}
	}

	#if os(Linux)
	/// O_PATH, which Swift does not import: a folder opened so gives its files but refuses a flush.
	private static let pathOnly: Int32 = 0o10000000

	func testAFolderThatCannotBeFlushedIsNeitherASuccessNorClean() throws {
		let spool = try written()
		HeldDescriptor.replace(try HeldDescriptor.of(folder.path), by: Darwin.open(folder.path, Self.pathOnly | O_DIRECTORY))
		XCTAssertFalse(spool.publish(bytes: size, remaining: { 1 }))
		XCTAssertFalse(spool.close(success: false))
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
	}
	#endif

	// MARK: - Once only

	func testAFileIsPublishedOnce() throws {
		let spool = try written()
		XCTAssertTrue(spool.publish(bytes: size, remaining: { 1 }))
		XCTAssertEqual(unlink(output), 0)
		XCTAssertFalse(spool.publish(bytes: size, remaining: { 1 }))
		XCTAssertFalse(FileManager.default.fileExists(atPath: output))
		_ = spool.close(success: false)
	}

	/// After the close its two numbers may be given again, here to the very same file and folder.
	func testAClosedFileIsNeitherVerifiedNorPublished() throws {
		let spool = try written(), name = try capture(), kept = folder.path + "/kept"
		let numbers = (folder: try HeldDescriptor.of(folder.path), file: try HeldDescriptor.of(name))
		XCTAssertEqual(link(name, kept), 0)
		XCTAssertTrue(spool.close(success: false))
		XCTAssertEqual(link(kept, name), 0)
		let file = Darwin.open(name, O_RDWR), directory = Darwin.open(folder.path, O_RDONLY)
		// Above both numbers, so that neither copy closes the other's source.
		let above = max(numbers.folder, numbers.file) + 1
		let copies = (file: fcntl(file, F_DUPFD, above), folder: fcntl(directory, F_DUPFD, above))
		Darwin.close(file)
		Darwin.close(directory)
		HeldDescriptor.replace(numbers.file, by: copies.file)
		HeldDescriptor.replace(numbers.folder, by: copies.folder)
		defer { Darwin.close(numbers.file); Darwin.close(numbers.folder) }
		XCTAssertFalse(spool.verify(digest: digest(body), bytes: size, remaining: { 1 }))
		XCTAssertFalse(spool.publish(bytes: size, remaining: { 1 }))
		XCTAssertFalse(FileManager.default.fileExists(atPath: output))
	}

	/// The time is asked again before each 64 KiB: a slow disk cannot run away with it.
	func testTheTimeIsAskedBeforeEachPieceOfTheCheck() throws {
		let long = Data(repeating: 7, count: 65_536 + 1), spool = try written(long)
		var asked = 0
		// Once to begin, once for each piece and for the end of the file, once to conclude.
		XCTAssertTrue(spool.verify(digest: digest(long), bytes: Int64(long.count)) { asked += 1; return 1 })
		XCTAssertEqual(asked, 5)
		XCTAssertTrue(spool.close(success: false))
	}
}
