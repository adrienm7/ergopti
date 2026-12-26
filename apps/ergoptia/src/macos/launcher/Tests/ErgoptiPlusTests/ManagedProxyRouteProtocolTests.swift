// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedProxyRouteProtocolTests.swift

// ==============================================================================
// MODULE: Managed Proxy Route Protocol Tests
// DESCRIPTION:
// What the shell that starts a daemon reads of the proxy-route role: its exit
// codes, its one line on each stream, and the limits of the host, the port, the
// origin and the budget it accepts.
// ==============================================================================

import CFNetwork
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedProxyRouteProtocolTests: XCTestCase {
	private let registry = "https://registry.example/"
	private var folder: URL!

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("proxy-route-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func route(host: String, port: NSNumber) -> [String: Any] {
		[kCFProxyTypeKey as String: kCFProxyTypeHTTP as String,
		 kCFProxyHostNameKey as String: host, kCFProxyPortNumberKey as String: port]
	}

	/// Runs the role and reads back both of its streams.
	private func role(budget: String) throws -> (status: Int32, out: String, errors: String) {
		let files = [folder.path + "/out", folder.path + "/errors"]
		var saved: [Int32] = []
		fflush(nil)
		for (stream, file) in zip([STDOUT_FILENO, STDERR_FILENO], files) {
			let writing = Darwin.open(file, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
			saved.append(dup(stream))
			dup2(writing, stream)
			Darwin.close(writing)
		}
		let status = ManagedProxyRouteWorker.run(arguments: ["x", "--managed-proxy-route", registry, budget],
			settingsProvider: { nil })
		fflush(nil)
		for (stream, previous) in zip([STDOUT_FILENO, STDERR_FILENO], saved) {
			dup2(previous, stream)
			Darwin.close(previous)
		}
		return (status, try String(contentsOfFile: files[0], encoding: .utf8),
				try String(contentsOfFile: files[1], encoding: .utf8))
	}

	func testARefusalIsOneStageLineOnStandardErrorAndExit78() throws {
		// Both ends of the budget range reach the lookup, which finds no settings.
		for budget in ["0.5", "8", "120"] {
			let answer = try role(budget: budget)
			XCTAssertEqual(answer.status, 78, budget)
			XCTAssertEqual(answer.out, "", budget)
			XCTAssertEqual(answer.errors, "STAGE native_proxy_lookup\n", budget)
		}
	}

	func testAMalformedCallExits64() {
		XCTAssertEqual(ManagedProxyRouteWorker.run(arguments: ["x", "--managed-proxy-route", registry],
			settingsProvider: { nil }), 64)
	}

	func testAHostNameHasAtMost253Bytes() {
		let longest = String(repeating: "a", count: 253)
		XCTAssertEqual(ManagedProxyRouteWorker.text(for: route(host: longest, port: 80)), "http://" + longest + ":80")
		XCTAssertNil(ManagedProxyRouteWorker.text(for: route(host: longest + "a", port: 80)))
	}

	func testAPortIsAWholeNumberFromOneTo65535() {
		for port in [1, 65535] {
			XCTAssertEqual(ManagedProxyRouteWorker.text(for: route(host: "p.example", port: NSNumber(value: port))),
				"http://p.example:\(port)")
		}
		for port in [NSNumber(value: 65536), NSNumber(value: -1), NSNumber(value: 3128.5), NSNumber(value: true)] {
			XCTAssertNil(ManagedProxyRouteWorker.text(for: route(host: "p.example", port: port)), "\(port)")
		}
	}

	func testEachCredentialFragmentAndControlCharacterOfAnOriginIsRefused() {
		for origin in ["https://user@registry.example/", "https://:secret@registry.example/",
			"https://registry.example/#part", "https:///path", "https://registry.example/a\u{7F}b"] {
			XCTAssertNil(ManagedProxyRouteWorker.origin(origin), origin.debugDescription)
		}
		// The first character after the space is an ordinary one.
		XCTAssertNotNil(ManagedProxyRouteWorker.origin("https://registry.example/a!b"))
	}

	func testARemainingBudgetUnderOneSecondStillProbes() {
		let choices = [route(host: "live.example", port: 3128), route(host: "last.example", port: 80)]
		let answer = ManagedProxyRouteWorker.outcome(.success(choices), deadline: 0.5,
			probe: { _, _, _ in true }, now: { 0 })
		XCTAssertEqual(answer.route, "http://live.example:3128")
	}

	func testAProbeThatEndsExactlyOnTheDeadlineIsTooLate() {
		let choices = [route(host: "slow.example", port: 3128), route(host: "last.example", port: 80)]
		var clock = 0.0
		let answer = ManagedProxyRouteWorker.outcome(.success(choices), deadline: 1,
			probe: { _, _, _ in clock = 1; return true }, now: { clock })
		XCTAssertNil(answer.route)
		XCTAssertEqual(answer.stage, "native_dispatch_deadline")
	}

	func testAnEndlessProbeBudgetIsRefused() {
		XCTAssertFalse(ManagedProxyRouteWorker.tcpReachable(host: "127.0.0.1", port: 9, budget: .infinity))
	}
}
