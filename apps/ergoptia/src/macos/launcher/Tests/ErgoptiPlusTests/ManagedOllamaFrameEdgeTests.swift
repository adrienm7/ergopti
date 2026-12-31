// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedOllamaFrameEdgeTests.swift

// ==============================================================================
// MODULE: Managed Ollama Frame Edge Tests
// DESCRIPTION:
// What the local AI's role passes on: pieces of the largest size, lengths written
// another way, a header it does not know, and its last word whole.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import Sparkle
import XCTest
@testable import ErgoptiPlus

final class ManagedOllamaFrameEdgeTests: XCTestCase {
	private var pair: [Int32] = [-1, -1]

	override func setUp() { XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0) }
	override func tearDown() { pair.forEach { Darwin.close($0) } }

	private func link(output: Int32 = STDOUT_FILENO, idle: Int = 20_000) -> ManagedOllamaConnection {
		ManagedOllamaConnection(pair[0], output: output, deadline: nil, idleMilliseconds: idle,
			lastProgress: ProcessInfo.processInfo.systemUptime, parent: getppid(), cancellation: .init())
	}
	private func assertFails(_ expected: ManagedOllamaFailure, line: UInt = #line, _ body: () throws -> Any) {
		XCTAssertThrowsError(try body(), line: line) { XCTAssertEqual($0 as? ManagedOllamaFailure, expected, line: line) }
	}

	/// The frames of an answer the server gives whole, then hangs up; nil when it is refused.
	private func frames(_ answer: String) throws -> [(tag: UInt8, bytes: Data)]? {
		let path = NSTemporaryDirectory() + "ollama-frames-" + UUID().uuidString
		let output = Darwin.open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
		defer { Darwin.close(output); unlink(path) }
		let server = pair[1], bytes = Data(answer.utf8), said = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			var offset = 0
			while offset < bytes.count {
				let count = bytes.withUnsafeBytes { Darwin.write(server, $0.baseAddress!.advanced(by: offset), bytes.count - offset) }
				guard count > 0 else { break }
				offset += count
			}
			_ = shutdown(server, Int32(SHUT_WR))
			said.signal()
		}
		defer { said.wait() }
		let request = ManagedOllamaRequest(executable: "/x", sourceAlias: nil, device: 1, inode: 1, port: 11434, milliseconds: nil,
			idleMilliseconds: 1, expected: nil, method: "GET", path: "/api/pull", headers: [], body: Data())
		do { try ManagedOllamaAPIWorker.perform(request, connection: link(output: output)) } catch ManagedOllamaFailure.protocolError { return nil }
		var rest = try Data(contentsOf: URL(fileURLWithPath: path)), found: [(tag: UInt8, bytes: Data)] = []
		while rest.count >= 5 {
			let length = rest.prefix(4).reduce(0) { $0 << 8 | Int($1) }
			found.append((rest[rest.startIndex + 4], Data(rest.dropFirst(5).prefix(length - 1))))
			rest = Data(rest.dropFirst(4 + length))
		}
		return found
	}

	/// A piece as large as a frame allows is one frame, however its length was said.
	func testTheLargestPieceIsOneFrame() throws {
		let largest = ManagedHTTPFrame.maximumPayload - 1, text = String(repeating: "a", count: largest)
		for head in ["Content-Length: \(largest)\r\n\r\n\(text)", "Transfer-Encoding: chunked\r\n\r\n\(String(largest, radix: 16))\r\n\(text)\r\n0\r\n\r\n"] {
			tearDown()
			setUp()
			let found = try XCTUnwrap(frames("HTTP/1.1 200 OK\r\n" + head))
			XCTAssertEqual(found.map(\.tag), [72, 68], String(head.prefix(20)))
			XCTAssertEqual(found.last?.bytes.count, largest)
		}
	}

	/// A sign is no digit, though a number may be read with one.
	func testAChunkLengthWithASignIsRefused() throws {
		XCTAssertNil(try frames("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n+1\r\nx\r\n0\r\n\r\n"))
	}

	/// How `perform` ends when the server says `answer` and then nothing more, without hanging up.
	private func stall(_ answer: String) throws -> ManagedOllamaFailure? {
		tearDown()
		setUp()
		let server = pair[1], bytes = Data(answer.utf8), quiet = Darwin.open("/dev/null", O_WRONLY | O_CLOEXEC)
		var room = Int32(262_144)
		XCTAssertEqual(setsockopt(server, SOL_SOCKET, SO_SNDBUF, &room, socklen_t(MemoryLayout<Int32>.size)), 0)
		defer { Darwin.close(quiet) }
		let request = ManagedOllamaRequest(executable: "/x", sourceAlias: nil, device: 1, inode: 1, port: 11434, milliseconds: nil,
			idleMilliseconds: 1, expected: nil, method: "GET", path: "/api/pull", headers: [], body: Data())
		let said = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			_ = bytes.withUnsafeBytes { Darwin.write(server, $0.baseAddress!, bytes.count) }
			said.signal()
		}
		defer { said.wait() }
		do { try ManagedOllamaAPIWorker.perform(request, connection: link(output: quiet, idle: 700)) } catch let failure as ManagedOllamaFailure { return failure }
		return nil
	}

	/// A line that can no longer be right is refused at once; one that still can is waited for.
	func testAnUnfinishedLineIsRefusedAsSoonAsItIsTooLong() throws {
		let head = "HTTP/1.1 200 OK\r\n", largest = ManagedHTTPFrame.maximumPayload - 1
		XCTAssertEqual(try stall(head + String(repeating: "a", count: largest)), .timeout)
		XCTAssertEqual(try stall(head + String(repeating: "a", count: largest + 1)), .protocolError)
		XCTAssertEqual(try stall(head + "Transfer-Encoding: chunked\r\n\r\n0\r\nx"), .protocolError)
	}

	/// What the server has said is passed on in pieces of 16 KiB, however much waits.
	func testWhatWaitsIsPassedOnInBoundedPieces() throws {
		let waiting = [UInt8](repeating: 97, count: 20_000)
		// A Mac keeps 8 KiB between two sockets unless it is asked for more, and a write that finds no room waits.
		var room = Int32(262_144)
		for (end, side) in [(pair[1], SO_SNDBUF), (pair[0], SO_RCVBUF)] {
			XCTAssertEqual(setsockopt(end, SOL_SOCKET, side, &room, socklen_t(MemoryLayout<Int32>.size)), 0)
		}
		XCTAssertEqual(Darwin.send(pair[1], waiting, waiting.count, Int32(MSG_DONTWAIT)), waiting.count)
		XCTAssertEqual(try link().receive()?.count, 16_384)
	}

	/// The fourth header of a request that needs three must be one that is known.
	func testAHeaderThatIsNotKnownRefusesTheRequest() throws {
		let home = "/private/home", word = String(repeating: "a", count: 64)
		let digest = SHA256.hash(data: Data()).map { String(format: "%02x", $0) }.joined()
		func parsed(_ fourth: [String]) throws -> ManagedOllamaRequest? {
			let fields: [String: Any] = ["version": 1, "executable": home + "/\(kMacOSSupportHomeRelativePath)/ollama-native-http/ollama",
				"device": "1", "inode": "2", "port": 11434, "timeout_ms": 5000, "pid": 42, "start_seconds": "7", "start_microseconds": "0",
				"method": "GET", "path": "/api/ergopti-native-http-admission", "body": "", "idle_ms": 900,
				"headers": [["X-Ergopti-Native-Session", word], ["X-Ergopti-Native-Challenge", word], ["X-Ergopti-Native-Body-SHA256", digest], fourth]]
			return ManagedOllamaRequest.parse(try JSONSerialization.data(withJSONObject: fields), discovery: false, home: home)
		}
		XCTAssertNotNil(try parsed(["X-Ergopti-Native-Operation", String(repeating: "f", count: 32)]))
		XCTAssertNil(try parsed(["X-Ergopti-Native-Other", word]))
	}

	// MARK: - Its waits

	/// A descriptor that waits by itself is never read before it has something to give.
	func testASilentServerIsLeftAtItsTime() {
		assertFails(.timeout) { try self.link(idle: 300).receive() as Any }
	}

	/// The system may refuse the wait itself: that is a failed connection, not a silent one.
	func testAWaitTheSystemRefusesIsAFailedConnection() throws {
		// Whatever this program opens on its first use is open before nothing may be.
		try link().ready(pair[0], Int16(POLLOUT))
		assertFails(.io) { try DescriptorLimit.none { try self.link(idle: 1000).ready(self.pair[0], Int16(POLLIN)) } }
	}

	// MARK: - Its last word

	/// Asks a role one line and gives the last of its frames.
	private func lastWord(_ arguments: [String], _ fields: [String: Any]) throws -> [String: Any] {
		let role = try LauncherRoleProcess(arguments)
		role.say(String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n")
		var said = Data(), piece = [UInt8](repeating: 0, count: 4096), last = Data()
		while case let count = Darwin.read(role.output, &piece, piece.count), count > 0 { said.append(contentsOf: piece.prefix(count)) }
		_ = role.exit()
		while said.count >= 5 {
			let length = said.prefix(4).reduce(0) { $0 << 8 | Int($1) }
			last = Data(said.dropFirst(5).prefix(length - 1))
			said = Data(said.dropFirst(4 + length))
		}
		return try XCTUnwrap(JSONSerialization.jsonObject(with: last) as? [String: Any])
	}

	/// The installed server is a copy of the launcher that listens, under a home of its own.
	func testItsLastWordSaysEverythingAboutTheServer() throws {
		let home = FileManager.default.temporaryDirectory.appendingPathComponent("ollama-last-" + UUID().uuidString).resolvingSymlinksInPath()
		let program = home.appendingPathComponent("\(kMacOSSupportHomeRelativePath)/ollama-native-http/ollama")
		let frameworks = program.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Frameworks")
		defer { try? FileManager.default.removeItem(at: home) }
		for place in [program.deletingLastPathComponent(), frameworks] {
			try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		}
		try FileManager.default.copyItem(at: OwnedProgramForwardingTests.launcherExecutable(), to: program)
		try FileManager.default.copyItem(at: Bundle(for: SPUUpdater.self).bundleURL, to: frameworks.appendingPathComponent("Sparkle.framework"))
		var identity = stat()
		XCTAssertEqual(lstat(program.path, &identity), 0)
		let former = String(cString: getenv("HOME"))
		setenv("HOME", home.path, 1)
		defer { setenv("HOME", former, 1) }
		let server = Process()
		server.executableURL = program
		server.arguments = [ManagedOllamaListenerFixture.flag, home.path, "redirect", "2"]
		server.standardInput = FileHandle.nullDevice; server.standardOutput = FileHandle.nullDevice; server.standardError = FileHandle.nullDevice
		try server.run()
		defer { if server.isRunning { kill(server.processIdentifier, SIGKILL) }; server.waitUntilExit() }
		var profile: [String: Any]?
		let limit = ProcessInfo.processInfo.systemUptime + 10
		while profile == nil && ProcessInfo.processInfo.systemUptime < limit {
			profile = (try? Data(contentsOf: home.appendingPathComponent("profile.json")))
				.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
			usleep(LauncherTimings.testPoll.microseconds)
		}
		var fields: [String: Any] = ["version": 1, "executable": program.path, "device": String(UInt32(bitPattern: identity.st_dev)),
			"inode": String(identity.st_ino), "port": try XCTUnwrap(profile?["port"]), "timeout_ms": 5000]
		let found = try lastWord([ManagedOllamaAPIWorker.probeFlag, "5000"], fields)
		XCTAssertEqual(Set(found.keys), ["version", "success", "reason", "listener"])
		XCTAssertEqual(found["version"] as? Int, 1)
		XCTAssertEqual(found["reason"] as? String, "complete")
		let listener = try XCTUnwrap(found["listener"] as? [String: Any]), word = String(repeating: "a", count: 64)
		let digest = SHA256.hash(data: Data()).map { String(format: "%02x", $0) }.joined()
		for key in ["pid", "start_seconds", "start_microseconds"] { fields[key] = listener[key] }
		fields.merge(["method": "GET", "path": "/api/ergopti-native-http-admission", "body": "", "idle_ms": 5000,
			"headers": [["X-Ergopti-Native-Session", word], ["X-Ergopti-Native-Challenge", word], ["X-Ergopti-Native-Body-SHA256", digest]]]) { $1 }
		let refused = try lastWord([ManagedOllamaAPIWorker.requestFlag, "5000", "5000"], fields)
		XCTAssertEqual(refused["reason"] as? String, "protocol")
		let named = try XCTUnwrap(refused["listener"] as? [String: Any], "the server that answered badly is named")
		XCTAssertEqual(NSDictionary(dictionary: named), NSDictionary(dictionary: listener))
	}
}
