// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedHTTPRoleEdgeTests.swift

// ==============================================================================
// MODULE: Managed HTTP Role Edge Tests
// DESCRIPTION:
// The request process at its edges: waits and budgets under a second, a single
// selection, a reader that left, an input that cannot be read and a caller that
// disappeared.
// ==============================================================================

import Darwin
import Foundation
import Sparkle
import XCTest
@testable import ErgoptiPlus

final class ManagedHTTPRoleEdgeTests: XCTestCase {
	private var folder: URL!
	private var contents: URL { folder.appendingPathComponent("Fixture.app/Contents") }
	private var program: String { contents.path + "/MacOS/Launcher" }
	private var policy: URL {
		let shared = LuaSourceSelection.driverSubpath.replacingOccurrences(of: "/macos", with: "/_shared")
		return contents.appendingPathComponent("Resources/" + shared + "/core/network/data/proxy_policy.json")
	}

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("http-edge-" + UUID().uuidString).resolvingSymlinksInPath()
		for place in [contents.appendingPathComponent("MacOS"), contents.appendingPathComponent("Frameworks"), policy.deletingLastPathComponent()] {
			try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
		}
		let original = try OwnedProgramForwardingTests.launcherExecutable().path
		if link(original, program) != 0 { try FileManager.default.copyItem(atPath: original, toPath: program) }
		try FileManager.default.copyItem(at: Bundle(for: SPUUpdater.self).bundleURL, to: contents.appendingPathComponent("Frameworks/Sparkle.framework"))
		let information = ["CFBundleIdentifier": Identifiers.BundleIds.launcher + ".httpedge", "CFBundleExecutable": "Launcher",
			"CFBundlePackageType": "APPL", "CFBundleVersion": "1"]
		try PropertyListSerialization.data(fromPropertyList: information, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
		try JSONSerialization.data(withJSONObject: ["max_selections": 1]).write(to: policy)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func request(_ url: String, timeout: Any = 20, idle: Double = 5) throws -> String {
		let fields: [String: Any] = ["version": 1, "url": url, "method": "GET", "headers": [[String]](),
			"timeout": timeout, "idle_timeout": idle, "direct": true]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self)
	}

	private func exit(_ words: String, idle: String = "5", budget: String = "20") throws -> Int32? {
		let role = try LauncherRoleProcess(["--managed-http-worker", idle, budget], at: program)
		defer { role.end() }
		role.say(words)
		role.hangUp()
		var bytes = [UInt8](repeating: 0, count: 65_536)
		while Darwin.read(role.output, &bytes, bytes.count) > 0 {}
		return role.exit()
	}

	func testAWaitAndABudgetOfOneSecondOrLessAreServed() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK") }
		let url = server.url("/a").absoluteString
		XCTAssertEqual(try exit(try request(url, idle: 0.5), idle: "0.5"), 0)
		XCTAssertEqual(try exit(try request(url, timeout: 1), budget: "1"), 0)
		XCTAssertEqual(server.requests.count, 2)
	}

	func testAWaitWithoutEndIsNoWait() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK") }
		XCTAssertEqual(try exit(try request(server.url("/a").absoluteString), idle: "inf"), 64)
		XCTAssertEqual(server.requests.count, 0)
	}

	func testAReaderThatLeftEndsTheRoleWithItsStatus() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", body: Data("x".utf8)) }
		let former = signal(SIGPIPE, SIG_DFL)
		defer { signal(SIGPIPE, former) }
		let role = try LauncherRoleProcess(["--managed-http-worker", "5", "none"], at: program)
		defer { role.end() }
		role.stopListening()
		role.say(try request(server.url("/a").absoluteString, timeout: NSNull()))
		role.hangUp()
		XCTAssertEqual(role.exit(), 74)
	}

	func testAnInputThatCannotBeReadIsAFailure() {
		let former = signal(SIGPIPE, SIG_IGN)
		defer { signal(SIGPIPE, former) }
		let unreadable = Darwin.open(folder.path, O_RDONLY), saved = dup(STDIN_FILENO)
		dup2(unreadable, STDIN_FILENO)
		Darwin.close(unreadable)
		let status = ManagedHTTPWorker.run(arguments: ["launcher", "--managed-http-worker", "5", "none"])
		dup2(saved, STDIN_FILENO)
		Darwin.close(saved)
		XCTAssertEqual(status, 74)
	}

	/// The shell that started it leaves while it still waits for its request.
	func testARoleWhoseCallerDisappearedEndsByItself() throws {
		let script = folder.path + "/starter"
		try "#!/bin/sh\nexec 4<&0\n'\(program)' --managed-http-worker 5 none <&4 &\nsleep 0.5\n"
			.write(toFile: script, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(script, 0o755), 0)
		let starter = try LauncherRoleProcess([], at: script)
		defer { starter.end() }
		XCTAssertEqual(starter.exit(), 0)
		// Its input stays open here: only the loss of its caller can end it.
		var event = pollfd(fd: starter.output, events: Int16(POLLIN), revents: 0)
		XCTAssertEqual(Darwin.poll(&event, 1, 10_000), 1, "it closed its output")
		var byte: UInt8 = 0
		XCTAssertEqual(Darwin.read(starter.output, &byte, 1), 0)
	}
}
