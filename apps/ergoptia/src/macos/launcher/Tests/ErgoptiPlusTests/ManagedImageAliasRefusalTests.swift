// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedImageAliasRefusalTests.swift

// ==============================================================================
// MODULE: Managed Image Alias Refusal Tests
// DESCRIPTION:
// What a lease on the model server's file does when it is refused, closed twice,
// written in two pieces, or when the system reports a close that failed.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedImageAliasRefusalTests: XCTestCase {
	private typealias Alias = ManagedImageAlias
	private var folder: URL!, source: Int32 = -1, identity = stat()
	private var directory: URL { folder.appendingPathComponent("runtime") }
	private var program: URL { directory.appendingPathComponent("ollama") }
	private let bytes = Data((0..<1_000).map { UInt8(truncatingIfNeeded: $0) })
	private var device: UInt64 { UInt64(UInt32(bitPattern: Int32(truncatingIfNeeded: identity.st_dev))) }
	private var inode: UInt64 { UInt64(identity.st_ino) }
	private var fingerprint: String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create()
		XCTAssertEqual(chmod(folder.path, 0o700), 0)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
		try bytes.write(to: program)
		XCTAssertEqual(chmod(program.path, 0o755), 0)
		source = Darwin.open(program.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
		XCTAssertEqual(fstat(source, &identity), 0)
	}
	override func tearDownWithError() throws {
		Darwin.close(source)
		try FileManager.default.removeItem(at: folder)
	}

	private func acquire(device: UInt64? = nil, register: (Alias) -> Void = { _ in }, progress: () throws -> Void = {}) throws -> Alias {
		try Alias.acquire(retainedSource: source, directory: directory.path, device: device ?? self.device, inode: inode,
			fingerprint: fingerprint, register: register, progress: progress)
	}
	private func admit(_ proof: ManagedImageAliasProof) throws -> Alias {
		try Alias.admit(proof: proof, directory: directory.path, device: device, inode: inode, progress: {})
	}

	/// The caller registered it before it was refused: it owns nothing by then.
	func testARefusedLeaseOwnsNothingAfterwards() throws {
		var registered: Alias?
		XCTAssertThrowsError(try acquire(device: device + 1, register: { registered = $0 }))
		let refused = try XCTUnwrap(registered)
		XCTAssertThrowsError(try refused.retire(), "nothing is left for it to remove")
		XCTAssertNoThrow(try refused.closeBorrow())
	}

	func testTheFileMustStillBeAProgramWithItsTwoNames() throws {
		let owner = try acquire()
		let proof = try XCTUnwrap(owner.proof)
		try admit(proof).closeBorrow()
		XCTAssertEqual(chmod(program.path, 0o644), 0)
		XCTAssertThrowsError(try admit(proof), "no longer a program")
		XCTAssertEqual(chmod(program.path, 0o755), 0)
		let third = folder.appendingPathComponent("third").path
		XCTAssertEqual(link(program.path, third), 0)
		XCTAssertThrowsError(try admit(proof), "a third name")
		XCTAssertEqual(unlink(third), 0)
		try admit(proof).closeBorrow()
		try owner.retire()
	}

	/// The receipt cut by a full disk is finished with the bytes that were missing, no others.
	func testAReceiptWrittenInTwoPiecesIsWhole() throws {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &former), 0)
		let was = Darwin.signal(SIGXFSZ, SIG_IGN)
		defer { _ = setrlimit(RLIMIT_FSIZE, &former); _ = Darwin.signal(SIGXFSZ, was) }
		// Two turns read the file, the third and fourth write the receipt.
		var turns = 0
		let owner = try acquire(progress: {
			turns += 1
			var limit = former
			if turns == 3 { limit.rlim_cur = 10 }
			if turns == 3 || turns == 4 { XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &limit), 0) }
		})
		XCTAssertEqual(turns, 4)
		try admit(XCTUnwrap(owner.proof)).closeBorrow()
		try owner.retire()
	}

	func testAFullDiskRefusesTheLeaseAndLeavesNothing() throws {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &former), 0)
		let was = Darwin.signal(SIGXFSZ, SIG_IGN)
		defer { _ = setrlimit(RLIMIT_FSIZE, &former); _ = Darwin.signal(SIGXFSZ, was) }
		let before = try FileManager.default.subpathsOfDirectory(atPath: folder.path)
		var turns = 0
		XCTAssertThrowsError(try acquire(progress: {
			turns += 1
			var limit = former
			limit.rlim_cur = 10
			if turns == 3 { XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &limit), 0) }
		})) { error in
			guard case .file? = error as? Alias.Failure else { return XCTFail("\(error)") }
		}
		XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &former), 0)
		XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted(), before.sorted())
	}

	#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	/// The receipt is closed once, and a close the system refused stays owed.
	func testTheReceiptIsClosedOnce() throws {
		let owner = try acquire()
		let borrowed = try admit(XCTUnwrap(owner.proof))
		var closed: [Int32] = []
		borrowed.receivingMarkerCloser = { closed.append($0); return closed.count == 1 ? Darwin.close($0) : 0 }
		try borrowed.closeBorrow()
		try borrowed.closeBorrow()
		XCTAssertEqual(closed.count, 1)
		try owner.retire()
	}

	func testARefusedCloseOfTheReceiptIsAFailedClose() throws {
		let owner = try acquire()
		let borrowed = try admit(XCTUnwrap(owner.proof))
		borrowed.receivingMarkerCloser = { _ = Darwin.close($0); return -1 }
		XCTAssertThrowsError(try borrowed.closeBorrow())
		XCTAssertThrowsError(try borrowed.closeBorrow(), "it is not forgotten")
		try owner.retire()
	}
	#endif
}
