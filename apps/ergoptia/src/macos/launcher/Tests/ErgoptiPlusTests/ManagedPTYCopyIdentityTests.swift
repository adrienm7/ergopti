// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYCopyIdentityTests.swift

// ==============================================================================
// MODULE: Managed PTY Copy Identity Tests
// DESCRIPTION:
// The proof that the installer's copy is still the verified one, one field at a
// time, and what happens to a copy somebody touches while it is made.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYCopyIdentityTests: XCTestCase {
	private var folder: URL!
	private var home: String { path("home") }
	private var root: String { ManagedPTYSource.root(home: home) }
	private let bytes = Data((0..<10_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
	private var digest: String { hash(bytes) }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("copy " + UUID().uuidString).resolvingSymlinksInPath()
		try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
		try bytes.write(to: URL(fileURLWithPath: path("installer.sh")))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
	private func snapshot(_ interrupted: () -> Bool = { false }) -> ManagedPTYSnapshot? {
		ManagedPTYSource.snapshot(ManagedPTYRequest(sourcePath: path("installer.sh"), sourceSHA256: digest, environment: [], timeoutMilliseconds: 1000,
			receiptPath: "/receipt", nonce: "a"), root: root, interrupted: interrupted)
	}
	private var copies: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).sorted() }
	private func look(_ descriptor: Int32) -> stat { var value = stat(); XCTAssertEqual(fstat(descriptor, &value), 0); return value }
	private func proof(_ copy: ManagedPTYSnapshot, descriptor: Int32? = nil, path: String? = nil, _ identity: stat) -> ManagedPTYSnapshot {
		ManagedPTYSnapshot(descriptor: descriptor ?? copy.descriptor, path: path ?? copy.path, directory: copy.directory, identity: identity)
	}

	// MARK: - The proof

	func testOneFieldThatDiffersIsAnotherFile() throws {
		let copy = try XCTUnwrap(snapshot())
		defer { Darwin.close(copy.descriptor) }
		XCTAssertTrue(proof(copy, copy.identity).verified(sha256: digest))
		let changes: [(String, (inout stat) -> Void)] = [
			("disk", { $0.st_dev += 1 }), ("number", { $0.st_ino += 1 }), ("size", { $0.st_size -= 1 }), ("rights", { $0.st_mode ^= 0o400 }),
			("owner", { $0.st_uid += 1 }), ("names", { $0.st_nlink += 1 }),
			("second it was written", { $0.st_mtimespec.tv_sec -= 1 }), ("fraction it was written", { $0.st_mtimespec.tv_nsec ^= 1 }),
			("second it was changed", { $0.st_ctimespec.tv_sec -= 1 }), ("fraction it was changed", { $0.st_ctimespec.tv_nsec ^= 1 }),
		]
		for (name, change) in changes {
			var identity = copy.identity
			change(&identity)
			XCTAssertFalse(proof(copy, identity).verified(sha256: digest), name)
		}
	}

	/// The name and the open file are two proofs: each must hold when the other does.
	func testTheNameAndTheOpenFileAreBothProven() throws {
		let copy = try XCTUnwrap(snapshot())
		try bytes.write(to: URL(fileURLWithPath: path("twin")))
		let twin = Darwin.open(path("twin"), O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(copy.descriptor); Darwin.close(twin) }
		XCTAssertFalse(proof(copy, descriptor: twin, copy.identity).verified(sha256: digest), "another file is open")
		XCTAssertFalse(proof(copy, path: path("twin"), copy.identity).verified(sha256: digest), "the name leads to another file")
	}

	func testOnlyAPlainFileWithOneNameIsProven() throws {
		let copy = try XCTUnwrap(snapshot())
		defer { Darwin.close(copy.descriptor) }
		XCTAssertEqual(link(copy.path, path("second")), 0)
		XCTAssertFalse(proof(copy, look(copy.descriptor)).verified(sha256: digest), "a second name")
		XCTAssertEqual(unlink(path("second")), 0)
		XCTAssertTrue(proof(copy, look(copy.descriptor)).verified(sha256: digest))
		XCTAssertEqual(mkfifo(path("fifo"), 0o600), 0)
		let fifo = Darwin.open(path("fifo"), O_RDONLY | O_NONBLOCK | O_CLOEXEC)
		defer { Darwin.close(fifo) }
		XCTAssertFalse(proof(copy, descriptor: fifo, path: path("fifo"), look(fifo)).verified(sha256: hash(Data())), "a pipe")
	}

	func testAFileThatCannotBeReadIsNotProven() throws {
		let copy = try XCTUnwrap(snapshot())
		defer { Darwin.close(copy.descriptor) }
		let writer = Darwin.open(path("installer.sh"), O_WRONLY | O_CLOEXEC)
		defer { Darwin.close(writer) }
		XCTAssertFalse(proof(copy, descriptor: writer, path: path("installer.sh"), look(writer)).verified(sha256: digest))
	}

	func testAStaleErrorNumberDoesNotRepeatAReadOfTheCopy() throws {
		let copy = try XCTUnwrap(snapshot())
		defer { Darwin.close(copy.descriptor) }
		errno = EINTR
		XCTAssertTrue(copy.verified(sha256: digest))
	}

	// MARK: - Its removal

	func testAFileOfAnotherDiskIsNotItsOwnToRemove() throws {
		let copy = try XCTUnwrap(snapshot())
		defer { Darwin.close(copy.descriptor) }
		var identity = copy.identity
		identity.st_dev += 1
		XCTAssertFalse(proof(copy, identity).remove())
		XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))
		XCTAssertTrue(copy.remove())
	}

	/// A name that cannot be looked at is not a name that is gone.
	func testACopyThatCannotBeFoundOutIsNotSaidRemoved() throws {
		let copy = try XCTUnwrap(snapshot())
		defer { Darwin.close(copy.descriptor) }
		XCTAssertFalse(ManagedPTYSnapshot(descriptor: copy.descriptor, path: path("installer.sh") + "/below", directory: path("nowhere"),
			identity: copy.identity).remove())
	}

	// MARK: - While it is made

	func testASourceCutWhileItIsCopiedIsRefusedAtOnce() throws {
		var asked = 0
		XCTAssertNil(snapshot {
			asked += 1
			if asked == 1 { XCTAssertEqual(truncate(self.path("installer.sh"), 0), 0) }
			errno = EINTR
			return asked > 50
		})
		XCTAssertEqual(asked, 1, "the end of the file is not an interruption")
	}

	/// The last look at the owner's wish comes between the writer and the reader of the copy.
	func testACopyTouchedBeforeItIsOpenedAgainIsRefused() throws {
		let other = Data(bytes.reversed())
		let changes: [(String, (String) throws -> Void)] = [
			("a second name", { XCTAssertEqual(link($0, self.path("second")), 0) }),
			("other bytes of the same length", { place in
				XCTAssertEqual(chmod(place, 0o600), 0)
				let file = try FileHandle(forWritingTo: URL(fileURLWithPath: place))
				try file.write(contentsOf: other)
				try file.close()
				XCTAssertEqual(chmod(place, 0o400), 0)
			}),
		]
		for (name, change) in changes {
			let files = steadyOpenFileCount()
			var failure: Error?, done = false
			XCTAssertNil(snapshot {
				guard !done, let copy = self.copies.first.map({ self.root + "/" + $0 + "/installer.sh" }),
					(try? Data(contentsOf: URL(fileURLWithPath: copy))) == self.bytes else { return false }
				done = true
				do { try change(copy) } catch { failure = error }
				return false
			}, name)
			XCTAssertTrue(done, name)
			XCTAssertNil(failure, name)
			XCTAssertEqual(copies, [], name)
			assertOpenFiles(comeBackTo: files, name)
			unlink(path("second"))
		}
	}

	/// The error an earlier guardian's absence left behind says nothing about the next one.
	func testACopyOfALivingGuardianIsKeptAmongThoseOfTheDead() throws {
		XCTAssertNotNil(snapshot().map { Darwin.close($0.descriptor); return $0.remove() })
		let gone = Process(), living = Process()
		gone.executableURL = URL(fileURLWithPath: "/bin/sh")
		gone.arguments = ["-c", "exit 0"]
		try gone.run()
		gone.waitUntilExit()
		living.executableURL = URL(fileURLWithPath: "/bin/sleep")
		living.arguments = ["60"]
		try living.run()
		defer { kill(living.processIdentifier, SIGKILL); living.waitUntilExit() }
		var kept: [String] = []
		for index in 0..<20 {
			for process in [gone, living] {
				let name = "op.\(process.processIdentifier).\(index)"
				try FileManager.default.createDirectory(atPath: root + "/" + name, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
				if process === living { kept.append(name) }
			}
		}
		ManagedPTYSource.sweepStale(root: root)
		XCTAssertEqual(copies, kept.sorted())
	}

	// MARK: - Its writer

	/// An interruption after half of a text is not its end, and the half is not written twice.
	func testATextWrittenInPiecesIsWhole() throws {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		let text = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 / 256 ^ $0) }), over = DispatchSemaphore(value: 0)
		var heard = Data()
		let (reader, writer) = (ends[0], ends[1])
		let written = try InterruptedCall.during { () -> Bool in
			defer { Darwin.close(writer) }
			return ManagedPTYWorker.write(text, to: writer)
		} release: {
			Thread.detachNewThread {
				var part = [UInt8](repeating: 0, count: 65_536)
				while case let count = Darwin.read(reader, &part, part.count), count > 0 { heard.append(contentsOf: part.prefix(count)) }
				over.signal()
			}
		}
		over.wait()
		Darwin.close(reader)
		XCTAssertTrue(written)
		XCTAssertTrue(heard == text, "\(heard.count) of \(text.count)")
	}
}
