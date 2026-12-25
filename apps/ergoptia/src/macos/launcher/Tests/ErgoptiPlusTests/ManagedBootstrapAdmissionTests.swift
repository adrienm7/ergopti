// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedBootstrapAdmissionTests.swift

// ==============================================================================
// MODULE: Managed Bootstrap Admission Tests
// DESCRIPTION:
// The request and the network policy of a pinned download at the exact edge of
// what each field may hold, and which address reaches its server without the
// proxy.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedBootstrapAdmissionTests: XCTestCase {
	private let digest = String(repeating: "0123456789abcdef", count: 4)

	private func json(_ fields: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: fields) }

	private func request(_ changes: [String: Any?] = [:]) throws -> ManagedBootstrapRequest? {
		var fields: [String: Any] = ["version": 1, "url": "https://a.example/f", "sha256": digest, "output": "/o/f",
			"timeout_ms": 1000]
		for (key, value) in changes { fields[key] = value }
		return ManagedBootstrapRequest.parse(try json(fields))
	}

	func testEachFieldOfARequestKeepsItsExactLimits() throws {
		let stem = String(digest.dropLast()), longest = Int(Int32.max)
		let accepted: [[String: Any?]] = [
			["timeout_ms": 1], ["timeout_ms": longest], ["size": 1], ["idle_timeout_ms": 1], ["idle_timeout_ms": 1000],
			["sha256": stem + "0"], ["sha256": stem + "9"], ["sha256": stem + "a"],
			["output": "/o/a b~"], ["url": "https://a.example:1/f"], ["url": "https://a.example:65535/f"],
		]
		for changes in accepted { XCTAssertNotNil(try request(changes), "\(changes)") }
		let refused: [[String: Any?]] = [
			["version": 2], ["version": nil], ["timeout_ms": 0], ["timeout_ms": longest + 1], ["timeout_ms": -1],
			["size": 0], ["size": -1], ["size": NSNull()], ["idle_timeout_ms": 0], ["idle_timeout_ms": 1001],
			["sha256": stem], ["sha256": digest + "0"], ["sha256": stem + "/"], ["sha256": stem + ":"],
			["sha256": stem + "`"], ["sha256": stem + "g"], ["sha256": stem + "F"],
			["output": "/o/"], ["output": "/o/\u{1F}"], ["output": "/o/\u{7F}"], ["output": "o"],
			["url": "https://a.example/\u{1F}"], ["url": "https://a.example/\u{7F}"], ["url": "https:///f"],
			["url": "https://a.example:0/f"], ["url": "https://a.example:65536/f"], ["url": "https://u@a.example/f"],
		]
		for changes in refused { XCTAssertNil(try request(changes), "\(changes)") }
	}

	func testARequestIsAtMostSixtyFourKibibytes() throws {
		let fields: [String: Any] = ["version": 1, "url": "https://a.example/f", "sha256": digest, "output": "/o/f",
			"timeout_ms": 1000]
		let bytes = try json(fields)
		let padded = { (size: Int) in Data(repeating: 32, count: size - bytes.count) + bytes }
		XCTAssertNotNil(ManagedBootstrapRequest.parse(padded(65_536)))
		XCTAssertNil(ManagedBootstrapRequest.parse(padded(65_537)))
	}

	func testAnIntegerIsNeitherADecimalNorABooleanNorNegative() throws {
		XCTAssertEqual(ManagedBootstrapRequest.integer(NSNumber(value: 0)), 0)
		XCTAssertEqual(ManagedBootstrapRequest.integer(NSNumber(value: Int64.max)), .max)
		for value in [NSNumber(value: Float(1)), NSNumber(value: Double(1)), NSNumber(value: -1), NSNumber(value: true),
					  NSNumber(value: UInt64.max)] {
			XCTAssertNil(ManagedBootstrapRequest.integer(value), "\(value)")
		}
		XCTAssertNil(ManagedBootstrapRequest.integer("1"))
	}

	// MARK: - The network policy

	private func policy(_ changes: [String: Any] = [:], loopback: [String: Any] = [:]) throws -> ManagedBootstrapPolicy? {
		let addresses: [String: Any] = ["dns_hosts": ["localhost"], "dns_suffixes": [".localhost"],
			"ipv4_cidrs": ["127.0.0.0/8"], "ipv6_addresses": ["::1"]]
		let fields: [String: Any] = ["schema_version": 1, "max_selections": 8, "redirects": ["max_hops": 5],
			"selected_proxy_bypass": "environment", "environment_bypass_precedence": ["no_proxy", "NO_PROXY"],
			"loopback": addresses.merging(loopback) { $1 }]
		return ManagedBootstrapPolicy.parse(try json(fields.merging(changes) { $1 }))
	}

	func testEachFieldOfThePolicyKeepsItsExactLimits() throws {
		for changes in [["max_selections": 1], ["max_selections": 4096], ["redirects": ["max_hops": 0]],
						["redirects": ["max_hops": Int(Int32.max)]], ["environment_bypass_precedence": ["a ~"]]] as [[String: Any]] {
			XCTAssertNotNil(try policy(changes), "\(changes)")
		}
		for changes in [["max_selections": 4097], ["redirects": ["max_hops": Int(Int32.max) + 1]], ["schema_version": 2],
						["selected_proxy_bypass": "system"], ["environment_bypass_precedence": []],
						["environment_bypass_precedence": [""]], ["environment_bypass_precedence": ["a\u{1F}"]],
						["environment_bypass_precedence": ["a\u{7F}"]]] as [[String: Any]] {
			XCTAssertNil(try policy(changes), "\(changes)")
		}
		for loopback in [["ipv4_cidrs": ["127.0.0.0"]], ["ipv4_cidrs": ["::/0"]], ["ipv4_cidrs": ["127.0.0.0/33"]],
						 ["ipv6_addresses": ["127.0.0.1"]], ["ipv6_addresses": ["one"]], ["dns_hosts": [String]()],
						 ["dns_suffixes": ["a", "a"]]] as [[String: Any]] {
			XCTAssertNil(try policy(loopback: loopback), "\(loopback)")
		}
	}

	/// Whether a server is reached directly under one exception list.
	private func direct(_ url: String, _ list: String = "") throws -> Bool {
		try XCTUnwrap(policy()).direct(try XCTUnwrap(URL(string: url)), environment: ["no_proxy": list])
	}

	func testTheThisComputerNamesNeedNoList() throws {
		for url in ["https://localhost./f", "https://a.localhost../f", "https://LOCALHOST/f", "https://127.0.0.1/f",
					"https://[::1]/f"] {
			XCTAssertTrue(try direct(url), url)
		}
		for url in ["https://notlocalhost/f", "https://128.0.0.1/f", "https://[::2]/f", "https://localhost.example/f"] {
			XCTAssertFalse(try direct(url), url)
		}
	}

	func testANetworkCoversExactlyItsPrefix() throws {
		let covered = [("172.16.0.0/12", "172.31.255.255"), ("10.0.0.0/8", "10.9.9.9"), ("0.0.0.0/0", "203.0.113.9"),
			("192.0.2.4/32", "192.0.2.4"), ("192.0.2.0/31", "192.0.2.1")]
		for (network, host) in covered { XCTAssertTrue(try direct("https://\(host)/f", network), network) }
		let outside = [("172.16.0.0/12", "172.32.0.0"), ("10.0.0.0/8", "11.0.0.0"), ("192.0.2.4/32", "192.0.2.5"),
			("192.0.2.0/31", "192.0.2.2"), ("10.0.0.0/-1", "11.0.0.0"), ("10.0.0.0/x", "11.0.0.0"),
			("10.0.0.0/0/1", "11.0.0.0"), ("::/0", "11.0.0.0"), ("10.0.0.0/33", "11.0.0.0")]
		for (network, host) in outside { XCTAssertFalse(try direct("https://\(host)/f", network), network) }
		XCTAssertTrue(try direct("https://[2001:db8:8000::1]/f", "2001:db8:8000::/33"))
		XCTAssertFalse(try direct("https://[2001:db8:7fff::1]/f", "2001:db8:8000::/33"))
		XCTAssertFalse(try direct("https://[2001:db8::1]/f", "0.0.0.0/0"))
	}

	func testAListedNameCoversItselfAndWhatIsBelowIt() throws {
		for list in ["corp.example", " CORP.example. ", "http://corp.example", "https://corp.example:443/path",
					 "other,corp.example", ",,corp.example", ".corp.example", "**.corp.example", "x, * "] {
			XCTAssertTrue(try direct("https://a.corp.example./f", list), list)
		}
		for list in ["", ",", ".", "*.", "orp.example", "corp.example:80", "a.corp.example.org", "u@corp.example",
					 ":p@corp.example", "b.corp.example", "[corp.example", "http://"] {
			XCTAssertFalse(try direct("https://a.corp.example/f", list), list)
		}
		XCTAssertTrue(try direct("https://[2001:db8::1]/f", "2001:0db8::1"), "one address, two spellings")
		XCTAssertTrue(try direct("https://[2001:db8::1]/f", "[2001:db8::1]"))
		XCTAssertFalse(try direct("https://[2001:db8::1]/f", "[2001:db8::2]"))
	}
}
