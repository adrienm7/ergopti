// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedHTTPSlowReaderTests.swift

// ==============================================================================
// MODULE: Managed HTTP Slow Reader Tests
// DESCRIPTION:
// A whole transfer through the role's own process to a reader that is late and
// a role that is stopped in the middle of a write, and a server that never
// stops sending: every byte arrives once, and the time asked is kept.
// ==============================================================================

import Darwin
import Foundation
import Sparkle
import XCTest
@testable import ErgoptiPlus

final class ManagedHTTPSlowReaderTests: XCTestCase {
	private var folder: URL!
	private var program: String { folder.path + "/Fixture.app/Contents/MacOS/Launcher" }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("http-slow-" + UUID().uuidString).resolvingSymlinksInPath()
		let contents = folder.appendingPathComponent("Fixture.app/Contents")
		let shared = LuaSourceSelection.driverSubpath.replacingOccurrences(of: "/macos", with: "/_shared")
		let policy = contents.appendingPathComponent("Resources/" + shared + "/core/network/data/proxy_policy.json")
		for place in [contents.appendingPathComponent("MacOS"), contents.appendingPathComponent("Frameworks"), policy.deletingLastPathComponent()] {
			try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
		}
		let original = try OwnedProgramForwardingTests.launcherExecutable().path
		if link(original, program) != 0 { try FileManager.default.copyItem(atPath: original, toPath: program) }
		try FileManager.default.copyItem(at: Bundle(for: SPUUpdater.self).bundleURL, to: contents.appendingPathComponent("Frameworks/Sparkle.framework"))
		let information = ["CFBundleIdentifier": Identifiers.BundleIds.launcher + ".httpslow", "CFBundleExecutable": "Launcher",
			"CFBundlePackageType": "APPL", "CFBundleVersion": "1"]
		try PropertyListSerialization.data(fromPropertyList: information, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
		try JSONSerialization.data(withJSONObject: ["max_selections": 1]).write(to: policy)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	func testARoleStoppedInTheMiddleOfAWriteLosesAndRepeatsNothing() throws {
		let body = Data((0..<1_500_000).map { UInt8(truncatingIfNeeded: $0 &* 31 / 7) })
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", body: body) }
		let role = try LauncherRoleProcess(["--managed-http-worker", "20", "none"], at: program)
		defer { role.end() }
		let fields: [String: Any] = ["version": 1, "url": server.url("/a").absoluteString, "method": "GET", "headers": [[String]](),
			"timeout": NSNull(), "idle_timeout": 20, "direct": true]
		role.say(String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self))
		role.hangUp()
		var stream = Data(), part = [UInt8](repeating: 0, count: 7001), rounds = 0
		while true {
			// The pipe is full again after this wait, so the stop falls inside a write.
			if rounds < 40 {
				for _ in 0..<3 { usleep(LauncherTimings.testFastPoll.microseconds) }
				kill(role.process, SIGSTOP)
				usleep(LauncherTimings.testFastPoll.microseconds)
				kill(role.process, SIGCONT)
			}
			rounds += 1
			let count = Darwin.read(role.output, &part, part.count)
			guard count > 0 else { break }
			stream.append(contentsOf: part.prefix(count))
		}
		XCTAssertEqual(role.exit(), 0)
		var received = Data(), offset = 0, tags: [UInt8] = []
		while offset + 5 <= stream.count {
			let length = stream[offset..<(offset + 4)].reduce(0) { $0 << 8 | Int($1) }
			guard length > 0, offset + 4 + length <= stream.count else { break }
			tags.append(stream[offset + 4])
			if stream[offset + 4] == 68 { received.append(stream[(offset + 5)..<(offset + 4 + length)]) }
			offset += 4 + length
		}
		XCTAssertEqual(offset, stream.count, "only whole frames")
		XCTAssertEqual(tags.first, 72)
		XCTAssertEqual(tags.last, 67)
		XCTAssertTrue(received == body)
	}
}

/// A server that sends one byte again and again keeps every silence short: only the whole time ends it.
final class ManagedEndlessServerTests: XCTestCase {
	private func endless() throws -> (address: URL, stop: () -> Void) {
		#if os(Linux)
		let stream = Int32(SOCK_STREAM.rawValue)
		#else
		let stream = SOCK_STREAM
		#endif
		let listener = socket(AF_INET, stream, 0)
		var address = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
		address.sin_family = sa_family_t(AF_INET)
		address.sin_addr.s_addr = inet_addr("127.0.0.1")
		let bound = withUnsafeMutablePointer(to: &address) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
				Darwin.bind(listener, $0, length) == 0 && listen(listener, 1) == 0 && getsockname(listener, $0, &length) == 0
			}
		}
		guard bound else { throw CocoaError(.executableNotLoadable) }
		let stopped = ManagedLocked<Bool>(false), ended = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			let client = accept(listener, nil, nil)
			var heard = [UInt8](repeating: 0, count: 4096)
			_ = Darwin.read(client, &heard, heard.count)
			_ = "HTTP/1.1 200 OK\r\nContent-Length: 60000\r\n\r\n".withCString { Darwin.write(client, $0, strlen($0)) }
			let former = signal(SIGPIPE, SIG_IGN)
			while !stopped.value, Darwin.write(client, "x", 1) == 1 { usleep(LauncherTimings.testPoll.microseconds) }
			signal(SIGPIPE, former)
			Darwin.close(client)
			ended.signal()
		}
		let port = UInt16(bigEndian: address.sin_port)
		return (try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/a")), {
			stopped.change { $0 = true }
			ended.wait()
			Darwin.close(listener)
		})
	}

	func testAScriptThatNeverEndsIsLeftAtItsTime() throws {
		let server = try endless()
		defer { server.stop() }
		let started = ProcessInfo.processInfo.systemUptime
		XCTAssertNil(ManagedPACSource.load(server.address, deadline: started + 1.5, certificates: []))
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 5)
		let settled = ProcessInfo.processInfo.systemUptime + 10
		while ManagedPACSource.hasDebt && ProcessInfo.processInfo.systemUptime < settled { usleep(LauncherTimings.testFastPoll.microseconds) }
	}

	func testATransferThatNeverEndsIsLeftAtItsTime() throws {
		let server = try endless()
		defer { server.stop() }
		let request = ManagedHTTPRequest(url: server.address, method: "GET", headers: [], timeout: 2, idleTimeout: 20, direct: true)
		let started = ProcessInfo.processInfo.systemUptime
		XCTAssertEqual(ManagedHTTPWorker.execute(request, maximumSelections: 1, settingsProvider: { nil }, environment: [:]) { _ in true }, 74)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 6)
	}
}
