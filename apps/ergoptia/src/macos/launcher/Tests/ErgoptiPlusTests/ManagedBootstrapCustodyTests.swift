// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedBootstrapCustodyTests.swift

// ==============================================================================
// MODULE: Managed Bootstrap Custody Tests
// DESCRIPTION:
// A downloaded file is published only as the bytes that were checked: whatever
// changes between the last byte and the publication stops it, the time is looked
// at each step, and an answer that is not exact is refused where it goes wrong.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedBootstrapCustodyTests: XCTestCase {
	private var folder: URL!, files = 0
	private let body = Data((0..<150_000).map { UInt8(truncatingIfNeeded: $0 / 5) })
	private var digest: String { SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined() }
	private var output: String { folder.path + "/archive" }

	override func setUpWithError() throws { files = openFileCount(); try begin() }
	override func tearDownWithError() throws {
		try FileManager.default.removeItem(at: folder)
		XCTAssertEqual(openFileCount(), files, "every file is closed")
	}
	private func begin() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("custody-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
	}
	private func renew() throws { try FileManager.default.removeItem(at: folder); try begin() }
	private func contents() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path) }
	/// The hidden file the bytes wait in.
	private func capture() throws -> String { folder.path + "/" + (try XCTUnwrap(contents().first { $0.hasPrefix(".ergopti-bootstrap.") })) }
	private func written() throws -> ManagedBootstrapSpool {
		let spool = try XCTUnwrap(ManagedBootstrapSpool(output: output))
		XCTAssertTrue(spool.write(body, remaining: { 1 }))
		return spool
	}

	func testTheWaitingFileIsPrivateAndPublishedAsItIs() throws {
		let spool = try written(), size = Int64(body.count)
		var attributes = stat()
		XCTAssertEqual(lstat(try capture(), &attributes), 0)
		XCTAssertEqual(attributes.st_mode & 0o7777, 0o600)
		XCTAssertTrue(spool.verify(digest: digest, bytes: size, remaining: { 1 }))
		XCTAssertTrue(spool.verify(digest: digest, bytes: size, remaining: { 1 }), "it is read again from its start")
		XCTAssertFalse(spool.verify(digest: String(digest.reversed()), bytes: size, remaining: { 1 }))
		XCTAssertFalse(spool.verify(digest: digest, bytes: size - 1, remaining: { 1 }))
		XCTAssertFalse(spool.publish(bytes: size + 1, remaining: { 1 }))
		XCTAssertTrue(spool.publish(bytes: size, remaining: { 1 }))
		XCTAssertFalse(spool.publish(bytes: size, remaining: { 1 }), "once")
		XCTAssertTrue(spool.close(success: true))
		XCTAssertEqual(try contents(), ["archive"])
		XCTAssertFalse(spool.close(success: true))
		XCTAssertFalse(spool.verify(digest: digest, bytes: size, remaining: { 1 }))
		XCTAssertFalse(spool.publish(bytes: size, remaining: { 1 }))
	}

	/// The time runs out at each question in turn, down to exactly nothing left.
	func testATimeThatEndsAtAnyStepStopsThere() throws {
		func steps(_ step: (@escaping () -> TimeInterval) -> Bool) -> Int {
			var asked = 0
			XCTAssertTrue(step { asked += 1; return 1 })
			return asked
		}
		let size = Int64(body.count)
		let spool = try written()
		let readings = steps { spool.verify(digest: self.digest, bytes: size, remaining: $0) }
		XCTAssertGreaterThanOrEqual(readings, 5)
		for last in 1...readings {
			var asked = 0
			XCTAssertFalse(spool.verify(digest: digest, bytes: size) { asked += 1; return asked == last ? 0 : 1 }, "\(last)")
			XCTAssertEqual(asked, last, "it stops at once")
		}
		XCTAssertTrue(spool.close(success: false))
		XCTAssertEqual(try contents(), [])
		let whole = try written()
		let looks = steps { whole.publish(bytes: size, remaining: $0) }
		XCTAssertEqual(looks, 3)
		XCTAssertTrue(whole.close(success: true))
		for last in 1...looks {
			try renew()
			let late = try written()
			var asked = 0
			XCTAssertFalse(late.publish(bytes: size) { asked += 1; return asked == last ? 0 : 1 }, "\(last)")
			XCTAssertTrue(late.close(success: false))
			XCTAssertEqual(try contents(), [], "\(last): not even what was just published")
		}
		try renew()
		let short = try XCTUnwrap(ManagedBootstrapSpool(output: output))
		XCTAssertFalse(short.write(body, remaining: { 0 }))
		XCTAssertTrue(short.write(Data(), remaining: { 0 }))
		XCTAssertTrue(short.close(success: false))
	}

	/// The waiting file or its folder changes just before the check, or while it is read.
	func testAFileThatChangesUnderTheCheckIsNotPublished() throws {
		let size = Int64(body.count)
		func rewrite(_ path: String, _ bytes: Data, at offset: UInt64 = 0) throws {
			let file = try XCTUnwrap(FileHandle(forWritingAtPath: path)); try file.seek(toOffset: offset); try file.write(contentsOf: bytes); try file.close()
		}
		let changes: [(String, (String) throws -> Void)] = [
			("another first byte", { try rewrite($0, Data([255])) }), ("one more byte", { try rewrite($0, Data([1]), at: UInt64(size)) }), ("one byte less", { XCTAssertEqual(truncate($0, off_t(size - 1)), 0) }),
			("another file", { XCTAssertEqual(rename($0, $0 + "2"), 0); try self.body.write(to: URL(fileURLWithPath: $0)) }), ("no name", { XCTAssertEqual(unlink($0), 0) }),
			("another date", { XCTAssertEqual(utimes($0, [timeval(tv_sec: 5, tv_usec: 0), timeval(tv_sec: 5, tv_usec: 0)]), 0) }), ("other rights", { XCTAssertEqual(chmod($0, 0o644), 0) }),
		]
		for (name, change) in changes {
			// At the second question one block is read; the file is looked at again at the end.
			for moment in [1, 2, 3] where !(moment == 1 && ["another date", "other rights"].contains(name)) {
				let spool = try written(), path = try capture()
				var asked = 0
				XCTAssertFalse(spool.verify(digest: digest, bytes: size) { asked += 1; if asked == moment { try? change(path) }; return 1 }, "\(name) at \(moment)")
				_ = spool.close(success: false)
				try renew()
			}
		}
		for name in ["another file", "no name", "one more byte", "one byte less"] {
			let spool = try written(), path = try capture()
			try changes.first { $0.0 == name }?.1(path)
			XCTAssertFalse(spool.publish(bytes: size, remaining: { 1 }), name)
			XCTAssertFalse(FileManager.default.fileExists(atPath: output), name)
			_ = spool.close(success: false)
			try renew()
		}
	}

	func testAFolderReplacedMeanwhileReceivesNothing() throws {
		let size = Int64(body.count)
		func replace() throws {
			XCTAssertEqual(rename(folder.path, folder.path + "2"), 0)
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
		}
		for moment in 0...2 {
			let spool = try written()
			if moment == 0 { try replace(); XCTAssertFalse(spool.verify(digest: digest, bytes: size, remaining: { 1 })) }
			var asked = 0
			XCTAssertFalse(spool.publish(bytes: size) { asked += 1; if asked == moment { try? replace() }; return 1 }, "\(moment)")
			_ = spool.close(success: false)
			XCTAssertEqual(try contents(), [], "\(moment)")
			XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path + "2"), [], "\(moment): nothing is left in the former one")
			try FileManager.default.removeItem(atPath: folder.path + "2")
			try renew()
		}
	}

	func testWhatWasPublishedThenReplacedIsLeftToItsOwner() throws {
		let size = Int64(body.count)
		let spool = try written()
		XCTAssertTrue(spool.publish(bytes: size, remaining: { 1 }))
		XCTAssertEqual(unlink(output), 0)
		try Data("mine".utf8).write(to: URL(fileURLWithPath: output))
		XCTAssertFalse(spool.close(success: true))
		XCTAssertEqual(try contents(), ["archive"])
		XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: output)), Data("mine".utf8))
		try renew()
		let failed = try written()
		XCTAssertTrue(failed.publish(bytes: size, remaining: { 1 }))
		XCTAssertTrue(failed.close(success: false), "a publication that must not stay is taken back")
		XCTAssertEqual(try contents(), [])
		let unpublished = try written()
		XCTAssertFalse(unpublished.close(success: true), "nothing was published")
		XCTAssertEqual(try contents(), [])
	}

	func testOnlyAPrivateFolderOfThisUserReceivesAFile() throws {
		for name in [".", ".."] { XCTAssertNil(ManagedBootstrapSpool(output: folder.path + "/" + name), name) }
		XCTAssertNil(ManagedBootstrapSpool(output: folder.path + "/absent/archive"))
		try Data().write(to: folder.appendingPathComponent("file"))
		XCTAssertNil(ManagedBootstrapSpool(output: folder.path + "/file/archive"))
		for mode: mode_t in [0o720, 0o702, 0o500] {
			XCTAssertEqual(chmod(folder.path, mode), 0)
			if mode == 0o500 && geteuid() == 0 { continue }
			XCTAssertNil(ManagedBootstrapSpool(output: output), "\(mode)")
		}
		XCTAssertEqual(chmod(folder.path, 0o755), 0)
		XCTAssertEqual(ManagedBootstrapSpool(output: output)?.close(success: false), true)
	}

	// ===========================
	// ===== 1.1) Answers =====
	// ===========================

	private var kept = Data()
	private func collector(_ maximum: Int64? = nil, remaining: @escaping () -> TimeInterval = { 1 }) -> ManagedBootstrapCollector {
		kept = Data()
		return ManagedBootstrapCollector(maximumBytes: maximum, remaining: remaining) { self.kept.append($0); return true }
	}
	private func frame(_ tag: UInt8, _ bytes: Data) -> Data { ManagedHTTPFrame.encode(tag: tag, bytes: bytes)! }
	private func json(_ tag: UInt8, _ fields: [String: Any]) -> Data { frame(tag, try! JSONSerialization.data(withJSONObject: fields)) }
	private func headers(_ changes: [String: Any?] = [:]) -> Data {
		json(72, (["version": 1, "status": 200, "headers": [["X-A", "b"]]] as [String: Any?]).merging(changes) { $1 }.compactMapValues { $0 })
	}
	private func end(_ changes: [String: Any?] = [:]) -> Data {
		json(67, (["version": 1, "success": true, "reason": "complete"] as [String: Any?]).merging(changes) { $1 }.compactMapValues { $0 })
	}

	func testAWholeAnswerIsVerifiedByItsBytesAndItsEnd() {
		let whole = collector(Int64(body.count))
		XCTAssertTrue(whole.consume(headers()))
		for start in stride(from: 0, to: body.count, by: 65_000) { XCTAssertTrue(whole.consume(frame(68, body[start..<min(start + 65_000, body.count)]))) }
		XCTAssertFalse(whole.verified(digest: digest, size: nil), "it has not ended")
		XCTAssertTrue(whole.consume(end()))
		XCTAssertEqual(kept, body)
		XCTAssertEqual(whole.bytes, Int64(body.count))
		XCTAssertFalse(whole.verified(digest: digest, size: whole.bytes + 1))
		XCTAssertTrue(whole.verified(digest: digest, size: whole.bytes))
		XCTAssertFalse(whole.consume(end()), "nothing follows the end")
		XCTAssertEqual(whole.failure, "protocol")
		let most = collector()
		XCTAssertTrue(most.consume(headers()))
		XCTAssertTrue(most.consume(frame(68, Data(count: ManagedHTTPFrame.maximumPayload - 1))))
		XCTAssertTrue(most.consume(frame(68, Data())))
	}

	private func assertRefused(_ word: String, _ frames: [Data], _ name: String, maximum: Int64? = nil, line: UInt = #line) {
		let refused = collector(maximum)
		for frame in frames.dropLast() { XCTAssertTrue(refused.consume(frame), name, line: line) }
		XCTAssertFalse(refused.consume(frames.last!), name, line: line)
		XCTAssertEqual(refused.failure, word, name, line: line)
		_ = refused.consume(end())
		XCTAssertFalse(refused.verified(digest: digest, size: nil), name, line: line)
	}

	func testAFrameThatIsNotExactIsRefused() {
		for (name, bytes) in [("empty", Data()), ("too short", Data([0, 0, 0, 0])), ("without its tag", Data([0, 0, 0, 0, 72])), ("shorter than it says", Data(headers().dropLast())),
							  ("longer than it says", headers() + Data([1])), ("too long", Data([0, 1, 0, 1, 72]) + Data(count: 65_536)), ("of another kind", frame(1, Data()))] {
			assertRefused("protocol", [bytes], name)
		}
		assertRefused("protocol", [frame(68, Data([1]))], "bytes before the headers")
		assertRefused("protocol", [headers(), headers()], "headers twice")
		assertRefused("verify", [headers(), frame(68, Data([1, 2])), frame(68, Data([3, 4]))], "more than announced", maximum: 3)
		let late = collector(remaining: { 0 })
		XCTAssertFalse(late.consume(headers()))
		XCTAssertEqual(late.failure, "deadline")
		let full = ManagedBootstrapCollector(maximumBytes: nil, remaining: { 1 }) { _ in false }
		XCTAssertTrue(full.consume(headers()))
		XCTAssertFalse(full.consume(frame(68, Data([1]))))
		XCTAssertEqual(full.failure, "file_write")
		XCTAssertEqual(full.bytes, 0)
	}

	func testHeadersThatAreNotExactAreRefused() {
		let changes: [(String, Any?)] = [
			("version", 2), ("version", true), ("version", nil), ("status", 99), ("status", 600), ("status", "200"), ("status", nil), ("headers", nil), ("headers", "x"), ("more", 1),
			("headers", [["a"]]), ("headers", [["a", "b", "c"]]), ("headers", [["", "b"]]), ("headers", [["a", "\u{1F}"]]), ("headers", [["a", "\u{7F}"]]),
			("headers", (0..<129).map { ["h\($0)", ""] }), ("headers", [["Location", ""]]), ("headers", [["Location", "/a"], ["LOCATION", "/b"]]),
		]
		for (key, value) in changes { assertRefused("protocol", [headers([key: value])], "\(key) = \(String(describing: value))") }
		XCTAssertTrue(collector().consume(headers(["headers": (0..<128).map { ["h\($0)", " ~"] }])))
		for status in [100, 199, 201, 204, 206, 300, 304, 400, 404, 599] { assertRefused("http", [headers(["status": status])], "\(status)") }
		for status in [301, 302, 303, 307, 308] {
			assertRefused("http", [headers(["status": status])], "\(status) to nowhere")
			let moved = collector()
			XCTAssertFalse(moved.consume(headers(["status": status, "headers": [["LoCation", "/a"]]])))
			XCTAssertTrue(moved.redirectCancelled)
			XCTAssertNil(moved.failure)
			XCTAssertEqual(moved.location, "/a")
			XCTAssertFalse(moved.consume(frame(68, Data([1]))), "its body is not kept")
			XCTAssertEqual(kept, Data())
		}
	}

	func testAnEndThatIsNotExactIsRefused() {
		for (key, value) in [("version", 2), ("version", nil), ("success", 1), ("success", "true"), ("success", nil), ("reason", "other"), ("reason", 1), ("reason", nil), ("more", 1)] as [(String, Any?)] {
			assertRefused("protocol", [headers(), end([key: value])], "\(key) = \(String(describing: value))")
		}
		for reason in ["protocol", "deadline", "cancelled", "offline", "certificate", "connect", "unavailable", "proxy", "content_encoding"] {
			let ended = collector()
			XCTAssertTrue(ended.consume(end(["success": false, "reason": reason])), reason)
			XCTAssertEqual(ended.terminalReason, reason)
			XCTAssertTrue(ended.terminal && !ended.successfulTerminal)
			XCTAssertFalse(ended.verified(digest: SHA256.hash(data: Data()).map { String(format: "%02x", $0) }.joined(), size: 0), reason)
		}
		let empty = SHA256.hash(data: Data()).map { String(format: "%02x", $0) }.joined()
		let odd = collector()
		XCTAssertTrue(odd.consume(headers())); XCTAssertTrue(odd.consume(end(["reason": "protocol"])))
		XCTAssertFalse(odd.verified(digest: empty, size: nil), "a success for another reason")
		let headless = collector()
		XCTAssertTrue(headless.consume(end()))
		XCTAssertFalse(headless.verified(digest: empty, size: nil), "an end without an answer")
		let refused = ["success": false, "reason": "unavailable", "native_refusal_stage": "native_policy_load"] as [String: Any]
		XCTAssertTrue(collector().consume(end(refused)))
		for (key, value) in [("native_refusal_stage", "other"), ("native_refusal_stage", 1), ("reason", "proxy"), ("success", true)] as [(String, Any)] {
			assertRefused("protocol", [end(refused.merging([key: value]) { $1 })], "\(key) = \(value)")
		}
		for text in [#"{"version":1,"success":false,"reason":"unavailable","native_refusal_stage":"native_policy_load","reason":"unavailable"}"#,
					 #"{"version":1,"success":false,"reason":"unavailable","native_refusal_stage":"native_policy_\u006coad"}"#] {
			assertRefused("protocol", [frame(67, Data(text.utf8))], text)
		}
	}
}
