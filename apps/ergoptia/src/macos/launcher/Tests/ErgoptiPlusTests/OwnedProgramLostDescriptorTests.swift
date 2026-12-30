// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedProgramLostDescriptorTests.swift

// ==============================================================================
// MODULE: Owned Program Lost Descriptor Tests
// DESCRIPTION:
// A private program's configuration and its bridge when a read fails for good, and a
// driver that said a wrong word: what it says next stays its own.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedProgramLostDescriptorTests: XCTestCase {
	private var folder: URL!
	private var formerPipe: (@convention(c) (Int32) -> Void)?

	override func setUpWithError() throws {
		// The role ignores it before its bridge begins: a closed side is then an answer, not the end.
		formerPipe = Darwin.signal(SIGPIPE, SIG_IGN)
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("lost " + UUID().uuidString).resolvingSymlinksInPath()
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws {
		_ = Darwin.signal(SIGPIPE, formerPipe)
		try FileManager.default.removeItem(at: folder)
	}

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

	// MARK: - The configuration

	private func admitted(_ source: String, _ data: Data, _ interrupted: () -> Bool = { false }) -> Bool {
		ownedProgramSourceAdmitted(OwnedProgramRequest(executable: "/bin/sh", arguments: [], sourcePath: source, sourceSHA256: hash(data)), interrupted: interrupted)
	}

	func testItsOwnerIsAskedBeforeEachPiece() throws {
		let bytes = Data(count: 4097)
		try bytes.write(to: URL(fileURLWithPath: path("config")))
		var asked = 0
		XCTAssertTrue(admitted(path("config"), bytes) { asked += 1; return false })
		XCTAssertEqual(asked, 3)
	}

	/// An error that lasts is not an interruption.
	func testAConfigurationThatCannotBeReadAnyMoreIsRefused() throws {
		let bytes = Data(count: 5000), place = Darwin.open(folder.path, O_RDONLY | O_CLOEXEC)
		try bytes.write(to: URL(fileURLWithPath: path("config")))
		var asked = 0
		XCTAssertFalse(admitted(path("config"), bytes) {
			asked += 1
			if asked == 1 { HeldDescriptor.replace((try? HeldDescriptor.of(self.path("config"))) ?? -1, by: place) }
			return false
		})
	}

	/// A file of the system may say it is empty and have a text.
	func testAFileLongerThanItsSizeIsRefused() throws {
		try XCTSkipUnless(FileManager.default.fileExists(atPath: "/proc/version"), "only Linux has such files")
		XCTAssertFalse(admitted("/proc/version", Data()))
	}

	// MARK: - The bridge

	private func script(_ body: String) throws -> String {
		let program = path("guardian")
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + body + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		return program
	}
	/// A request that is `length` bytes long, its end of line included.
	private func request(_ length: Int = 400) throws -> String {
		func line(_ filler: Int) throws -> String {
			let fields: [String: Any] = ["version": 1, "executable": "/bin/sh", "arguments": ["-c", String(repeating: "a", count: filler)],
				"source_path": path("config"), "source_sha256": hash(Data())]
			return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
		}
		return try line(max(1, length - line(0).utf8.count))
	}

	/// A request and its order may come in one breath that is longer than the request alone may be.
	func testARequestOfTheWholeLimitAndItsOrderComeTogether() throws {
		let words = try request(4088) + "ACTIVATE\n"
		XCTAssertEqual(words.utf8.count, 4097)
		let program = try script("cat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
		let result = inProcessRole(words, hangsUp: true) { OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096) }
		XCTAssertEqual(result.said, ["V1 REFUSED 1"])
		XCTAssertEqual(try String(contentsOfFile: path("heard"), encoding: .utf8), words)
	}

	/// A request given up with the breath that brought it is not offered again and again to a closed side.
	func testARequestGivenUpIsForgotten() throws {
		let program = try script("sleep 0.8; printf 'V1 REFUSED 1\\n' >&3"), words = try request() + "STOP\n"
		let used = ProcessorTime.ofThisThread {
			let result = inProcessRole(words) { OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096) }
			XCTAssertEqual(result.exit, 0)
		}
		XCTAssertLessThan(used, 0.2)
	}

	/// Whatever made the bridge give up, what its driver says later is left unread.
	func testADriverGivenUpIsNotReadAnyMore() throws {
		let deaf = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(deaf) }
		let good = try request()
		let cases: [(String, String, Bool)] = [
			("no request", "BAD\n", false), ("a wrong word", good + "STOP\n", false), ("a line too long", String(repeating: "a", count: 4097), false),
			("a caller that hears nothing", good, true),
		]
		for (name, words, unheard) in cases {
			let program = try script("printf 'V1 HELD\\n' >&3; sleep 1; printf 'V1 REFUSED 1\\n' >&3")
			var feed: [Int32] = [-1, -1]
			XCTAssertEqual(pipe(&feed), 0)
			for end in feed { XCTAssertEqual(fcntl(end, F_SETFD, FD_CLOEXEC), 0) }
			let writer = feed[1], reader = feed[0], over = DispatchSemaphore(value: 0)
			_ = words.withCString { Darwin.write(writer, $0, strlen($0)) }
			Thread.detachNewThread {
				usleep(LauncherTimings.testGuardianSettle.microseconds)
				_ = "later".withCString { Darwin.write(writer, $0, 5) }
				over.signal()
			}
			_ = inProcessRole { () -> Int32 in
				HeldDescriptor.replace(STDIN_FILENO, by: fcntl(reader, F_DUPFD_CLOEXEC, 10))
				if unheard { dup2(deaf, STDOUT_FILENO) }
				return OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096)
			}
			over.wait()
			Darwin.close(writer)
			var left = [UInt8](repeating: 0, count: 16)
			XCTAssertEqual(Darwin.read(reader, &left, left.count), 5, name)
			Darwin.close(reader)
		}
	}

	/// Its socket was taken from it: an error that lasts ends the wait, like the end of the guardian.
	func testASocketThatOnlyAnswersErrorsEndsTheWait() throws {
		let program = try script("cat <&3 > /dev/null"), over = DispatchSemaphore(value: 0)
		var before: Set<Int32> = []
		var system = StoppedGuardianSystem()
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
		let result = inProcessRole { () -> Int32 in
			// The role's own output may have been kept aside in a socket.
			before = HeldSocket.all()
			return OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096, system)
		}
		over.wait()
		XCTAssertEqual(result.exit, 70)
	}
}
