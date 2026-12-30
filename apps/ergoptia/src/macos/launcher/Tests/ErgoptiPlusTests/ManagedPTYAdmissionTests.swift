// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYAdmissionTests.swift

// ==============================================================================
// MODULE: Managed PTY Admission Tests
// DESCRIPTION:
// An installer runs only from an exact request, and from a private copy proven
// to be the very bytes that were admitted. What a copy cannot prove is refused,
// and nothing of a refused copy stays on the disk.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYAdmissionTests: XCTestCase {
	private var folder: URL!
	private var home: String { folder.appendingPathComponent("home").path }
	private var root: String { ManagedPTYSource.root(home: home) }
	private var source: String { folder.appendingPathComponent("installer.sh").path }
	private let bytes = Data((0..<10_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("installer " + UUID().uuidString).resolvingSymlinksInPath()
		try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
		try renew()
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func renew() throws {
		try? FileManager.default.removeItem(atPath: source)
		try bytes.write(to: URL(fileURLWithPath: source))
		XCTAssertEqual(chmod(source, 0o644), 0)
	}
	private func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
	private func snapshot(_ hash: String? = nil, interrupted: () -> Bool = { false }) -> ManagedPTYSnapshot? {
		ManagedPTYSource.snapshot(ManagedPTYRequest(sourcePath: source, sourceSHA256: hash ?? digest(bytes), environment: [], timeoutMilliseconds: 1000,
			receiptPath: "/receipt", nonce: "a"), root: root, interrupted: interrupted)
	}
	private var copies: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).sorted() }
	private func assertRefused(_ name: String, _ hash: String? = nil, line: UInt = #line, interrupted: () -> Bool = { false }) {
		let filesBefore = openFileCount()
		XCTAssertNil(snapshot(hash, interrupted: interrupted), name, line: line)
		XCTAssertEqual(copies, [], name, line: line)
		XCTAssertEqual(openFileCount(), filesBefore, name, line: line)
	}

	// ===== The request =====

	private let good: [String: Any] = ["version": 1, "source_path": "/engine/ensure-mlx-deps.sh", "source_sha256": String(repeating: "9f", count: 32),
		"environment": [["PROJECT_ROOT", "/a"], ["ERGOPTI_NATIVE_ARCH", ""], ["ERGOPTI_NATIVE_PYTHONS", "b"], ["ERGOPTI_MLX_REPAIR", "1"]],
		"timeout_ms": 2_147_483_647, "receipt_path": "/receipt", "nonce": "azAZ09-"]
	private func parse(_ fields: [String: Any]) -> ManagedPTYRequest? { (try? JSONSerialization.data(withJSONObject: fields)).flatMap(ManagedPTYRequest.parse) }

	func testARequestIsReadOnlyWhenItIsExact() throws {
		let request = try XCTUnwrap(parse(good))
		XCTAssertEqual([request.sourcePath, request.sourceSHA256, request.receiptPath, request.nonce],
			["/engine/ensure-mlx-deps.sh", String(repeating: "9f", count: 32), "/receipt", "azAZ09-"])
		XCTAssertEqual(request.timeoutMilliseconds, 2_147_483_647)
		XCTAssertEqual(request.environment.map(\.0), ["PROJECT_ROOT", "ERGOPTI_NATIVE_ARCH", "ERGOPTI_NATIVE_PYTHONS", "ERGOPTI_MLX_REPAIR"])
		XCTAssertEqual(request.environment.map(\.1), ["/a", "", "b", "1"])
		let hash = String(repeating: "9f", count: 32)
		let changes: [(String, Any?)] = [
			("version", nil), ("version", 2), ("version", true), ("extra", 1),
			("source_path", "engine"), ("source_path", "/a\0"), ("source_path", 1),
			("source_sha256", String(hash.dropLast())), ("source_sha256", hash + "0"), ("source_sha256", "/" + hash.dropFirst()),
			("source_sha256", ":" + hash.dropFirst()), ("source_sha256", "`" + hash.dropFirst()), ("source_sha256", "g" + hash.dropFirst()),
			("environment", "PROJECT_ROOT"), ("environment", [["PROJECT_ROOT"]]), ("environment", [["PROJECT_ROOT", "a", "b"]]),
			("environment", [["PROJECT_ROOT", "a\0"]]), ("environment", [["PATH", "a"]]), ("environment", [["PROJECT_ROOT", "a"], ["PROJECT_ROOT", "a"]]),
			("timeout_ms", 0), ("timeout_ms", -1), ("timeout_ms", 2_147_483_648), ("timeout_ms", "1"),
			("receipt_path", "receipt"), ("receipt_path", "/a\0"), ("nonce", ""), ("nonce", String(repeating: "a", count: 129)),
		]
		for (key, value) in changes {
			var fields = good
			fields[key] = value
			XCTAssertNil(parse(fields), "\(key) = \(String(describing: value))")
		}
		for character in ["/", ":", "@", "[", "`", "{", "_", ".", " ", "é"] {
			var fields = good
			fields["nonce"] = "a" + character
			XCTAssertNil(parse(fields), character)
		}
		for nonce in ["a", String(repeating: "a", count: 128)] {
			var fields = good
			fields["nonce"] = nonce
			XCTAssertNotNil(parse(fields), nonce)
		}
		var short = good
		short["timeout_ms"] = 1
		XCTAssertNotNil(parse(short))
	}

	func testARequestIsBounded() throws {
		var fields = good
		fields["environment"] = [["PROJECT_ROOT", ""]]
		let size = try JSONSerialization.data(withJSONObject: fields).count
		for (extra, accepted) in [(65_536 - size, true), (65_537 - size, false)] {
			fields["environment"] = [["PROJECT_ROOT", String(repeating: "a", count: extra)]]
			XCTAssertEqual(parse(fields) != nil, accepted)
		}
	}

	func testTheVerifierIsGivenOneResolvedProgramAndNothingToInstall() {
		let values = ["PROJECT_ROOT": "/a", "ERGOPTI_NATIVE_ARCH": "x86_64", "ERGOPTI_NATIVE_PYTHONS": "", "ERGOPTI_BOOTSTRAP_OLLAMA_RESOLVED_BIN": "/b/ollama",
			"ERGOPTI_BOOTSTRAP_OLLAMA_INSTALL_DIR": "", "ERGOPTI_BOOTSTRAP_PYTHON": ""]
		func accepted(_ change: [String: String?]) -> Bool {
			var fields = good, pairs = values
			for (name, value) in change { pairs[name] = value }
			fields["source_path"] = "/engine/ensure-ollama-deps.sh"
			fields["environment"] = pairs.map { [$0.key, $0.value] }
			return parse(fields) != nil
		}
		XCTAssertTrue(accepted([:]))
		XCTAssertTrue(accepted(["ERGOPTI_NATIVE_ARCH": "arm64"]))
		let wrong: [[String: String?]] = [["ERGOPTI_NATIVE_ARCH": "arm"], ["ERGOPTI_NATIVE_ARCH": ""], ["ERGOPTI_BOOTSTRAP_PYTHON": "/python"],
			["ERGOPTI_BOOTSTRAP_OLLAMA_INSTALL_DIR": "/c"], ["ERGOPTI_BOOTSTRAP_OLLAMA_RESOLVED_BIN": "ollama"],
			["ERGOPTI_BOOTSTRAP_OLLAMA_RESOLVED_BIN": "/b/../ollama"], ["ERGOPTI_MLX_REPAIR": "1"]]
		for change in wrong { XCTAssertFalse(accepted(change), "\(change)") }
		for name in values.keys { XCTAssertFalse(accepted([name: String?.none]), "without \(name)") }
		var fields = good
		fields["environment"] = values.map { [$0.key, $0.value] }
		XCTAssertNil(parse(fields), "only the verifier is told of a resolved program")
	}

	// ===== The copy =====

	func testTheCopyHoldsEveryByteOfAnySize() throws {
		for size in [1, 4095, 4096, 4097, 10_000] {
			try bytes.prefix(size).write(to: URL(fileURLWithPath: source))
			let copy = try XCTUnwrap(snapshot(digest(bytes.prefix(size))), "\(size)")
			XCTAssertEqual(FileManager.default.contents(atPath: copy.path), bytes.prefix(size))
			XCTAssertTrue(copy.verified(sha256: digest(bytes.prefix(size))))
			XCTAssertFalse(copy.verified(sha256: digest(bytes)) && size != 10_000)
			XCTAssertTrue(copy.remove())
			XCTAssertTrue(copy.remove(), "already gone")
			Darwin.close(copy.descriptor)
			XCTAssertEqual(copies, [])
		}
	}

	func testASourceThatIsNoPlainFileIsNotCopied() throws {
		assertRefused("other bytes", digest(Data([1])))
		try FileManager.default.removeItem(atPath: source)
		assertRefused("no file")
		try Data().write(to: URL(fileURLWithPath: source))
		assertRefused("an empty file", digest(Data()))
		try FileManager.default.removeItem(atPath: source)
		XCTAssertEqual(mkfifo(source, 0o600), 0)
		assertRefused("a pipe")
		XCTAssertEqual(unlink(source), 0)
		try FileManager.default.createDirectory(atPath: source, withIntermediateDirectories: false)
		assertRefused("a folder")
	}

	func testASourceThatChangesWhileItIsCopiedIsRefused() throws {
		let other = folder.appendingPathComponent("other").path
		let changes: [(String, () throws -> Void)] = [
			("longer", { let file = FileHandle(forWritingAtPath: self.source); file?.seekToEndOfFile(); file?.write(Data([7])); file?.closeFile() }),
			("shorter", { XCTAssertEqual(truncate(self.source, 9_000), 0) }),
			("another date", { XCTAssertEqual(utimes(self.source, [timeval(tv_sec: 5, tv_usec: 0), timeval(tv_sec: 5, tv_usec: 0)]), 0) }),
			("other rights", { XCTAssertEqual(chmod(self.source, 0o600), 0) }),
			("another file", { try self.bytes.write(to: URL(fileURLWithPath: other)); XCTAssertEqual(rename(other, self.source), 0) }),
			("no file any more", { XCTAssertEqual(unlink(self.source), 0) }),
		]
		for (name, change) in changes {
			try renew()
			var asked = 0
			assertRefused(name) { asked += 1; if asked == 2 { try? change() }; return false }
			XCTAssertGreaterThanOrEqual(asked, 2)
		}
		try renew()
		var questions = 0
		let copy = try XCTUnwrap(snapshot(interrupted: { questions += 1; return false }))
		XCTAssertTrue(copy.remove())
		Darwin.close(copy.descriptor)
		XCTAssertEqual(questions, 5, "each block, then before and after the copy is proven")
		for step in 1...questions {
			var asked = 0
			assertRefused("cancelled at question \(step)") { asked += 1; return asked == step }
			XCTAssertEqual(asked, step)
		}
	}

	func testACopyThatChangedIsNotVerified() throws {
		let changes: [(String, (String) throws -> Void)] = [
			("other rights", { XCTAssertEqual(chmod($0, 0o600), 0) }),
			("a second name", { XCTAssertEqual(link($0, self.folder.appendingPathComponent("second").path), 0) }),
			("another file", { path in let data = try Data(contentsOf: URL(fileURLWithPath: path)); XCTAssertEqual(unlink(path), 0); try data.write(to: URL(fileURLWithPath: path)); XCTAssertEqual(chmod(path, 0o400), 0) }),
			("no name any more", { XCTAssertEqual(unlink($0), 0) }),
			("another date", { XCTAssertEqual(utimes($0, [timeval(tv_sec: 5, tv_usec: 0), timeval(tv_sec: 5, tv_usec: 0)]), 0) }),
		]
		for (name, change) in changes {
			let copy = try XCTUnwrap(snapshot())
			XCTAssertTrue(copy.verified(sha256: digest(bytes)))
			try change(copy.path)
			XCTAssertFalse(copy.verified(sha256: digest(bytes)), name)
			XCTAssertEqual(copy.remove(), name != "another file", "a copy that is not its own is left: \(name)")
			Darwin.close(copy.descriptor)
			try? FileManager.default.removeItem(atPath: copy.directory)
			unlink(folder.appendingPathComponent("second").path)
		}
	}

	func testTheFolderOfTheCopiesBelongsToTheUserAlone() throws {
		let parent = URL(fileURLWithPath: root).deletingLastPathComponent().path
		let first = try XCTUnwrap(snapshot())
		XCTAssertTrue(first.remove())
		Darwin.close(first.descriptor)
		for mode: mode_t in [0o720, 0o702] {
			XCTAssertEqual(chmod(parent, mode), 0)
			assertRefused("a parent others may write")
		}
		XCTAssertEqual(chmod(parent, 0o755), 0)
		for mode: mode_t in [0o740, 0o704, 0o710] {
			XCTAssertEqual(chmod(root, mode), 0)
			assertRefused("a folder others may enter or read")
		}
		XCTAssertEqual(chmod(root, 0o700), 0)
		XCTAssertEqual(rmdir(root), 0)
		XCTAssertTrue(FileManager.default.createFile(atPath: root, contents: nil))
		XCTAssertNil(snapshot(), "a file in its place")
		XCTAssertEqual(unlink(root), 0)
		let copy = try XCTUnwrap(snapshot())
		XCTAssertTrue(copy.remove())
		Darwin.close(copy.descriptor)
	}

	func testOnlyTheCopiesOfAGuardianThatIsGoneAreSwept() throws {
		XCTAssertTrue(try XCTUnwrap(snapshot()).remove())
		let gone = try OwnedRuntimeInstalledPeerFixture.child()
		OwnedRuntimeInstalledPeerFixture.end(gone)
		let kept = ["op.\(getpid()).A", "op.1.A", "op.0.A", "op.-5.A", "op.x.A", "op.\(gone)", "op.\(gone).A.B", "xp.\(gone).A", "op.\(gone).link", "op.\(gone).open"]
		let swept = "op.\(gone).A"
		for name in kept + [swept] where !name.hasSuffix(".link") {
			XCTAssertEqual(mkdir(root + "/" + name, 0o700), 0)
			try Data("x".utf8).write(to: URL(fileURLWithPath: root + "/" + name + "/copy"))
		}
		XCTAssertEqual(chmod(root + "/op.\(gone).open", 0o755), 0)
		XCTAssertEqual(symlink(folder.path, root + "/op.\(gone).link"), 0)
		ManagedPTYSource.sweepStale(root: root)
		XCTAssertEqual(copies, kept.sorted())
		XCTAssertTrue(FileManager.default.fileExists(atPath: source))

		XCTAssertEqual(mkdir(root + "/" + swept, 0o700), 0)
		XCTAssertEqual(mkfifo(root + "/" + swept + "/pipe", 0o600), 0)
		ManagedPTYSource.sweepStale(root: root)
		XCTAssertTrue(copies.contains(swept), "what is not a copy is left, with its folder")
		XCTAssertEqual(unlink(root + "/" + swept + "/pipe"), 0)
		XCTAssertEqual(chmod(root, 0o755), 0)
		ManagedPTYSource.sweepStale(root: root)
		XCTAssertTrue(copies.contains(swept), "nothing is swept in a folder others may enter")
	}
}
