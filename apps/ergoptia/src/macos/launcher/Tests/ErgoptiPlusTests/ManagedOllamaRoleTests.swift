// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedOllamaRoleTests.swift

// ==============================================================================
// MODULE: Managed Ollama Role Tests
// DESCRIPTION:
// The launcher as the worker of the local model server, from its arguments to
// its exit: each way it can end has its own status and its own last word.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedOllamaRoleTests: XCTestCase {
	private let home = "/private/home"
	private var formerHome = ""

	override func setUp() { formerHome = String(cString: getenv("HOME")); setenv("HOME", home, 1) }
	override func tearDown() { setenv("HOME", formerHome, 1) }

	private func probe(port: UInt16, milliseconds: Int) throws -> String {
		let fields: [String: Any] = ["version": 1, "executable": home + "/\(kMacOSSupportHomeRelativePath)/ollama-native-http/ollama", "device": "1", "inode": "2",
									 "port": Int(port), "timeout_ms": milliseconds]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
	}
	/// A local port, which answers connections or refuses them. A refusal needs a closed socket: a Mac
	/// leaves a connection to a bound one that does not listen without any answer.
	private func port(listening: Bool) throws -> (descriptor: Int32, number: UInt16) {
		let descriptor = socket(AF_INET, SOCK_STREAM, 0)
		_ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
		var address = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
		address.sin_family = sa_family_t(AF_INET)
		address.sin_addr.s_addr = in_addr_t(INADDR_LOOPBACK).bigEndian
		withUnsafeMutablePointer(to: &address) { pointer in
			pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
				XCTAssertEqual(Darwin.bind(descriptor, $0, size), 0)
				XCTAssertEqual(getsockname(descriptor, $0, &size), 0)
			}
		}
		let number = UInt16(bigEndian: address.sin_port)
		if listening { XCTAssertEqual(listen(descriptor, 4), 0); return (descriptor, number) }
		Darwin.close(descriptor)
		return (-1, number)
	}
	/// The one frame a refused role leaves.
	private func lastWord(_ role: LauncherRoleProcess) throws -> [String: Any] {
		var bytes = Data(), byte: UInt8 = 0
		while Darwin.read(role.output, &byte, 1) == 1 { bytes.append(byte) }
		XCTAssertEqual(bytes.count, 4 + (bytes.prefix(4).reduce(0) { $0 << 8 | Int($1) }))
		XCTAssertEqual(bytes.dropFirst(4).first, 67)
		return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(bytes.dropFirst(5))) as? [String: Any])
	}
	private func assertEnds(_ role: LauncherRoleProcess, _ reason: String, _ status: Int32, line: UInt = #line) throws {
		let word = try lastWord(role)
		XCTAssertEqual(word["version"] as? Int, 1, line: line); XCTAssertEqual(word["success"] as? Bool, false, line: line)
		XCTAssertEqual(word["reason"] as? String, reason, line: line); XCTAssertTrue(word["listener"] is NSNull, line: line)
		XCTAssertEqual(role.exit(), status, line: line)
	}

	func testItsTwoRolesAreRecognized() {
		let flags = ["--managed-ollama-listener-probe", "--managed-ollama-api-worker"]
		for flag in flags { XCTAssertTrue(ManagedOllamaAPIWorker.handles(arguments: ["launcher", flag])) }
		XCTAssertFalse(ManagedOllamaAPIWorker.handles(arguments: ["launcher"]))
		XCTAssertFalse(ManagedOllamaAPIWorker.handles(arguments: [flags[0], "launcher"]))
	}

	func testWrongArgumentsEndItAtOnce() throws {
		let probe = ManagedOllamaAPIWorker.probeFlag, request = ManagedOllamaAPIWorker.requestFlag
		for arguments in [[probe], [probe, "0"], [probe, "x"], [probe, "2147483648"], [probe, "1", "1"], [request, "1"], [request, "1", "0"], [request, "0", "1"],
						  [request, "1", "None"], [request, "1", "2147483648"], [request, "1", "none", "x"]] {
			let role = try LauncherRoleProcess(arguments)
			XCTAssertEqual(role.exit(), 64, "\(arguments)")
			XCTAssertEqual(role.rest(), [], "\(arguments)")
		}
	}

	func testARequestThatIsNotOneIsRefused() throws {
		let (descriptor, number) = try port(listening: false)
		defer { Darwin.close(descriptor) }
		for (name, text) in [("nothing", ""), ("no line end", "{}"), ("another object", "{}\n"), ("another delay", try probe(port: number, milliseconds: 4999)),
							 ("too long", String(repeating: " ", count: 131_073) + "\n")] {
			let role = try LauncherRoleProcess([ManagedOllamaAPIWorker.probeFlag, "5000"])
			// A long request goes past what the pipe holds: another thread writes it.
			Thread.detachNewThread { [input = dup(role.input)] in
				_ = signal(SIGPIPE, SIG_IGN)
				_ = text.withCString { Darwin.write(input, $0, strlen($0)) }
				Darwin.close(input)
			}
			if name == "nothing" || name == "no line end" { usleep(LauncherTimings.testPoll.microseconds); role.hangUp() }
			XCTAssertEqual(role.exit(), 64, name)
			XCTAssertEqual(role.rest(), [], name)
		}
		let silent = try LauncherRoleProcess([ManagedOllamaAPIWorker.probeFlag, "300"])
		XCTAssertEqual(silent.exit(), 64, "it does not wait for a request for ever")
	}

	func testAPortNobodyOpensIsAConnectionThatFailed() throws {
		let (descriptor, number) = try port(listening: false)
		defer { Darwin.close(descriptor) }
		let role = try LauncherRoleProcess([ManagedOllamaAPIWorker.probeFlag, "5000"])
		role.say(try probe(port: number, milliseconds: 5000))
		try assertEnds(role, "connect", 74)
	}

	/// This very process listens: it is not the installed server, so nothing is ever sent to it.
	func testAServerThatIsNotTheInstalledOneNeverHearsAnything() throws {
		let (descriptor, number) = try port(listening: true)
		defer { Darwin.close(descriptor) }
		let role = try LauncherRoleProcess([ManagedOllamaAPIWorker.probeFlag, "700"])
		role.say(try probe(port: number, milliseconds: 700))
		let accepted = accept(descriptor, nil, nil)
		XCTAssertGreaterThanOrEqual(accepted, 0)
		var bytes = [UInt8](repeating: 0, count: 64)
		XCTAssertEqual(Darwin.read(accepted, &bytes, bytes.count), 0, "it hangs up without a word")
		Darwin.close(accepted)
		try assertEnds(role, "deadline", 124)
	}

	func testEachStopSignalCancelsIt() throws {
		let (descriptor, number) = try port(listening: true)
		defer { Darwin.close(descriptor) }
		for stop in [SIGTERM, SIGINT, SIGHUP] {
			let role = try LauncherRoleProcess([ManagedOllamaAPIWorker.probeFlag, "20000"])
			role.say(try probe(port: number, milliseconds: 20_000))
			let accepted = accept(descriptor, nil, nil)
			XCTAssertEqual(kill(role.process, stop), 0)
			try assertEnds(role, "cancelled", 130)
			Darwin.close(accepted)
		}
	}
}
