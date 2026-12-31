// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYEdgeTests.swift

// ==============================================================================
// MODULE: Managed PTY Edge Tests
// DESCRIPTION:
// The looks between the copy of an installer and its use, the receipt written
// twice, and the bridge of this very process when nothing could be started.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYEdgeTests: XCTestCase {
	private var folder: URL!
	private var home: String { folder.appendingPathComponent("home").path }
	private var root: String { ManagedPTYSource.root(home: home) }
	private var source: String { folder.appendingPathComponent("installer.sh").path }
	private var receipt: String { folder.appendingPathComponent("receipt").path }
	private let bytes = Data(repeating: 35, count: 100)

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("pty edges " + UUID().uuidString).resolvingSymlinksInPath()
		try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
		try bytes.write(to: URL(fileURLWithPath: source))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private var digest: String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }

	private func snapshot(_ path: String? = nil, interrupted: () -> Bool = { false }) -> ManagedPTYSnapshot? {
		ManagedPTYSource.snapshot(ManagedPTYRequest(sourcePath: path ?? source, sourceSHA256: digest, environment: [],
			timeoutMilliseconds: 1000, receiptPath: "/receipt", nonce: "a"), root: root, interrupted: interrupted)
	}

	private func discard(_ copy: ManagedPTYSnapshot?) {
		guard let copy else { return }
		_ = copy.remove()
		Darwin.close(copy.descriptor)
	}

	/// The path of the copy being made.
	private func unfinishedCopy() throws -> String {
		let operation = root + "/" + (try XCTUnwrap(FileManager.default.contentsOfDirectory(atPath: root).first))
		return operation + "/installer.sh"
	}

	/// The second question comes once the copy is written, before it is opened again.
	func testACopyChangedBeforeItIsOpenedAgainIsRefused() throws {
		let second = folder.appendingPathComponent("second").path
		let changes: [(String, (String) throws -> Void)] = [
			("another file with the same bytes", { path in
				XCTAssertEqual(unlink(path), 0)
				try self.bytes.write(to: URL(fileURLWithPath: path))
				XCTAssertEqual(chmod(path, 0o400), 0)
			}),
			("a second name", { XCTAssertEqual(link($0, second), 0) }),
			("other rights", { XCTAssertEqual(chmod($0, 0o600), 0) }),
		]
		for (name, change) in changes {
			var asked = 0
			let made = snapshot(interrupted: {
				asked += 1
				if asked == 2 { do { try change(try unfinishedCopy()) } catch { XCTFail("\(error)") } }
				return false
			})
			XCTAssertNil(made, name)
			discard(made)
			unlink(second)
		}
	}

	func testALinkPointedElsewhereWhileItIsCopiedIsRefused() throws {
		let link = folder.appendingPathComponent("linked").path, other = folder.appendingPathComponent("other").path
		try bytes.write(to: URL(fileURLWithPath: other))
		XCTAssertEqual(symlink(source, link), 0)
		var asked = 0
		let made = snapshot(link, interrupted: {
			asked += 1
			if asked == 2 { XCTAssertEqual(unlink(link), 0); XCTAssertEqual(symlink(other, link), 0) }
			return false
		})
		XCTAssertNil(made)
		discard(made)
	}

	func testTheFoldersMadeForAFreshAccountAreItsOwnAlone() throws {
		discard(snapshot())
		var folderPath = root
		for _ in 0..<4 {
			var info = stat()
			XCTAssertEqual(lstat(folderPath, &info), 0, folderPath)
			XCTAssertEqual(info.st_mode & 0o777, 0o700, folderPath)
			folderPath = URL(fileURLWithPath: folderPath).deletingLastPathComponent().path
		}
	}

	/// A service started without a standard input gets 0 for the first file it opens.
	func testFilesOpenedAsDescriptorZeroAreStillRead() throws {
		XCTAssertTrue(FileManager.default.createFile(atPath: receipt, contents: Data(), attributes: [.posixPermissions: 0o600]))
		let saved = dup(STDIN_FILENO)
		Darwin.close(STDIN_FILENO)
		let made = snapshot()
		let copied = made != nil
		discard(made)
		Darwin.close(STDIN_FILENO)
		let opened = ManagedPTYReceipt(receipt)
		let number = opened?.descriptor
		if number != nil { Darwin.close(STDIN_FILENO) }
		if saved >= 0 {
			dup2(saved, STDIN_FILENO)
			Darwin.close(saved)
		}
		XCTAssertTrue(copied)
		XCTAssertEqual(number, 0)
	}

	func testARefusedReceiptIsClosedAgain() throws {
		try Data("used".utf8).write(to: URL(fileURLWithPath: receipt))
		let files = openFileCount()
		XCTAssertNil(ManagedPTYReceipt(receipt))
		XCTAssertEqual(openFileCount(), files)
	}

	func testAReceiptIsReplacedWholeAndBounded() throws {
		XCTAssertTrue(FileManager.default.createFile(atPath: receipt, contents: Data(), attributes: [.posixPermissions: 0o600]))
		let opened = try XCTUnwrap(ManagedPTYReceipt(receipt))
		defer { Darwin.close(opened.descriptor) }
		let frame = "{\"a\":\"\"}".utf8.count
		let longest = String(repeating: "x", count: 4096 - frame)
		XCTAssertTrue(opened.publish(["a": longest]))
		XCTAssertFalse(opened.publish(["a": longest + "x"]))
		XCTAssertTrue(opened.publish(["a": "b"]))
		XCTAssertEqual(try String(contentsOfFile: receipt, encoding: .utf8), "{\"a\":\"b\"}")
	}

	func testAWriteTheSystemRefusesIsReported() {
		let file = Darwin.open(source, O_RDONLY)
		defer { Darwin.close(file) }
		errno = EINTR
		XCTAssertFalse(ManagedPTYWorker.write(bytes, to: file))
	}

	// ===== The bridge, asked in this process =====

	private func bridge(_ program: String, _ system: StoppedGuardianSystem) throws -> Int32 {
		XCTAssertTrue(FileManager.default.createFile(atPath: receipt, contents: Data(), attributes: [.posixPermissions: 0o600]))
		let opened = try XCTUnwrap(ManagedPTYReceipt(receipt))
		defer { Darwin.close(opened.descriptor) }
		let request = ManagedPTYRequest(sourcePath: source, sourceSHA256: digest, environment: [], timeoutMilliseconds: 20_000,
			receiptPath: receipt, nonce: "a")
		return ManagedPTYWorker.bridge(executable: program, input: Data("{}".utf8), request: request, receipt: opened,
			started: ProcessInfo.processInfo.systemUptime, parent: getppid(), latch: ManagedPTYSignalLatch(), system)
	}

	func testNoSignalIsSentWhenNothingWasStarted() throws {
		try Data("not a program".utf8).write(to: URL(fileURLWithPath: folder.appendingPathComponent("text").path))
		var signalled: [pid_t] = []
		var system = StoppedGuardianSystem()
		system.signal = { child, _ in signalled.append(child); return 0 }
		XCTAssertEqual(try bridge(folder.appendingPathComponent("text").path, system), 74)
		XCTAssertEqual(signalled, [])
	}

	func testAProvenEndLeavesNoDescriptorOpen() throws {
		let program = folder.appendingPathComponent("guardian").path
		try "#!/bin/sh\nread -r request <&3; read -r clock <&3; echo 'RETIRED 0 0 1 1 1' >&3\n".write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		let former = signal(SIGPIPE, SIG_IGN)
		defer { signal(SIGPIPE, former) }
		let files = openFileCount()
		XCTAssertEqual(try bridge(program, StoppedGuardianSystem()), 0)
		XCTAssertEqual(openFileCount(), files)
	}
}
