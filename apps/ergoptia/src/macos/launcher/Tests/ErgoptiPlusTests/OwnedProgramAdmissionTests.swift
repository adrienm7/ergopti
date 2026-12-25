// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedProgramAdmissionTests.swift

// ==============================================================================
// MODULE: Owned Program Admission Tests
// DESCRIPTION:
// A program the user configured starts only from an exact request and from the
// very configuration file that asked for it: the same bytes, the same file, not
// changed while it was read. Every other request is refused.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedProgramAdmissionTests: XCTestCase {
	private var folder: URL!
	private var source: String { folder.appendingPathComponent("config").path }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("admission " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
	private func write(_ data: Data, _ path: String? = nil) throws { try data.write(to: URL(fileURLWithPath: path ?? source)) }
	private func admitted(_ digest: String, _ path: String? = nil, interrupted: () -> Bool = { false }) -> Bool {
		let filesBefore = openFileCount()
		defer { XCTAssertEqual(openFileCount(), filesBefore) }
		return ownedProgramSourceAdmitted(OwnedProgramRequest(executable: "/bin/sh", arguments: [], sourcePath: path ?? source, sourceSHA256: digest),
			interrupted: interrupted)
	}

	func testARequestIsReadOnlyWhenItIsExact() throws {
		let hash = String(repeating: "0", count: 31) + "9" + String(repeating: "a", count: 31) + "f"
		let good: [String: Any] = ["version": 1, "executable": "/bin/sh", "arguments": ["-c", "é\n"], "source_path": "/config", "source_sha256": hash]
		func parse(_ fields: [String: Any]) -> OwnedProgramRequest? {
			(try? JSONSerialization.data(withJSONObject: fields)).flatMap(OwnedProgramRequest.parse)
		}
		let request = try XCTUnwrap(parse(good))
		XCTAssertEqual([request.executable, request.sourcePath, request.sourceSHA256], ["/bin/sh", "/config", hash])
		XCTAssertEqual(request.arguments, ["-c", "é\n"])
		let changes: [(String, Any?)] = [
			("version", nil), ("version", true), ("version", 2), ("version", 1.5), ("version", "1"),
			("executable", nil), ("executable", "sh"), ("executable", "/bin/sh\0"), ("executable", 1),
			("arguments", nil), ("arguments", "-c"), ("arguments", [1]), ("arguments", ["a", "b\0"]),
			("source_path", nil), ("source_path", "config"), ("source_path", "/con\0fig"),
			("source_sha256", nil), ("source_sha256", String(hash.dropLast())), ("source_sha256", hash + "0"),
			("source_sha256", "/" + hash.dropFirst()), ("source_sha256", ":" + hash.dropFirst()),
			("source_sha256", "`" + hash.dropFirst()), ("source_sha256", "g" + hash.dropFirst()), ("source_sha256", "A" + hash.dropFirst()),
			("extra", 1),
		]
		for (key, value) in changes {
			var fields = good
			fields[key] = value
			XCTAssertNil(parse(fields), "\(key) = \(String(describing: value))")
		}
		for text in ["", "[]", "1", "{", "{}"] { XCTAssertNil(OwnedProgramRequest.parse(Data(text.utf8)), text) }
	}

	func testTheConfigurationMustHoldTheVeryBytesOfTheRequest() throws {
		for size in [0, 1, 4095, 4096, 4097, 20_000] {
			let bytes = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 7) })
			try write(bytes)
			XCTAssertTrue(admitted(digest(bytes)), "\(size)")
			XCTAssertFalse(admitted(digest(bytes + Data([1]))), "\(size)")
		}
		let link = folder.appendingPathComponent("link").path
		XCTAssertEqual(symlink(source, link), 0)
		XCTAssertTrue(admitted(digest(Data((0..<20_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })), link), "a personal folder may be linked")
	}

	func testOnlyAPlainFileIsRead() throws {
		let empty = digest(Data())
		XCTAssertFalse(admitted(empty), "no file")
		XCTAssertFalse(admitted(empty, folder.path), "a folder")
		XCTAssertFalse(admitted(empty, "/dev/null"), "a device")
		XCTAssertEqual(mkfifo(source, 0o600), 0)
		XCTAssertFalse(admitted(empty), "a pipe without a writer")
	}

	func testAFileThatChangesWhileItIsReadIsRefused() throws {
		let bytes = Data(repeating: 7, count: 10_000), other = folder.appendingPathComponent("other").path
		let changes: [(String, () throws -> Void)] = [
			("longer", { let file = FileHandle(forWritingAtPath: self.source); file?.seekToEndOfFile(); file?.write(Data([7])); file?.closeFile() }),
			("shorter", { XCTAssertEqual(truncate(self.source, 9_000), 0) }),
			("another date", { XCTAssertEqual(utimes(self.source, [timeval(tv_sec: 5, tv_usec: 0), timeval(tv_sec: 5, tv_usec: 0)]), 0) }),
			("other rights", { XCTAssertEqual(chmod(self.source, 0o600), 0) }),
			("another file with the same bytes", { try self.write(bytes, other); XCTAssertEqual(rename(other, self.source), 0) }),
			("no file any more", { XCTAssertEqual(unlink(self.source), 0) }),
		]
		for (name, change) in changes {
			try? FileManager.default.removeItem(atPath: source)
			try write(bytes)
			XCTAssertEqual(chmod(source, 0o644), 0)
			var asked = 0
			// The second question comes once the first block is read.
			XCTAssertFalse(admitted(digest(bytes), interrupted: { asked += 1; if asked == 2 { try? change() }; return false }), name)
			XCTAssertGreaterThanOrEqual(asked, 2, name)
		}
	}

	func testACancelledReadAdmitsNothing() throws {
		let bytes = Data(repeating: 7, count: 10_000)
		try write(bytes)
		// Three blocks, then a last question before the file is compared.
		for step in 1...4 {
			var asked = 0
			XCTAssertFalse(admitted(digest(bytes), interrupted: { asked += 1; return asked == step }), "question \(step)")
			XCTAssertEqual(asked, step, "it stops at once")
		}
		var asked = 0
		XCTAssertTrue(admitted(digest(bytes), interrupted: { asked += 1; return false }))
		XCTAssertEqual(asked, 4)
	}

	func testAReceiptHasOneExactText() {
		for line in ["V1 HELD", "V1 ACTIVE", "V1 PENDING 0", "V1 PENDING 256", "V1 REFUSED 22", "V1 REFUSED 256", "V1 RETIRED 0", "V1 RETIRED 255"] {
			XCTAssertTrue(OwnedProgramWorker.validReceipt(line), line)
		}
		for line in ["", "V1", "V1 HELD ", "V1 HELD 0", "V2 RETIRED 0", "V1 RETIRED", "V1 RETIRED 256", "V1 RETIRED -1", "V1 RETIRED 00", "V1 RETIRED +1",
					 "V1 RETIRED x", "V1  RETIRED 0", "V1 RETIRED 0 0", "V1 GONE 0", "V1 ACTIVE 1", "V1 REFUSED 99999999999"] {
			XCTAssertFalse(OwnedProgramWorker.validReceipt(line), line)
		}
	}

	func testTheRolesAreNamedByTheirFlags() {
		for flag in ["--owned-program-worker", "--owned-program-guardian"] {
			XCTAssertTrue(OwnedProgramWorker.handles(arguments: ["launcher", flag]), flag)
			XCTAssertFalse(OwnedProgramWorker.handles(arguments: [flag]), flag)
		}
		XCTAssertFalse(OwnedProgramWorker.handles(arguments: ["launcher", "--other"]))
		XCTAssertFalse(OwnedProgramWorker.handles(arguments: []))
		XCTAssertEqual(OwnedProgramWorker.run(arguments: ["launcher", "--owned-program-worker", "extra"]), 64)
	}
}
