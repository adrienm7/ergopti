// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedImageAliasDescriptorTests.swift

// ==============================================================================
// MODULE: Managed Image Alias Descriptor Tests
// DESCRIPTION:
// The receipt of a borrowed program: held under the first descriptor, written one
// byte alone, and written once whatever error an earlier call left behind.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedImageAliasDescriptorTests: XCTestCase {
	private typealias Alias = ManagedImageAlias
	private var folder: URL!, source: Int32 = -1, identity = stat()
	private var directory: URL { folder.appendingPathComponent("runtime") }
	private let bytes = Data((0..<1_000).map { UInt8(truncatingIfNeeded: $0) })
	private var device: UInt64 { UInt64(UInt32(bitPattern: Int32(truncatingIfNeeded: identity.st_dev))) }
	private var inode: UInt64 { UInt64(identity.st_ino) }

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create()
		XCTAssertEqual(chmod(folder.path, 0o700), 0)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
		let program = directory.appendingPathComponent("ollama")
		try bytes.write(to: program)
		XCTAssertEqual(chmod(program.path, 0o755), 0)
		source = Darwin.open(program.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
		XCTAssertEqual(fstat(source, &identity), 0)
	}
	override func tearDownWithError() throws {
		Darwin.close(source)
		try FileManager.default.removeItem(at: folder)
	}

	/// Two turns read the file, the next ones write the receipt.
	private func acquire(_ turn: @escaping (Int) -> Void) throws -> Alias {
		var turns = 0
		let fingerprint = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
		return try Alias.acquire(retainedSource: source, directory: directory.path, device: device, inode: inode,
			fingerprint: fingerprint, register: { _ in }, progress: { turns += 1; turn(turns) })
	}
	private func use(_ owner: Alias) throws {
		try Alias.admit(proof: XCTUnwrap(owner.proof), directory: directory.path, device: device, inode: inode, progress: {}).closeBorrow()
	}

	func testAReceiptHeldAtZeroIsRemovedAndClosed() throws {
		openSystemQueues()
		let before = try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted()
		let saved = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10)
		defer { dup2(saved, STDIN_FILENO); Darwin.close(saved) }
		let owner = try acquire { if $0 == 2 { Darwin.close(STDIN_FILENO) } }
		XCTAssertGreaterThanOrEqual(fcntl(0, F_GETFD), 0, "the receipt was given the first descriptor")
		try owner.retire()
		XCTAssertEqual(fcntl(0, F_GETFD), -1)
		XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted(), before)
	}

	/// A nearly full disk may take one byte only: the rest follows it.
	func testAReceiptBegunByOneByteIsWhole() throws {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &former), 0)
		let was = Darwin.signal(SIGXFSZ, SIG_IGN)
		defer { _ = setrlimit(RLIMIT_FSIZE, &former); _ = Darwin.signal(SIGXFSZ, was) }
		let owner = try acquire { turn in
			var limit = former
			if turn == 3 { limit.rlim_cur = 1 }
			if turn == 3 || turn == 4 { XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &limit), 0) }
		}
		try use(owner)
		try owner.retire()
	}

	func testAStaleErrorNumberDoesNotWriteTheReceiptTwice() throws {
		let owner = try acquire { _ in errno = EINTR }
		try use(owner)
		try owner.retire()
	}

	/// The owner's turn comes before each piece of 64 KiB and before the end, so its deadline is asked that often.
	func testTheOwnersTurnComesBeforeEachPiece() throws {
		let large = folder.appendingPathComponent("large")
		try Data(count: 65_537).write(to: large)
		let descriptor = Darwin.open(large.path, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(descriptor) }
		var turns = 0
		_ = try Alias.fingerprint(descriptor) { turns += 1 }
		XCTAssertEqual(turns, 3)
	}
}
