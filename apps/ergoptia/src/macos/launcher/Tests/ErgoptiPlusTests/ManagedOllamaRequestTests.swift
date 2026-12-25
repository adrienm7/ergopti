// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedOllamaRequestTests.swift

// ==============================================================================
// MODULE: Managed Ollama Request Tests
// DESCRIPTION:
// A request to the local model server names one program, one process and two
// routes only: each field is taken to its limit and one step past it.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedOllamaRequestTests: XCTestCase {
	private let home = "/private/home"
	private let session = String(repeating: "a", count: 64), challenge = String(repeating: "0", count: 63) + "9", operation = String(repeating: "f", count: 32)

	private func headers(_ body: String, post: Bool) -> [[String]] {
		let digest = SHA256.hash(data: Data(body.utf8)).map { String(format: "%02x", $0) }.joined()
		return [["X-Ergopti-Native-Session", session], ["X-Ergopti-Native-Challenge", challenge], ["X-Ergopti-Native-Body-SHA256", digest]]
			+ (post ? [["X-Ergopti-Native-Operation", operation]] : [])
	}
	private var probe: [String: Any] {
		["version": 1, "executable": home + "/\(kMacOSSupportHomeRelativePath)/ollama-native-http/ollama", "device": "0", "inode": "2", "port": 11434, "timeout_ms": 5000]
	}
	private func request(post: Bool = true, body: String = "{}") -> [String: Any] {
		probe.merging(["pid": 42, "start_seconds": "7", "start_microseconds": "0", "method": post ? "POST" : "GET",
					   "path": post ? "/api/pull" : "/api/ergopti-native-http-admission", "headers": headers(body, post: post), "body": body, "idle_ms": 900]) { $1 }
	}
	private func parse(_ fields: [String: Any], discovery: Bool = false, home: String? = nil) throws -> ManagedOllamaRequest? {
		ManagedOllamaRequest.parse(try JSONSerialization.data(withJSONObject: fields), discovery: discovery, home: home ?? self.home)
	}
	private func accepts(_ key: String, _ value: Any?, in fields: [String: Any]? = nil, discovery: Bool = false) throws -> Bool {
		var fields = fields ?? (discovery ? probe : request())
		fields[key] = value
		return try parse(fields, discovery: discovery) != nil
	}

	func testARequestIsReadWhole() throws {
		let post = try XCTUnwrap(try parse(request()))
		XCTAssertEqual(post.port, 11434); XCTAssertEqual(post.device, 0); XCTAssertEqual(post.inode, 2)
		XCTAssertEqual(post.milliseconds, 5000); XCTAssertEqual(post.idleMilliseconds, 900)
		XCTAssertEqual(post.method, "POST"); XCTAssertEqual(post.path, "/api/pull"); XCTAssertEqual(post.body, Data("{}".utf8))
		XCTAssertEqual(post.headers.map { [$0.0, $0.1] }, headers("{}", post: true))
		let expected = try XCTUnwrap(post.expected)
		XCTAssertEqual(expected.pid, 42); XCTAssertEqual(expected.uid, geteuid()); XCTAssertEqual(expected.start_seconds, 7)
		XCTAssertEqual(expected.start_microseconds, 0); XCTAssertEqual(expected.inode, 2)
		XCTAssertNotNil(try parse(request(post: false, body: "")))
		let seen = try XCTUnwrap(try parse(probe, discovery: true))
		XCTAssertEqual(seen.idleMilliseconds, 5000); XCTAssertNil(seen.expected); XCTAssertNil(seen.method); XCTAssertEqual(seen.body, Data())
	}

	func testEachNumberStopsAtItsLimit() throws {
		let limits: [(String, [Any], [Any])] = [
			("version", [1], [0, 2, true, "1"]), ("device", ["0", "4294967295"], ["4294967296", "", "00", "-1", 1, "1:", "1/", "?"]), ("inode", ["1", "9", "10", "18446744073709551615"], ["0", "01", "18446744073709551616"]),
			("port", [1024, 65535], [1023, 65536, 0, "1024"]), ("timeout_ms", [1, 2_147_483_647, NSNull()], [0, 2_147_483_648, "1"]),
			("idle_ms", [1, 2_147_483_647], [0, 2_147_483_648, NSNull()]), ("pid", [1, 2_147_483_647], [0, 2_147_483_648, "1"]),
			("start_seconds", ["1"], ["0", 1]), ("start_microseconds", ["0", "999999"], ["1000000", 0]),
		]
		for (key, good, bad) in limits {
			for value in good { XCTAssertTrue(try accepts(key, value), "\(key) \(value)") }
			for value in bad { XCTAssertFalse(try accepts(key, value), "\(key) \(value)") }
		}
		XCTAssertFalse(try accepts("timeout_ms", NSNull(), discovery: true), "a probe always ends")
		XCTAssertEqual(try parse(request().merging(["timeout_ms": NSNull()]) { $1 })?.milliseconds, nil)
	}

	func testOnlyTheExactFieldsAreAccepted() throws {
		for key in request().keys { XCTAssertFalse(try accepts(key, nil), key) }
		for key in probe.keys { XCTAssertFalse(try accepts(key, nil, discovery: true), key) }
		XCTAssertFalse(try accepts("more", 1)); XCTAssertFalse(try accepts("more", 1, discovery: true))
		XCTAssertNil(try parse(request(), discovery: true)); XCTAssertNil(try parse(probe))
		XCTAssertFalse(try accepts("source_alias", ["version": 1])); XCTAssertFalse(try accepts("source_alias", NSNull()))
		let alias: [String: Any] = ["version": 1, "nonce": operation, "directory_device": "1", "directory_inode": "2", "ancestor_device": "3", "ancestor_inode": "4",
									"lease_device": "5", "lease_inode": "6", "binary_sha256": session]
		XCTAssertEqual(try parse(request().merging(["source_alias": alias]) { $1 })?.sourceAlias?.nonce, operation)
		XCTAssertEqual(try parse(probe.merging(["source_alias": alias]) { $1 }, discovery: true)?.sourceAlias?.leaseInode, 6)
		XCTAssertNil(ManagedOllamaRequest.parse(Data("[]".utf8), discovery: true, home: home))
	}

	func testTheProgramIsTheOneOfThisAccount() throws {
		XCTAssertFalse(try accepts("executable", "/tmp/ollama"))
		var fields = probe
		fields["executable"] = "relative/\(kMacOSSupportHomeRelativePath)/ollama-native-http/ollama"
		XCTAssertNil(try parse(fields, discovery: true, home: "relative"))
		fields["executable"] = URL(fileURLWithPath: "relative").appendingPathComponent(kMacOSSupportHomeRelativePath + "/ollama-native-http/ollama").standardizedFileURL.path
		XCTAssertNil(try parse(fields, discovery: true, home: "relative"))
		fields["executable"] = URL(fileURLWithPath: "/a\0b").appendingPathComponent(kMacOSSupportHomeRelativePath + "/ollama-native-http/ollama").standardizedFileURL.path
		XCTAssertNil(try parse(fields, discovery: true, home: "/a\0b"))
	}

	func testARequestIsBounded() throws {
		let data = try JSONSerialization.data(withJSONObject: probe)
		XCTAssertNotNil(ManagedOllamaRequest.parse(data + Data(repeating: 32, count: 131_072 - data.count), discovery: true, home: home))
		XCTAssertNil(ManagedOllamaRequest.parse(data + Data(repeating: 32, count: 131_073 - data.count), discovery: true, home: home))
		XCTAssertNotNil(try parse(request(body: String(repeating: "x", count: 65_536))))
		XCTAssertNil(try parse(request(body: String(repeating: "x", count: 65_537))))
	}

	func testOnlyTheTwoRoutesAreOpen() throws {
		for (method, path) in [("GET", "/api/pull"), ("POST", "/api/ergopti-native-http-admission"), ("GET", "/api/tags"), ("POST", "/api/delete"), ("DELETE", "/api/pull")] {
			for post in [true, false] {
				let fields = request(post: post, body: "").merging(["method": method, "path": path]) { $1 }
				XCTAssertNil(try parse(fields), "\(method) \(path)")
			}
		}
		XCTAssertNil(try parse(request(post: false, body: "x")), "a GET says nothing")
		XCTAssertNil(try parse(request().merging(["headers": headers("{}", post: false)]) { $1 }), "a POST names its operation")
		XCTAssertNotNil(try parse(request(post: false, body: "").merging(["headers": headers("", post: true)]) { $1 }), "a GET may")
	}

	func testEachHeaderHasItsNameAndItsForm() throws {
		let good = headers("{}", post: true)
		func accepts(_ change: (inout [[String]]) -> Void) throws -> Bool {
			var list = good
			change(&list)
			return try parse(request().merging(["headers": list]) { $1 }) != nil
		}
		XCTAssertTrue(try accepts { $0.reverse() })
		XCTAssertTrue(try accepts { $0[0][0] = "x-ergopti-native-session" })
		let digit = String(repeating: "a", count: 63)
		XCTAssertTrue(try accepts { $0[0][1] = digit + "9" }); XCTAssertTrue(try accepts { $0[0][1] = digit + "0" }); XCTAssertTrue(try accepts { $0[0][1] = digit + "f" })
		let changes: [(String, (inout [[String]]) -> Void)] = [
			("a foreign header", { $0.append(["Cookie", "x"]) }), ("a foreign name", { $0[3][0] = "Cookie" }), ("twice the same", { $0[3] = $0[0] }),
			("twice, another case", { $0[3] = ["x-ergopti-native-session", $0[0][1]] }), ("a name alone", { $0[0] = ["X-Ergopti-Native-Session"] }),
			("three words", { $0[0].append("x") }), ("empty", { $0[0][1] = "" }), ("short", { $0[0][1] = digit }), ("long", { $0[0][1] = digit + "aa" }),
			("capitals", { $0[0][1] = digit + "A" }), ("past f", { $0[0][1] = digit + "g" }), ("past 9", { $0[0][1] = digit + ":" }), ("before 0", { $0[0][1] = digit + "/" }),
			("before a", { $0[0][1] = digit + "`" }),
			("a line end", { $0[0][1] = digit + "\n" }), ("a long operation", { $0[3][1] = String(repeating: "f", count: 64) }),
			("another body's digest", { $0[2][1] = String(repeating: "0", count: 64) }), ("two", { $0 = Array($0.prefix(2)) }), ("none", { $0 = [] }),
			("no session", { $0.remove(at: 0) }), ("no challenge", { $0.remove(at: 1) }), ("no digest", { $0.remove(at: 2) }),
		]
		for (name, change) in changes { XCTAssertFalse(try accepts(change), name) }
		let get = headers("", post: true)
		for missing in 0..<3 {
			var list = get
			list.remove(at: missing)
			XCTAssertNil(try parse(request(post: false, body: "").merging(["headers": list]) { $1 }), "\(missing)")
		}
	}
}
