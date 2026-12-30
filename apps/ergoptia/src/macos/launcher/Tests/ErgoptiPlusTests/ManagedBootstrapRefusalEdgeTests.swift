// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedBootstrapRefusalEdgeTests.swift

// ==============================================================================
// MODULE: Managed Bootstrap Refusal Edge Tests
// DESCRIPTION:
// The edges of what a fresh machine's download admits: exception lists that look
// like names or networks, frames one byte too long, and a waiting file whose
// name, folder or descriptor stopped being its own.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedBootstrapRefusalEdgeTests: XCTestCase {
	private var folder: URL!
	private let body = Data("artifact".utf8)
	private var digest: String { SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined() }
	private var output: String { folder.path + "/archive" }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
			.appendingPathComponent("bootstrap-edges-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
			attributes: [.posixPermissions: 0o700])
	}
	override func tearDownWithError() throws {
		try? FileManager.default.removeItem(atPath: folder.path + "-former")
		try FileManager.default.removeItem(at: folder)
	}

	// MARK: - Addresses and exception lists

	private func policy(cidrs: [String] = ["127.0.0.0/8"]) throws -> ManagedBootstrapPolicy? {
		let loopback: [String: Any] = ["dns_hosts": ["localhost"], "dns_suffixes": [".localhost"],
			"ipv4_cidrs": cidrs, "ipv6_addresses": ["::1"]]
		return ManagedBootstrapPolicy.parse(try JSONSerialization.data(withJSONObject: ["schema_version": 1,
			"max_selections": 8, "redirects": ["max_hops": 5], "selected_proxy_bypass": "environment",
			"environment_bypass_precedence": ["no_proxy"], "loopback": loopback] as [String: Any]))
	}

	private func direct(_ url: String, _ list: String = "") throws -> Bool {
		try XCTUnwrap(policy()).direct(try XCTUnwrap(URL(string: url)), environment: ["no_proxy": list])
	}

	func testAnAddressWithoutAServerIsNotDirect() throws {
		XCTAssertFalse(try direct("mailto:someone", "*"))
	}

	func testASuffixAloneIsNotANameUnderIt() throws {
		XCTAssertFalse(try direct("https://.localhost/f"))
	}

	func testAListedAddressCoversNoOtherServer() throws {
		XCTAssertFalse(try direct("https://a.corp.example/f", "192.0.2.1"))
		XCTAssertFalse(try direct("https://192.0.2.2/f", "192.0.2.1"))
		XCTAssertTrue(try direct("https://192.0.2.1/f", "192.0.2.1"))
	}

	func testANetworkSpelledWrongCoversNoNetwork() throws {
		XCTAssertFalse(try direct("https://10.9.9.9/f", "10.0.0.0//8"))
		XCTAssertFalse(try direct("https://[2001:db8::1]/f", "2001:db8::1/129"))
		XCTAssertTrue(try direct("https://[2001:db8::1]/f", "2001:db8::1/128"))
		XCTAssertNotNil(try policy(cidrs: ["127.0.0.1/32"]), "the whole address is a prefix too")
	}

	func testASpaceIsNoControlCharacterInAnAddress() throws {
		let fields: [String: Any] = ["version": 1, "url": "https://a.example/a b", "sha256": String(repeating: "0", count: 64),
			"output": "/o/f", "timeout_ms": 1000]
		XCTAssertNotNil(ManagedBootstrapRequest.parse(try JSONSerialization.data(withJSONObject: fields)))
	}

	// MARK: - The answer's frames

	private var kept = 0
	private var left: TimeInterval = 1
	private func collector() -> ManagedBootstrapCollector {
		kept = 0
		left = 1
		return ManagedBootstrapCollector(maximumBytes: nil, remaining: { self.left }) { self.kept += $0.count; return true }
	}

	/// A frame built by hand: `extra` makes its announced length wrong.
	private func frame(_ tag: UInt8, _ bytes: Data, extra: Int = 0) -> Data {
		let count = UInt32(bytes.count + 1 + extra)
		return Data([UInt32(24), 16, 8, 0].map { UInt8((count >> $0) & 255) } + [tag]) + bytes
	}
	private func json(_ tag: UInt8, _ fields: [String: Any]) -> Data { frame(tag, try! JSONSerialization.data(withJSONObject: fields)) }
	private var headers: Data { json(72, ["version": 1, "status": 200, "headers": [[String]]()]) }
	private func end(success: Bool = true) -> Data { json(67, ["version": 1, "success": success, "reason": "complete"]) }

	private func answered() -> ManagedBootstrapCollector {
		let whole = collector()
		XCTAssertTrue(whole.consume(headers))
		XCTAssertTrue(whole.consume(frame(68, body)))
		return whole
	}

	func testNothingIsClaimedBeforeAnythingIsHeard() {
		let silent = collector()
		XCTAssertFalse(silent.successfulTerminal)
		XCTAssertFalse(silent.terminal)
		XCTAssertFalse(silent.verified(digest: digest, size: nil))
	}

	func testAFrameIsAtMostOneByteShortOfTheLargestPayload() {
		let largest = ManagedHTTPFrame.maximumPayload - 1
		let whole = answered()
		XCTAssertTrue(whole.consume(frame(68, Data(count: largest))))
		XCTAssertFalse(whole.consume(frame(68, Data(count: largest + 1))))
		XCTAssertEqual(whole.failure, "protocol")
		XCTAssertEqual(kept, body.count + largest)
	}

	func testAFrameWhoseLengthOrKindIsWrongWritesNothing() {
		for wrong in [frame(68, body, extra: 1), frame(68, body, extra: -1), frame(88, body)] {
			let read = collector()
			XCTAssertTrue(read.consume(headers))
			XCTAssertFalse(read.consume(wrong))
			XCTAssertEqual(read.failure, "protocol")
			XCTAssertEqual(kept, 0)
		}
	}

	func testNoByteIsTakenAfterAFailure() {
		let read = answered()
		XCTAssertFalse(read.consume(headers), "headers come once")
		XCTAssertFalse(read.consume(frame(68, body)))
		XCTAssertEqual(kept, body.count)
	}

	func testAWholeAnswerStopsBeingVerifiedByAFailureALateTimeOrARefusedEnd() {
		let extra = answered()
		XCTAssertTrue(extra.consume(end()))
		XCTAssertFalse(extra.consume(end()))
		XCTAssertFalse(extra.verified(digest: digest, size: nil), "a frame followed the end")

		let late = answered()
		XCTAssertTrue(late.consume(end()))
		left = 0
		XCTAssertFalse(late.verified(digest: digest, size: nil))

		let refused = answered()
		XCTAssertTrue(refused.consume(end(success: false)))
		XCTAssertFalse(refused.verified(digest: digest, size: nil))
	}

	// MARK: - The waiting file

	private func written() throws -> ManagedBootstrapSpool {
		let spool = try XCTUnwrap(ManagedBootstrapSpool(output: output))
		XCTAssertTrue(spool.write(body, remaining: { 1 }))
		return spool
	}

	private func capture() throws -> String {
		let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
		return folder.path + "/" + (try XCTUnwrap(names.first { $0.hasPrefix(".ergopti-bootstrap.") }))
	}

	/// The spool's own descriptor, found by the file it holds.
	private func descriptor(of path: String) throws -> Int32 {
		var named = stat()
		XCTAssertEqual(lstat(path, &named), 0)
		return try XCTUnwrap((0..<1024).map { Int32($0) }.first { number in
			var held = stat()
			return fstat(number, &held) == 0 && held.st_dev == named.st_dev && held.st_ino == named.st_ino
		})
	}

	/// Puts another opening of a file behind the spool's descriptor.
	private func reopen(_ path: String, _ flags: Int32) throws {
		let held = try descriptor(of: path)
		let other = Darwin.open(path, flags)
		XCTAssertGreaterThanOrEqual(other, 0)
		XCTAssertEqual(dup2(other, held), held)
		Darwin.close(other)
	}

	func testAWriteTheSystemRefusesIsReportedAtOnce() throws {
		let spool = try written()
		try reopen(try capture(), O_RDONLY)
		var asked = 0
		XCTAssertFalse(spool.write(body) { asked += 1; return asked < 50 ? 1 : 0 })
		XCTAssertEqual(asked, 1)
		_ = spool.close(success: false)
	}

	func testAReadTheSystemRefusesIsReportedAtOnce() throws {
		let spool = try written()
		try reopen(try capture(), O_WRONLY)
		var asked = 0
		XCTAssertFalse(spool.verify(digest: digest, bytes: Int64(body.count)) { asked += 1; return asked < 50 ? 1 : 0 })
		XCTAssertEqual(asked, 2)
		_ = spool.close(success: false)
	}

	func testATimeThatEndsAfterTheLastByteWasReadStillRefuses() throws {
		let spool = try written()
		// Once before reading, once for the bytes, once for their end, once after.
		var asked = 0
		XCTAssertFalse(spool.verify(digest: digest, bytes: Int64(body.count)) { asked += 1; return asked < 4 ? 1 : 0 })
		asked = 0
		XCTAssertTrue(spool.verify(digest: digest, bytes: Int64(body.count)) { asked += 1; return asked < 5 ? 1 : 0 })
		_ = spool.close(success: false)
	}

	func testAFileThatTookTheWaitingNameIsNeverRemoved() throws {
		let spool = try written(), name = try capture()
		XCTAssertEqual(rename(name, folder.path + "/moved"), 0)
		try Data("mine".utf8).write(to: URL(fileURLWithPath: name))
		XCTAssertFalse(spool.close(success: false))
		XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: name)), Data("mine".utf8))
	}

	func testAPublicationReplacedBeforeAFailureIsNotCalledClean() throws {
		let spool = try written()
		XCTAssertTrue(spool.publish(bytes: Int64(body.count), remaining: { 1 }))
		XCTAssertEqual(unlink(output), 0)
		try Data("mine".utf8).write(to: URL(fileURLWithPath: output))
		XCTAssertFalse(spool.close(success: false))
		XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: output)), Data("mine".utf8))
	}

	private func replaceFolder() throws {
		XCTAssertEqual(rename(folder.path, folder.path + "-former"), 0)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
			attributes: [.posixPermissions: 0o700])
	}

	func testAPublicationInAFolderThatWasReplacedIsNotASuccess() throws {
		let spool = try written()
		XCTAssertTrue(spool.publish(bytes: Int64(body.count), remaining: { 1 }))
		try replaceFolder()
		XCTAssertFalse(spool.close(success: true))
	}

	func testNothingIsPublishedIntoAFolderAlreadyReplaced() throws {
		let spool = try written()
		try replaceFolder()
		XCTAssertFalse(spool.publish(bytes: Int64(body.count), remaining: { 1 }))
		XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path + "-former/archive"))
		_ = spool.close(success: false)
	}

	/// Closing twice must not close a descriptor another file has since been given.
	func testASecondCloseLeavesLaterFilesOpen() throws {
		let spool = try written()
		XCTAssertTrue(spool.close(success: false))
		let later = (0..<8).map { _ in Darwin.open(folder.path, O_RDONLY) }
		defer { later.forEach { Darwin.close($0) } }
		XCTAssertFalse(spool.close(success: false))
		for number in later { XCTAssertNotEqual(fcntl(number, F_GETFD), -1) }
	}

	/// A service started without a standard input gets 0 for the first file it opens.
	func testAFolderOpenedAsDescriptorZeroStillReceivesTheFile() {
		let saved = dup(STDIN_FILENO)
		Darwin.close(STDIN_FILENO)
		let spool = ManagedBootstrapSpool(output: output)
		let closed = spool?.close(success: false)
		if saved >= 0 {
			dup2(saved, STDIN_FILENO)
			Darwin.close(saved)
		}
		XCTAssertEqual(closed, true)
	}
}
