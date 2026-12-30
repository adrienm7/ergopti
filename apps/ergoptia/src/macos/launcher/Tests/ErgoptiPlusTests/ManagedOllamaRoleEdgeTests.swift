// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedOllamaRoleEdgeTests.swift

// ==============================================================================
// MODULE: Managed Ollama Role Edge Tests
// DESCRIPTION:
// The request the worker reads on its input: its size, the times it must repeat
// from the arguments, a slow or silent writer, the longest budgets, and an
// answer nobody listens to.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedOllamaRoleEdgeTests: XCTestCase {
	private let home = "/private/home"
	private var formerHome = ""
	private var number: UInt16 = 0

	/// A local port that nothing listens on. Its socket is closed again: a Mac leaves a connection to a
	/// bound socket that does not listen without any answer, where a closed port refuses it.
	override func setUp() {
		formerHome = String(cString: getenv("HOME"))
		setenv("HOME", home, 1)
		let closed = socket(AF_INET, SOCK_STREAM, 0)
		_ = fcntl(closed, F_SETFD, FD_CLOEXEC)
		var address = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
		address.sin_family = sa_family_t(AF_INET)
		address.sin_addr.s_addr = in_addr_t(INADDR_LOOPBACK).bigEndian
		withUnsafeMutablePointer(to: &address) { pointer in
			pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
				XCTAssertEqual(Darwin.bind(closed, $0, size), 0)
				XCTAssertEqual(getsockname(closed, $0, &size), 0)
			}
		}
		Darwin.close(closed)
		number = UInt16(bigEndian: address.sin_port)
	}
	override func tearDown() {
		setenv("HOME", formerHome, 1)
	}

	private func line(_ fields: [String: Any]) throws -> String {
		String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
	}
	private func probe(milliseconds: Int) -> [String: Any] {
		["version": 1, "executable": home + "/\(kMacOSSupportHomeRelativePath)/ollama-native-http/ollama", "device": "1",
		 "inode": "2", "port": Int(number), "timeout_ms": milliseconds]
	}
	private func request(idle: Int, milliseconds: Int?) -> [String: Any] {
		var fields = probe(milliseconds: 0)
		fields["timeout_ms"] = milliseconds.map { $0 as Any } ?? NSNull()
		fields["idle_ms"] = idle
		let empty = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
		fields.merge(["pid": 1, "start_seconds": "1", "start_microseconds": "0", "method": "GET",
			"path": "/api/ergopti-native-http-admission", "body": "",
			"headers": [["x-ergopti-native-session", empty], ["x-ergopti-native-challenge", empty],
				["x-ergopti-native-body-sha256", empty]]]) { $1 }
		return fields
	}
	private var worker: String { ManagedOllamaAPIWorker.requestFlag }

	/// The reason of the last word, or nil when the role said nothing.
	private func reason(_ role: LauncherRoleProcess) throws -> String? {
		var bytes = Data(), byte: UInt8 = 0
		while Darwin.read(role.output, &byte, 1) == 1 { bytes.append(byte) }
		guard bytes.count > 5 else { return nil }
		let fields = try JSONSerialization.jsonObject(with: Data(bytes.dropFirst(5))) as? [String: Any]
		return fields?["reason"] as? String
	}
	private func assertConnects(_ role: LauncherRoleProcess, _ text: String, line: UInt = #line) throws {
		role.say(text, line: line)
		XCTAssertEqual(try reason(role), "connect", line: line)
		XCTAssertEqual(role.exit(), 74, line: line)
	}
	private func assertRefused(_ arguments: [String], _ text: String?, line: UInt = #line) throws {
		let role = try LauncherRoleProcess(arguments)
		if let text { role.say(text, line: line) }
		XCTAssertNil(try reason(role), line: line)
		XCTAssertEqual(role.exit(), 64, line: line)
	}

	func testTheTimesOfARequestRepeatTheArguments() throws {
		try assertConnects(LauncherRoleProcess([worker, "5000", "none"]), line(request(idle: 5000, milliseconds: nil)))
		try assertRefused([worker, "5000", "none"], line(request(idle: 4999, milliseconds: nil)))
		try assertRefused([worker, "5000", "none"], line(request(idle: 5000, milliseconds: 100)))
	}

	func testTheLongestBudgetsAreAdmitted() throws {
		let longest = Int(Int32.max)
		try assertConnects(LauncherRoleProcess([worker, "\(longest)", "\(longest)"]), line(request(idle: longest, milliseconds: longest)))
	}

	func testALineOfTheLargestSizeIsRead() throws {
		let text = try line(probe(milliseconds: 20_000))
		let padding = String(repeating: " ", count: 131_072 - (text.utf8.count - 1))
		let role = try LauncherRoleProcess([ManagedOllamaAPIWorker.probeFlag, "20000"])
		let longest = padding + text
		Thread.detachNewThread { [input = dup(role.input)] in
			let former = signal(SIGPIPE, SIG_IGN)
			_ = longest.withCString { Darwin.write(input, $0, strlen($0)) }
			Darwin.close(input)
			signal(SIGPIPE, former)
		}
		XCTAssertEqual(try reason(role), "connect")
		XCTAssertEqual(role.exit(), 74)
	}

	func testARequestThatArrivesALittleLaterIsRead() throws {
		let role = try LauncherRoleProcess([ManagedOllamaAPIWorker.probeFlag, "5000"])
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		try assertConnects(role, line(probe(milliseconds: 5000)))
	}

	func testEachByteRestartsTheSilenceTheWriterIsAllowed() throws {
		let text = try line(request(idle: 1000, milliseconds: nil))
		let role = try LauncherRoleProcess([worker, "1000", "none"])
		let piece = text.utf8.count / 5 + 1
		var rest = Substring(text)
		while !rest.isEmpty {
			role.say(String(rest.prefix(piece)))
			rest = rest.dropFirst(piece)
			if !rest.isEmpty { usleep(LauncherTimings.testGuardianSettle.microseconds) }
		}
		XCTAssertEqual(try reason(role), "connect")
		XCTAssertEqual(role.exit(), 74)
	}

	func testASilentWriterIsGivenUpOnByEitherTime() throws {
		for arguments in [[worker, "300", "none"], [worker, "60000", "300"]] {
			try assertRefused(arguments, nil)
		}
	}

	func testAnAnswerNobodyListensToStillEndsWithItsStatus() throws {
		let former = signal(SIGPIPE, SIG_DFL)
		defer { signal(SIGPIPE, former) }
		let role = try LauncherRoleProcess([ManagedOllamaAPIWorker.probeFlag, "5000"])
		role.stopListening()
		role.say(try line(probe(milliseconds: 5000)))
		XCTAssertEqual(role.exit(), 74)
	}
}
