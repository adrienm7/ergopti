// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageCustodyTests.swift

// ==============================================================================
// MODULE: Suspended Image Custody Tests
// DESCRIPTION:
// The local AI engine is started stopped, then released once its secrets are
// written. Between the two every file it depends on is changed, one thing at a
// time: the engine then never runs, and its end is told in full.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageCustodyTests: XCTestCase {
	private let mark = "0123456789abcdef0123456789abcdef"
	private var home: URL!, previousFolder = ""
	private var request: [String: Any] = [:]
	private var runtime: URL { home.appendingPathComponent(kMacOSSupportHomeRelativePath + "/ollama-native-http") }
	private var sessions: URL { home.appendingPathComponent(kMacOSSupportHomeRelativePath + "/ollama-native-sessions") }
	private var engine: String { runtime.path + "/.ergopti-image-" + mark }
	private var session: String { sessions.path + "/daemon-\(mark).json" }
	private var network: String { sessions.path + "/network-\(mark).json" }
	private var worker: String { home.path + "/Outgoing.app/Contents/MacOS/" + Identifiers.App.name }
	private var ran: Bool { FileManager.default.fileExists(atPath: home.path + "/ran") }

	override func setUpWithError() throws {
		previousFolder = FileManager.default.currentDirectoryPath
		try begin()
	}
	override func tearDownWithError() throws { try end() }
	private func end() throws {
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(previousFolder))
		try FileManager.default.removeItem(at: home)
	}
	private func renew() throws { try end(); try begin() }

	private func write(_ text: String, _ path: String, mode: mode_t = 0o600) throws {
		try? FileManager.default.removeItem(atPath: path)
		try Data(text.utf8).write(to: URL(fileURLWithPath: path))
		XCTAssertEqual(chmod(path, mode), 0)
	}
	private func identity(_ path: String) -> (device: String, inode: String) {
		var value = stat()
		XCTAssertEqual(lstat(path, &value), 0, path)
		return (String(UInt32(bitPattern: value.st_dev)), String(value.st_ino))
	}
	/// An engine that says it ran, the empty files its secrets go to, and the request that names them.
	private func begin() throws {
		let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("custody " + UUID().uuidString)
		for path in [folder.path, folder.path + "/" + kMacOSSupportHomeRelativePath, folder.path + "/Outgoing.app/Contents/MacOS"] {
			try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		}
		home = URL(fileURLWithPath: String(cString: try XCTUnwrap(realpath(folder.path, nil))))
		for place in [runtime, sessions] { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) }
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(home.path))
		try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/sh").resolvingSymlinksInPath(), to: URL(fileURLWithPath: engine))
		XCTAssertEqual(chmod(engine, 0o700), 0)
		try write("echo \"$ERGOPTI_OLLAMA_NATIVE_SESSION\" > ran; exit 5\n", home.path + "/serve")
		try write("", session); try write("", network)
		// Any signed program stands for the launcher here: it is read and never started.
		try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/cat").resolvingSymlinksInPath(), to: URL(fileURLWithPath: worker))
		XCTAssertEqual(chmod(worker, 0o755), 0)
		let codesign = Process()
		codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
		codesign.arguments = ["--force", "-s", "-", worker]
		codesign.standardOutput = FileHandle.nullDevice; codesign.standardError = FileHandle.nullDevice
		try codesign.run(); codesign.waitUntilExit()
		XCTAssertEqual(codesign.terminationStatus, 0)
		let image = identity(engine), outgoing = identity(worker), secrets = identity(network)
		let digest = SHA256.hash(data: try Data(contentsOf: URL(fileURLWithPath: worker))).map { String(format: "%02x", $0) }.joined()
		request = [
			"version": 1, "executable": engine, "arguments": ["serve"], "device": image.device, "inode": image.inode, "session_path": session,
			"remaining_ms": 20_000, "home": home.path, "models_path": "", "network_policy": home.path + "/policy.json", "host": "127.0.0.1:11434", "proxy_url": "",
			"outgoing_worker": worker, "outgoing_device": outgoing.device, "outgoing_inode": outgoing.inode, "outgoing_sha256": digest,
			"bootstrap_path": network, "bootstrap_device": secrets.device, "bootstrap_inode": secrets.inode, "store_mode": "default", "store_cwd": home.path,
		]
	}
	private func start(_ text: String? = nil) throws -> LauncherRoleProcess {
		let guardian = try LauncherRoleProcess([OwnedSuspendedImageGuardian.flag])
		guardian.say(try text ?? String(decoding: JSONSerialization.data(withJSONObject: request), as: UTF8.self) + "\n")
		return guardian
	}
	/// Puts the secrets in the very files the guardian holds.
	private func release() throws {
		for path in [session, network] {
			let file = try XCTUnwrap(FileHandle(forWritingAtPath: path))
			try file.write(contentsOf: Data("secret".utf8)); try file.close()
		}
	}
	private let closed = ["V1 BOOTSTRAP_CLOSED 0", "V1 OUTGOING_CLOSED 0"]
	private func retired(_ status: Int32) -> [String] { closed + ["V1 RETIRED \(status) 1 1 0 0 0 0"] }

	func testTheEngineRunsOnceItsSecretsAreWritten() throws {
		let guardian = try start(), first = try XCTUnwrap(guardian.next()).split(separator: " ").map(String.init), image = identity(engine)
		XCTAssertEqual(first.count, 8)
		XCTAssertEqual(first.prefix(2) + first.suffix(2), ["V1", "IMAGE_READY", image.device, image.inode])
		XCTAssertEqual(first[3], String(geteuid()))
		XCTAssertFalse(ran)
		try release()
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.rest(), ["V1 ACTIVE"] + retired(5))
		XCTAssertEqual(guardian.exit(), 0)
		XCTAssertEqual(try String(contentsOfFile: home.path + "/ran", encoding: .utf8), session + "\n")
		guardian.end()
	}

	func testAFileChangedBeforeTheReleaseStopsTheEngine() throws {
		func rewrite(_ path: String, _ mode: mode_t = 0o600) throws {
			let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
			XCTAssertEqual(unlink(path), 0)
			try bytes.write(to: URL(fileURLWithPath: path)); XCTAssertEqual(chmod(path, mode), 0)
		}
		func fill(_ path: String, _ size: Int) throws { let file = try XCTUnwrap(FileHandle(forWritingAtPath: path)); try file.write(contentsOf: Data(count: size)); try file.close() }
		func touch(_ path: String) { XCTAssertEqual(utimes(path, [timeval(tv_sec: 5, tv_usec: 0), timeval(tv_sec: 5, tv_usec: 0)]), 0) }
		var changes: [(String, () throws -> Void)] = [
			("the folder of secrets opened", { XCTAssertEqual(chmod(self.sessions.path, 0o750), 0) }),
			("the folder of secrets moved", { XCTAssertEqual(rename(self.sessions.path, self.sessions.path + "2"), 0) }),
			("the folder of secrets replaced", {
				XCTAssertEqual(rename(self.sessions.path, self.sessions.path + "2"), 0)
				try FileManager.default.copyItem(atPath: self.sessions.path + "2", toPath: self.sessions.path)
			}),
			("secrets too long", { try fill(self.session, 4097) }), ("network secrets too long", { try fill(self.network, ManagedNetworkBootstrapPolicy.maximumMetadataBytes + 1) }),
			("the engine replaced", { try rewrite(self.engine, 0o700) }), ("the engine removed", { XCTAssertEqual(unlink(self.engine), 0) }),
			("the worker replaced", { try rewrite(self.worker, 0o755) }), ("the worker removed", { XCTAssertEqual(unlink(self.worker), 0) }),
			("the worker opened to others", { XCTAssertEqual(chmod(self.worker, 0o777), 0) }), ("the worker no longer a program", { XCTAssertEqual(chmod(self.worker, 0o644), 0) }),
			("the worker of another date", { touch(self.worker) }), ("the worker longer", { let file = FileHandle(forWritingAtPath: self.worker); file?.seekToEndOfFile(); file?.write(Data([0])); file?.closeFile() }),
		]
		for path in [session, network] {
			let name = URL(fileURLWithPath: path).lastPathComponent
			changes += [
				(name + " empty", { XCTAssertEqual(truncate(path, 0), 0) }), (name + " readable by others", { XCTAssertEqual(chmod(path, 0o640), 0) }),
				(name + " with a second name", { XCTAssertEqual(link(path, path + "2"), 0) }), (name + " replaced", { try rewrite(path) }),
				(name + " removed", { XCTAssertEqual(unlink(path), 0) }),
				(name + " a link", { XCTAssertEqual(rename(path, path + "2"), 0); XCTAssertEqual(symlink(path + "2", path), 0) }),
			]
		}
		let count = changes.count
		for index in 0..<count {
			let guardian = try start()
			XCTAssertEqual(guardian.next()?.hasPrefix("V1 IMAGE_READY "), true, changes[index].0)
			try release()
			// The paths of this round: the changes read them when they run.
			try changes[index].1()
			guardian.say("ACTIVATE\n")
			let said = guardian.rest()
			XCTAssertEqual(said.filter { !$0.hasPrefix("V1 PENDING ") }, retired(128 + SIGKILL), changes[index].0)
			XCTAssertEqual(guardian.exit(), 0, changes[index].0)
			XCTAssertFalse(ran, changes[index].0)
			guardian.end()
			try renewKeepingPaths()
		}
	}
	/// Starts again in the same folder, so that a change prepared for these paths still names them.
	private func renewKeepingPaths() throws {
		let place = try XCTUnwrap(home).path
		try renew()
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(previousFolder))
		XCTAssertEqual(rename(home.path, place), 0)
		let moved = home.path
		home = URL(fileURLWithPath: place)
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(place))
		for (key, value) in request { if let text = value as? String { request[key] = text.replacingOccurrences(of: moved, with: place) } }
	}

	func testAnythingButOneReleaseEndsTheEngine() throws {
		for words in ["CANCEL\n", "activate\n", "\n", "CANCEL\nACTIVATE\n"] {
			let guardian = try start()
			XCTAssertEqual(guardian.next()?.hasPrefix("V1 IMAGE_READY "), true, words)
			try release()
			guardian.say(words)
			let said = guardian.rest()
			XCTAssertEqual(said.filter { !$0.hasPrefix("V1 PENDING ") }, retired(128 + SIGKILL), words)
			XCTAssertLessThanOrEqual(said.count, 4, words)
			XCTAssertFalse(ran, words)
			guardian.end()
			try renew()
		}
		try write("echo x > ran; exec sleep 60\n", home.path + "/serve")
		let guardian = try start()
		XCTAssertEqual(guardian.next()?.hasPrefix("V1 IMAGE_READY "), true)
		try release()
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.next(), "V1 ACTIVE")
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.rest().last?.hasPrefix("V1 RETIRED "), true, "released twice")
		guardian.end()
	}

	func testAnEngineNeverReleasedEndsByItself() throws {
		request["remaining_ms"] = 1_500
		let guardian = try start()
		XCTAssertEqual(guardian.next()?.hasPrefix("V1 IMAGE_READY "), true)
		XCTAssertEqual(guardian.rest().filter { !$0.hasPrefix("V1 PENDING ") }, retired(128 + SIGKILL))
		XCTAssertFalse(ran)
		guardian.end()
	}

	// =============================
	// ===== 1.1) At the start =====
	// =============================

	private func assertRefused(_ error: Int32, _ name: String, _ change: () throws -> Void, line: UInt = #line) throws {
		try change()
		let guardian = try start()
		XCTAssertEqual(guardian.rest(), ["V1 REFUSED \(error)"], name, line: line)
		XCTAssertEqual(guardian.exit(), 0, name, line: line)
		XCTAssertFalse(ran, name, line: line)
		guardian.end()
		try renew()
	}
	func testAFileThatIsNotReadyRefusesTheRequest() throws {
		for (name, change) in [
			("no engine", { XCTAssertEqual(unlink(self.engine), 0) }), ("no secrets", { XCTAssertEqual(unlink(self.session), 0) }), ("no network secrets", { XCTAssertEqual(unlink(self.network), 0) }),
			("no worker", { XCTAssertEqual(unlink(self.worker), 0) }), ("no folder", { try FileManager.default.removeItem(at: self.sessions) }),
			("a linked engine", { XCTAssertEqual(rename(self.engine, self.engine + "2"), 0); XCTAssertEqual(symlink(self.engine + "2", self.engine), 0) }),
			("a linked worker", { XCTAssertEqual(rename(self.worker, self.worker + "2"), 0); XCTAssertEqual(symlink(self.worker + "2", self.worker), 0) }),
		] as [(String, () throws -> Void)] { try assertRefused(EIO, name, change) }
		for (name, change) in [
			("secrets already there", { try self.write("x", self.session) }), ("network secrets already there", { let file = FileHandle(forWritingAtPath: self.network); file?.write(Data([1])); file?.closeFile() }),
			("secrets readable by others", { XCTAssertEqual(chmod(self.session, 0o644), 0) }), ("a folder open to others", { XCTAssertEqual(chmod(self.sessions.path, 0o755), 0) }),
			("network secrets readable by others", { XCTAssertEqual(chmod(self.network, 0o644), 0) }), ("secrets with a second name", { XCTAssertEqual(link(self.session, self.session + "2"), 0) }),
			("another file of network secrets", { self.request["bootstrap_inode"] = self.identity(self.session).inode }), ("network secrets of another disk", { self.request["bootstrap_device"] = "1" }),
			("another worker's number", { self.request["outgoing_inode"] = "1" }), ("another worker's disk", { self.request["outgoing_device"] = "1" }),
			("another worker's bytes", { self.request["outgoing_sha256"] = String(repeating: "0", count: 64) }), ("a worker others can change", { XCTAssertEqual(chmod(self.worker, 0o775), 0) }),
			("a worker that takes its owner's rights", { XCTAssertEqual(chmod(self.worker, 0o4755), 0) }), ("a worker nobody can run", { XCTAssertEqual(chmod(self.worker, 0o644), 0) }),
			("an empty worker", { XCTAssertEqual(truncate(self.worker, 0), 0) }),
		] as [(String, () throws -> Void)] { try assertRefused(ESTALE, name, change) }
	}

	func testOnlyOneExactRequestIsRead() throws {
		let whole = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)
		for words in ["\n", "{}\n", "CANCEL\n", whole + "\nCANCEL\n"] {
			let guardian = try start(words)
			XCTAssertEqual(guardian.rest(), ["V1 REFUSED \(EINVAL)"], String(words.prefix(20)))
			XCTAssertEqual(guardian.exit(), 0)
			guardian.end()
		}
		for words in ["", whole, String(repeating: "a", count: 65_538)] {
			let guardian = try LauncherRoleProcess([OwnedSuspendedImageGuardian.flag])
			if !words.isEmpty { guardian.say(words) }
			guardian.hangUp()
			XCTAssertEqual(guardian.rest(), [], "nobody is left to be told")
			XCTAssertEqual(guardian.exit(), 0)
			guardian.end()
		}
		request["remaining_ms"] = 1
		let late = try start()
		let said = late.rest()
		XCTAssertTrue([["V1 REFUSED \(ETIMEDOUT)"], ["V1 REFUSED \(ESTALE)"]].contains(said), "the time ends before or while the worker is read: \(said)")
		late.end()
		XCTAssertFalse(ran)
	}

	func testALogThatCannotBeKeptRefusesTheEngine() throws {
		request["log_directory"] = home.path + "/absent/logs"
		try write("", home.path + "/absent")
		let guardian = try start()
		XCTAssertEqual(guardian.rest(), ["V1 REFUSED \(EIO)"])
		XCTAssertEqual(guardian.exit(), 0)
		XCTAssertFalse(ran)
		guardian.end()
	}
}
#endif
