// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYLostDescriptorTests.swift

// ==============================================================================
// MODULE: Managed PTY Lost Descriptor Tests
// DESCRIPTION:
// An installer's copy and its guardian when what is open is no longer what it was:
// a source that turns into a folder, a copy rewritten before it is proven, a control
// socket that answers nothing but errors, and one that is full.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYLostDescriptorTests: XCTestCase {
	private var folder: URL!
	private var source: String { path("installer.sh") }
	private var root: String { ManagedPTYSource.root(home: path("home")) }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("lost " + UUID().uuidString).resolvingSymlinksInPath()
		try FileManager.default.createDirectory(atPath: path("home"), withIntermediateDirectories: true)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
	/// A copy of `bytes`, asked under the digest of `expected`; `turn` is given the number of each question.
	private func snapshot(_ bytes: Data, expected: Data? = nil, _ turn: (Int) -> Bool) throws -> ManagedPTYSnapshot? {
		try bytes.write(to: URL(fileURLWithPath: source))
		let request = ManagedPTYRequest(sourcePath: source, sourceSHA256: hash(expected ?? bytes), environment: [], timeoutMilliseconds: 1000,
			receiptPath: "/receipt", nonce: "a")
		var asked = 0
		return ManagedPTYSource.snapshot(request, root: root) {
			asked += 1
			return turn(asked)
		}
	}

	// MARK: - The copy

	/// Its owner is asked before each piece of 4 KiB, before the last look and before it is handed over.
	func testItsOwnerIsAskedBeforeEachPiece() throws {
		var asked = 0
		let copy = try XCTUnwrap(snapshot(Data(count: 4097)) { asked = $0; return false })
		Darwin.close(copy.descriptor)
		XCTAssertEqual(asked, 4)
		XCTAssertNil(try snapshot(Data(count: 4097)) { $0 == 4 })
	}

	/// An error that lasts is not an interruption.
	func testASourceThatCannotBeReadAnyMoreIsRefused() throws {
		let place = Darwin.open(folder.path, O_RDONLY | O_CLOEXEC)
		XCTAssertNil(try snapshot(Data(count: 5000)) { asked in
			if asked == 1 { HeldDescriptor.replace((try? HeldDescriptor.of(self.source)) ?? -1, by: place) }
			return false
		})
	}

	/// A byte that is left when all of them were read belongs to another text.
	func testASourceWithAByteLeftIsRefused() throws {
		XCTAssertNil(try snapshot(Data(repeating: 97, count: 10_000)) { asked in
			if asked == 2 { XCTAssertEqual(lseek((try? HeldDescriptor.of(self.source)) ?? -1, 0, SEEK_SET), 0) }
			return false
		})
	}

	/// What was read is what was asked for, even when somebody makes the copy right afterwards.
	func testACopyMadeRightAfterwardsDoesNotExcuseItsSource() throws {
		let foreign = Data(repeating: 98, count: 5000), wanted = Data(repeating: 97, count: 5000)
		XCTAssertNil(try snapshot(foreign, expected: wanted) { asked in
			guard asked == 3, let name = try? FileManager.default.contentsOfDirectory(atPath: self.root).first else { return false }
			let copy = self.root + "/" + name + "/installer.sh"
			XCTAssertEqual(chmod(copy, 0o600), 0)
			let file = Darwin.open(copy, O_WRONLY | O_CLOEXEC)
			XCTAssertTrue(ManagedPTYWorker.write(wanted, to: file))
			Darwin.close(file)
			XCTAssertEqual(chmod(copy, 0o400), 0)
			return false
		})
	}

	func testACopyHeldUnderTheFirstDescriptorIsACopy() throws {
		let saved = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10)
		defer { dup2(saved, STDIN_FILENO); Darwin.close(saved) }
		let copy = try XCTUnwrap(snapshot(Data(count: 5000)) { if $0 == 3 { Darwin.close(STDIN_FILENO) }; return false })
		XCTAssertEqual(copy.descriptor, 0)
	}

	/// A file of the system may say a size it does not have: its end is an end all the same.
	func testAFileShorterThanItsSizeIsNotProven() throws {
		let place = "/sys/kernel/uevent_seqnum", descriptor = Darwin.open(place, O_RDONLY | O_CLOEXEC)
		try XCTSkipIf(descriptor < 0, "only Linux has such files")
		defer { Darwin.close(descriptor) }
		var identity = stat()
		XCTAssertEqual(fstat(descriptor, &identity), 0)
		errno = EINTR
		XCTAssertFalse(ManagedPTYSnapshot(descriptor: descriptor, path: place, directory: "/sys/kernel", identity: identity).verified(sha256: hash(Data())))
	}

	/// A receipt that could not be written again says nothing, rather than its first byte.
	func testAReceiptThatCannotBeWrittenIsEmpty() throws {
		XCTAssertTrue(FileManager.default.createFile(atPath: path("receipt"), contents: Data(), attributes: [.posixPermissions: 0o600]))
		let receipt = try XCTUnwrap(ManagedPTYReceipt(path("receipt")))
		defer { Darwin.close(receipt.descriptor) }
		XCTAssertTrue(receipt.publish(["a": 1]))
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &former), 0)
		let was = Darwin.signal(SIGXFSZ, SIG_IGN)
		var limit = former
		limit.rlim_cur = 0
		XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &limit), 0)
		let published = receipt.publish(["b": 2])
		XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &former), 0)
		_ = Darwin.signal(SIGXFSZ, was)
		XCTAssertFalse(published)
		XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: path("receipt"))), Data())
	}

	// MARK: - The guardian

	private func bridge(_ body: String, input: Data = Data(), milliseconds: Int = 20_000, _ system: StoppedGuardianSystem = StoppedGuardianSystem()) throws -> Int32 {
		let program = path("guardian")
		try ("#!/bin/bash\ncd \"$(dirname \"$0\")\"\n" + body + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		unlink(path("receipt"))
		XCTAssertTrue(FileManager.default.createFile(atPath: path("receipt"), contents: Data(), attributes: [.posixPermissions: 0o600]))
		let receipt = try XCTUnwrap(ManagedPTYReceipt(path("receipt")))
		defer { Darwin.close(receipt.descriptor) }
		let request = ManagedPTYRequest(sourcePath: source, sourceSHA256: "", environment: [], timeoutMilliseconds: milliseconds,
			receiptPath: path("receipt"), nonce: "a")
		return ManagedPTYWorker.bridge(executable: program, input: input, request: request, receipt: receipt,
			started: started, parent: getppid(), latch: ManagedPTYSignalLatch(), system)
	}
	private let started = ProcessInfo.processInfo.systemUptime

	/// Until its program was looked at again, a guardian has not run one instruction.
	func testAGuardianIsHeldUntilItsProgramWasLookedAtAgain() throws {
		var system = StoppedGuardianSystem(), looks = 0
		system.identity = {
			looks += 1
			if looks == 2 { usleep(LauncherTimings.testGuardianSettle.microseconds) }
			return looks == 1 ? LeaseExecutableIdentity.capture(at: $0) : nil
		}
		XCTAssertEqual(try bridge("echo ran > ran", system), 74)
		XCTAssertFalse(FileManager.default.fileExists(atPath: path("ran")))
	}

	func testAGuardianSomebodyElseReapedIsNotWaitedFor() throws {
		var system = StoppedGuardianSystem()
		system.signal = { child, _ in
			var status: Int32 = 0
			XCTAssertEqual(kill(child, SIGKILL), 0)
			XCTAssertEqual(waitpid(child, &status, 0), child)
			return -1
		}
		XCTAssertEqual(try bridge("exit 0", system), 74)
	}

	/// A stop that cannot be said, because the guardian does not read, is said by hanging up.
	func testAStopThatFindsTheSocketFullIsAHangUp() throws {
		var pair: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
		XCTAssertTrue(ManagedPTYWorker.nonblocking(pair[0]))
		let plenty = [UInt8](repeating: 32, count: 4 << 20), room = Darwin.write(pair[0], plenty, plenty.count)
		pair.forEach { Darwin.close($0) }
		XCTAssertGreaterThan(room, 100)
		let input = Data(count: room - String(started).utf8.count - 2)
		XCTAssertEqual(try bridge("sleep 2; cat <&3 > /dev/null", input: input, milliseconds: 1), 74)
	}

	/// Its socket was taken from it: an error that lasts ends the wait, like the end of the guardian.
	func testASocketThatOnlyAnswersErrorsEndsTheWait() throws {
		var system = StoppedGuardianSystem()
		let before = HeldSocket.all(), over = DispatchSemaphore(value: 0)
		system.signal = { child, number in
			let mine = HeldSocket.all().subtracting(before)
			XCTAssertEqual(mine.count, 1)
			Thread.detachNewThread {
				usleep(LauncherTimings.testGuardianSettle.microseconds)
				for number in mine { HeldDescriptor.replace(number, by: Darwin.open("/dev/null", O_WRONLY | O_CLOEXEC)) }
				over.signal()
			}
			return Darwin.kill(child, number)
		}
		XCTAssertEqual(try bridge("cat <&3 > /dev/null", system), 74)
		over.wait()
	}
}
