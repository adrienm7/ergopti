// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedImageAliasSystemAnswerTests.swift

// ==============================================================================
// MODULE: Managed Image Alias System Answer Tests
// DESCRIPTION:
// The second name of a program and its receipt when the program changes while it is
// read, when the receipt belongs to somebody else, or when the disk refuses it.
// ==============================================================================

#if os(Linux)
import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedImageAliasSystemAnswerTests: XCTestCase {
	private typealias Alias = ManagedImageAlias
	private var folder: URL!, source: Int32 = -1, identity = stat()
	private var directory: URL { folder.appendingPathComponent("runtime") }
	private let bytes = Data((0..<1_000).map { UInt8(truncatingIfNeeded: $0) })
	private var fingerprint: String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }
	private var device: UInt64 { UInt64(UInt32(bitPattern: Int32(truncatingIfNeeded: identity.st_dev))) }
	private var names: [String] { (try? FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted()) ?? [] }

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

	private func acquire(progress: () throws -> Void = {}) throws -> Alias {
		try Alias.acquire(retainedSource: source, directory: directory.path, device: device, inode: UInt64(identity.st_ino),
			fingerprint: fingerprint, register: { _ in }, progress: progress)
	}
	private func isReceipt(_ subject: SystemSubject) -> Bool { subject.place.hasSuffix("/source.json") }

	/// The digest is that of one program: any trace of a change while it was read refuses it.
	func testAProgramThatChangesWhileItIsReadIsRefused() throws {
		let changes: [(String, (inout stat) -> Void)] = [("disk", { $0.st_dev += 1 }), ("file", { $0.st_ino += 1 }), ("size", { $0.st_size += 1 }),
			("written", { $0.st_mtim.tv_sec += 1 }), ("written by less than a second", { $0.st_mtim.tv_nsec ^= 1 }),
			("changed", { $0.st_ctim.tv_sec += 1 }), ("changed by less than a second", { $0.st_ctim.tv_nsec ^= 1 })]
		for (name, change) in changes {
			try SystemAnswer.during({ $0.give(.fstat, at: 2...2, .status(change)) }) { _ in
				XCTAssertThrowsError(try Alias.fingerprint(self.source, progress: {}), name)
			}
		}
		XCTAssertEqual(try Alias.fingerprint(source, progress: {}), fingerprint)
	}

	func testAnInterruptedReadGoesOn() throws {
		try SystemAnswer.during({ $0.give(.pread, at: 1...1, .error(EINTR)) }) { _ in
			XCTAssertEqual(try Alias.fingerprint(source, progress: {}), fingerprint)
		}
	}

	/// The name was made, its last look was not: it is no name to run, and nothing stays of it.
	func testANameNobodyCouldLookAtIsTakenBack() throws {
		let before = names
		try SystemAnswer.during({ $0.give(.fstatat, at: 1...1, when: { $0.text.hasPrefix(".ergopti-image-") }, .error(EIO)) }) { _ in
			XCTAssertThrowsError(try self.acquire())
		}
		XCTAssertEqual(names, before)
	}

	func testAnInterruptedReceiptIsWrittenWhole() throws {
		let owner = try SystemAnswer.during({ $0.give(.write, at: 1...1, when: isReceipt, .error(EINTR)) }) { _ in try acquire() }
		try Alias.admit(proof: owner.proof, directory: directory.path, device: device, inode: UInt64(identity.st_ino), progress: {}).closeBorrow()
		try owner.retire()
	}

	/// A disk with room for one byte takes one byte: the rest follows.
	func testAReceiptTheDiskTakesByteByByteIsWrittenWhole() throws {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &former), 0)
		let owner = try SystemAnswer.during({ answers in
			answers.give(.write, at: 1...1, when: isReceipt, .before { _ in
				var narrow = former
				narrow.rlim_cur = 1
				_ = setrlimit(RLIMIT_FSIZE, &narrow)
			})
			answers.give(.write, at: 2...2, when: isReceipt, .before { _ in _ = setrlimit(RLIMIT_FSIZE, &former) })
		}) { answers in
			defer { _ = setrlimit(RLIMIT_FSIZE, &former); XCTAssertEqual(answers.count(.write), 2) }
			return try acquire()
		}
		try Alias.admit(proof: owner.proof, directory: directory.path, device: device, inode: UInt64(identity.st_ino), progress: {}).closeBorrow()
		try owner.retire()
	}

	/// A disk that takes nothing says so by zero, whatever error an earlier call left.
	func testAReceiptTheDiskDoesNotTakeIsRefused() throws {
		let before = names
		try SystemAnswer.during({ $0.give(.write, at: 1...1, when: isReceipt, .value(0)) }) { _ in
			XCTAssertThrowsError(try self.acquire { errno = EINTR })
		}
		try SystemAnswer.during({ $0.give(.fsync, when: isReceipt, .error(EIO)) }) { _ in XCTAssertThrowsError(try self.acquire()) }
		XCTAssertEqual(names, before)
	}

	func testAReceiptOfSomebodyElseIsRefused() throws {
		let owner = try acquire()
		try SystemAnswer.during({ $0.give(.fstat, when: isReceipt, .status { $0.st_uid += 1 }) }) { _ in
			XCTAssertThrowsError(try Alias.admit(proof: owner.proof, directory: self.directory.path, device: self.device,
				inode: UInt64(self.identity.st_ino), progress: {}))
		}
		try owner.retire()
	}

	/// Only the receipt that was written is removed.
	func testAReceiptOnAnotherDiskIsNotRemoved() throws {
		let owner = try acquire()
		try SystemAnswer.during({ $0.give(.fstatat, when: { $0.text == "source.json" }, .status { $0.st_dev += 1 }) }) { _ in
			XCTAssertThrowsError(try owner.retire())
		}
		XCTAssertTrue(names.contains { $0.hasSuffix("/source.json") })
		try owner.retire()
	}
}
#endif
