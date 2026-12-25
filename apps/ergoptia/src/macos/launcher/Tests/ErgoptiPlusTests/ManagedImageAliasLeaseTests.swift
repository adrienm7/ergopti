// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedImageAliasLeaseTests.swift

// ==============================================================================
// MODULE: Managed Image Alias Lease Tests
// DESCRIPTION:
// The private name kept on the running model server while its own file may be
// replaced: who may use it, for exactly which file, and what stays on the disk
// when one of its witnesses changed.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedImageAliasLeaseTests: XCTestCase {
	private typealias Alias = ManagedImageAlias
	private var folder: URL!, files = 0, source: Int32 = -1, identity = stat()
	private var directory: URL { folder.appendingPathComponent("runtime") }
	private var program: URL { directory.appendingPathComponent("ollama") }
	private let bytes = Data((0..<150_000).map { UInt8(truncatingIfNeeded: $0 / 3) })
	private var device: UInt64 { UInt64(UInt32(bitPattern: Int32(truncatingIfNeeded: identity.st_dev))) }
	private var inode: UInt64 { UInt64(identity.st_ino) }
	private var fingerprint: String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }

	override func setUpWithError() throws {
		files = openFileCount()
		folder = try OwnedRuntimeFixtureDirectory.create()
		XCTAssertEqual(chmod(folder.path, 0o700), 0)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
		try bytes.write(to: program)
		XCTAssertEqual(chmod(program.path, 0o755), 0)
		source = Darwin.open(program.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
		XCTAssertEqual(fstat(source, &identity), 0)
	}
	override func tearDownWithError() throws {
		Darwin.close(source)
		try FileManager.default.removeItem(at: folder)
		XCTAssertEqual(openFileCount(), files)
	}

	private func acquire(device: UInt64? = nil, inode: UInt64? = nil, fingerprint: String? = nil, progress: @escaping () throws -> Void = {}) throws -> Alias {
		try Alias.acquire(retainedSource: source, directory: directory.path, device: device ?? self.device, inode: inode ?? self.inode,
						  fingerprint: fingerprint ?? self.fingerprint, register: { _ in }, progress: progress)
	}
	private func admit(_ proof: ManagedImageAliasProof, device: UInt64? = nil, inode: UInt64? = nil, progress: @escaping () throws -> Void = {}) throws -> Alias {
		try Alias.admit(proof: proof, directory: directory.path, device: device ?? self.device, inode: inode ?? self.inode, progress: progress)
	}
	private func everything() throws -> Set<String> { Set(try FileManager.default.subpathsOfDirectory(atPath: folder.path)) }
	/// The file that says whose lease it is.
	private func receipt() throws -> URL { folder.appendingPathComponent(try XCTUnwrap(try everything().first { $0.hasSuffix("source.json") })) }
	private func name(_ error: Error) -> String {
		switch error as? Alias.Failure {
		case .admission: return "admission"
		case .file: return "file"
		case .cleanup: return "cleanup"
		case .operation(let primary, let cleanup): return name(primary) + "+" + name(cleanup)
		case nil: return "other"
		}
	}
	private func assertFails(_ expected: String, _ message: String = "", line: UInt = #line, _ body: () throws -> Void) {
		XCTAssertThrowsError(try body(), message, line: line) { XCTAssertEqual(name($0), expected, message, line: line) }
	}

	func testALeaseIsUsedByItsProofAndLeavesNothing() throws {
		let before = try everything()
		let owner = try acquire()
		let proof = try XCTUnwrap(owner.proof)
		XCTAssertEqual(proof.fingerprint, fingerprint)
		XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: owner.executable)), bytes)
		let marker = try receipt()
		var expected = proof.fields
		expected["device"] = String(device); expected["inode"] = String(inode)
		XCTAssertEqual(try JSONSerialization.jsonObject(with: Data(contentsOf: marker)) as? NSDictionary, expected as NSDictionary)
		XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: marker.path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
		let borrowed = try admit(XCTUnwrap(ManagedImageAliasProof.parse(JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: proof.fields)))))
		XCTAssertEqual(borrowed.executable, owner.executable); XCTAssertEqual(borrowed.proof.nonce, proof.nonce)
		assertFails("cleanup", "a borrower removes nothing") { try borrowed.retire() }
		assertFails("cleanup", "an owner does not just leave") { try owner.closeBorrow() }
		try borrowed.closeBorrow()
		XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
		try owner.retire()
		XCTAssertEqual(try everything(), before)
		assertFails("cleanup", "once") { try owner.retire() }
	}

	func testALeaseIsOnlyForTheFileThatWasRead() throws {
		let before = try everything()
		assertFails("admission", "another disk") { _ = try acquire(device: device + 1) }
		assertFails("admission", "another file") { _ = try acquire(inode: inode + 1) }
		assertFails("admission", "other bytes") { _ = try acquire(fingerprint: String(repeating: "0", count: 64)) }
		assertFails("other", "stopped while it reads") { _ = try acquire(progress: { throw POSIXError(.ECANCELED) }) }
		var steps = 0
		assertFails("other", "stopped while it writes") { _ = try acquire(progress: { steps += 1; if steps == 5 { throw POSIXError(.ECANCELED) } }) }
		XCTAssertEqual(try everything(), before, "a refused lease leaves nothing")
	}

	func testAProofOfAnotherLeaseIsRefused() throws {
		let owner = try acquire()
		let proof = owner.proof!
		func changed(_ key: String, _ value: Any) throws -> ManagedImageAliasProof {
			try XCTUnwrap(ManagedImageAliasProof.parse(proof.fields.merging([key: value]) { $1 }))
		}
		for key in ["directory_device", "directory_inode", "ancestor_device", "ancestor_inode", "lease_device", "lease_inode"] {
			let other = try changed(key, String(try XCTUnwrap(UInt64(try XCTUnwrap(proof.fields[key] as? String))) + 1))
			assertFails("admission", key) { _ = try admit(other) }
		}
		let digest = try changed("binary_sha256", String(repeating: "0", count: 64)), nonce = try changed("nonce", String(repeating: "0", count: 32))
		assertFails("admission", "digest") { _ = try admit(digest) }
		assertFails("admission", "nonce") { _ = try admit(nonce) }
		assertFails("admission", "another disk") { _ = try admit(proof, device: device + 1) }
		assertFails("admission", "another file") { _ = try admit(proof, inode: inode + 1) }
		assertFails("other", "stopped") { _ = try admit(proof, progress: { throw POSIXError(.ECANCELED) }) }
		try owner.retire()
		assertFails("admission", "retired") { _ = try admit(proof) }
	}

	/// The owner that cannot remove its receipt keeps everything it holds, and may ask again.
	func testAReceiptSomeoneChangedAdmitsNobodyAndIsNotRemoved() throws {
		let kept = folder.appendingPathComponent("kept"), before = try everything()
		func rewrite(_ marker: URL, at offset: UInt64, _ text: String) throws {
			let file = try FileHandle(forWritingTo: marker)
			try file.seek(toOffset: offset); try file.write(contentsOf: Data(text.utf8)); try file.close()
		}
		func put(aside marker: URL) throws { XCTAssertEqual(rename(marker.path, kept.path), 0) }
		func back(_ marker: URL) throws { XCTAssertEqual(rename(kept.path, marker.path), 0) }
		var size: UInt64 = 0
		let changes: [(String, Bool, (URL) throws -> Void, (URL) throws -> Void)] = [
			("another mode", false, { XCTAssertEqual(chmod($0.path, 0o644), 0) }, { _ in }),
			("a second name", false, { XCTAssertEqual(link($0.path, kept.path), 0) }, { _ in XCTAssertEqual(unlink(kept.path), 0) }),
			("a longer text", true, { size = UInt64(try Data(contentsOf: $0).count); try rewrite($0, at: size, " ") }, { XCTAssertEqual(truncate($0.path, off_t(size)), 0) }),
			("other bytes", true, { try rewrite($0, at: 0, "[") }, { try rewrite($0, at: 0, "{") }),
			("another file", true, { try put(aside: $0); try Data(contentsOf: kept).write(to: $0); XCTAssertEqual(chmod($0.path, 0o600), 0) }, { try back($0) }),
			("a link", true, { try put(aside: $0); XCTAssertEqual(symlink(kept.path, $0.path), 0) }, { try back($0) }),
			("nothing", true, { try put(aside: $0) }, { try back($0) }),
		]
		for (name, refuses, change, undo) in changes {
			let owner = try acquire(), marker = try receipt()
			try change(marker)
			// The same bytes under the same mode are the same receipt, for a borrower that reads it now.
			if name == "another file" { try admit(owner.proof).closeBorrow() } else { assertFails("admission", name) { _ = try admit(owner.proof) } }
			if refuses {
				let held = try everything()
				assertFails("cleanup", name) { try owner.retire() }
				XCTAssertEqual(try everything(), held, name)
				try undo(marker)
				try owner.retire()
			} else { try owner.retire(); try undo(marker) }
			XCTAssertEqual(try everything(), before, name)
		}
	}

	func testAFileThatChangesWhileItIsReadHasNoFingerprint() throws {
		XCTAssertEqual(try Alias.fingerprint(source, progress: {}), fingerprint)
		assertFails("admission", "closed") { _ = try Alias.fingerprint(-1, progress: {}) }
		assertFails("file", "a folder") {
			let folder = Darwin.open(self.folder.path, O_RDONLY | O_CLOEXEC)
			defer { Darwin.close(folder) }
			_ = try Alias.fingerprint(folder, progress: {})
		}
		var steps = 0
		assertFails("admission", "longer") {
			_ = try Alias.fingerprint(source) {
				steps += 1
				if steps == 1 { let file = try FileHandle(forWritingTo: self.program); try file.seekToEnd(); try file.write(contentsOf: Data([1])); try file.close() }
			}
		}
		XCTAssertGreaterThan(steps, 3, "it is read in pieces")
		steps = 0
		assertFails("admission", "touched") { _ = try Alias.fingerprint(source) { steps += 1; if steps == 1 { XCTAssertEqual(chmod(self.program.path, 0o700), 0) } } }
	}

	func testAProofIsReadStrictly() throws {
		let hex32 = String(repeating: "0", count: 31), hex64 = String(repeating: "f", count: 63)
		let good: [String: Any] = ["version": 1, "nonce": hex32 + "9", "directory_device": "0", "directory_inode": "1", "ancestor_device": "4294967295", "ancestor_inode": "1",
								   "lease_device": "4294967295", "lease_inode": "1", "binary_sha256": hex64 + "0"]
		func accepts(_ change: [String: Any]) -> Bool { ManagedImageAliasProof.parse(good.merging(change) { $1 }) != nil }
		XCTAssertTrue(accepts([:])); XCTAssertTrue(accepts(["directory_device": "4294967295"]))
		XCTAssertEqual(ManagedImageAliasProof.parse(good)?.fields as NSDictionary?, good as NSDictionary)
		for key in good.keys { var fields = good; fields[key] = nil; XCTAssertNil(ManagedImageAliasProof.parse(fields), key) }
		XCTAssertFalse(accepts(["more": 1])); XCTAssertFalse(accepts(["version": 2])); XCTAssertNil(ManagedImageAliasProof.parse("x")); XCTAssertNil(ManagedImageAliasProof.parse(nil))
		for key in ["directory", "ancestor", "lease"] {
			XCTAssertFalse(accepts([key + "_device": "4294967296"]), key); XCTAssertFalse(accepts([key + "_inode": "0"]), key); XCTAssertFalse(accepts([key + "_inode": 1]), key)
		}
		for (key, head) in [("nonce", hex32), ("binary_sha256", hex64)] {
			for last in ["0", "9", "a", "f"] { XCTAssertTrue(accepts([key: head + last]), last) }
			for last in ["", "00", "/", ":", "`", "g", "A"] { XCTAssertFalse(accepts([key: head + last]), "\(key) \(last)") }
		}
	}
}
