// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageGuardianScene.swift

// ==============================================================================
// MODULE: Suspended Image Guardian Scene
// DESCRIPTION:
// One home of its own for one run of the local AI engine's guardian: a shell that
// plays the engine, a signed file that stands for the outgoing worker, the empty
// files the secrets go to, and the request that names them.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageGuardianScene {
	private let mark = "0123456789abcdef0123456789abcdef"
	private let previous: String
	let home: URL
	var request: [String: Any] = [:]
	private var support: String { home.path + "/" + kMacOSSupportHomeRelativePath }
	var engine: String { support + "/ollama-native-http/.ergopti-image-" + mark }
	var session: String { support + "/ollama-native-sessions/daemon-\(mark).json" }
	var network: String { support + "/ollama-native-sessions/network-\(mark).json" }
	var worker: String { home.path + "/Outgoing.app/Contents/MacOS/" + Identifiers.App.name }
	var relay: String { home.path + "/Outgoing.app/Contents/MacOS/" + SuspendedImageProxyRelay.executableName }
	var logs: String { home.path + "/logs" }

	/// - Parameter workerBytes: The outgoing worker's content; a copy of `cat` when nil.
	init(workerBytes: Data? = nil) throws {
		previous = FileManager.default.currentDirectoryPath
		let folder = try OwnedRuntimeFixtureDirectory.create()
		home = folder
		for path in [support + "/ollama-native-http", support + "/ollama-native-sessions", folder.path + "/Outgoing.app/Contents/MacOS", folder.path + "/logs"] {
			try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		}
		for path in [support, support + "/ollama-native-sessions"] { XCTAssertEqual(chmod(path, 0o700), 0) }
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(home.path))
		try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/sh").resolvingSymlinksInPath(), to: URL(fileURLWithPath: engine))
		XCTAssertEqual(chmod(engine, 0o700), 0)
		try serve("exit 5")
		try write("", session); try write("", network)
		if let workerBytes {
			XCTAssertTrue(FileManager.default.createFile(atPath: worker, contents: workerBytes))
		} else {
			try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/cat").resolvingSymlinksInPath(), to: URL(fileURLWithPath: worker))
		}
		XCTAssertEqual(chmod(worker, 0o755), 0)
		try sign(worker)
		let image = identity(engine), outgoing = identity(worker), secrets = identity(network)
		let digest = SHA256.hash(data: try Data(contentsOf: URL(fileURLWithPath: worker))).map { String(format: "%02x", $0) }.joined()
		request = [
			"version": 1, "executable": engine, "arguments": ["serve"], "device": image.device, "inode": image.inode, "session_path": session,
			"remaining_ms": 20_000, "home": home.path, "models_path": "", "network_policy": home.path + "/policy.json", "host": "127.0.0.1:11434", "proxy_url": "",
			"outgoing_worker": worker, "outgoing_device": outgoing.device, "outgoing_inode": outgoing.inode, "outgoing_sha256": digest,
			"bootstrap_path": network, "bootstrap_device": secrets.device, "bootstrap_inode": secrets.inode, "store_mode": "default", "store_cwd": home.path,
		]
	}

	/// Goes back to the test's own folder and removes the home it created.
	func remove() throws {
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(previous))
		try FileManager.default.removeItem(at: home)
	}
	func write(_ text: String, _ path: String, mode: mode_t = 0o600) throws {
		try Data(text.utf8).write(to: URL(fileURLWithPath: path))
		XCTAssertEqual(chmod(path, mode), 0)
	}
	/// What the engine does once it is released.
	func serve(_ script: String) throws { try write(script + "\n", home.path + "/serve") }
	func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: home.path + "/" + name) }
	func text(_ name: String) throws -> String { try String(contentsOfFile: home.path + "/" + name, encoding: .utf8) }
	/// Every line kept in the day's logs.
	func logged() throws -> [String] {
		try FileManager.default.contentsOfDirectory(atPath: logs).sorted().flatMap {
			try String(contentsOfFile: logs + "/" + $0, encoding: .utf8).split(separator: "\n").map { line in
				String(line.drop(while: { $0 != "]" }).dropFirst(2))
			}
		}
	}
	private func identity(_ path: String) -> (device: String, inode: String) {
		var value = stat()
		XCTAssertEqual(lstat(path, &value), 0, path)
		return (String(UInt32(bitPattern: value.st_dev)), String(value.st_ino))
	}
	func sign(_ path: String) throws {
		let signer = Process()
		signer.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
		signer.arguments = ["--force", "-s", "-", path]
		signer.standardOutput = FileHandle.nullDevice; signer.standardError = FileHandle.nullDevice
		try signer.run(); signer.waitUntilExit()
		XCTAssertEqual(signer.terminationStatus, 0)
	}
	/// A sign-in relay played by a script, and the request fields that ask for it.
	func addRelay(_ script: String) throws {
		try write("#!/bin/sh\n" + script + "\n", relay, mode: 0o755)
		try sign(relay)
		request["relay_upstream"] = "http://proxy.example:8080"
		request["relay_dial_ms"] = 1000; request["relay_handshake_ms"] = 1000; request["relay_idle_ms"] = 1000
	}
	let token = String(repeating: "9f", count: 32)
	/// The one line the relay says once it listens.
	var relayLine: String { "echo '{\"schema\":1,\"port\":4321,\"token\":\"\(token)\"}'" }

	func line() throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self) + "\n" }
	func start() throws -> LauncherRoleProcess {
		let guardian = try LauncherRoleProcess([OwnedSuspendedImageGuardian.flag])
		guardian.say(try line())
		return guardian
	}
	/// Puts the secrets in the very files the guardian holds.
	func release() throws {
		for path in [session, network] {
			let file = try XCTUnwrap(FileHandle(forWritingAtPath: path))
			try file.write(contentsOf: Data("secret".utf8)); try file.close()
		}
	}
}

/// What a guardian says once its engine is gone and every file it held is closed.
func suspendedImageRetired(_ status: Int32) -> [String] {
	["V1 BOOTSTRAP_CLOSED 0", "V1 OUTGOING_CLOSED 0", "V1 RETIRED \(status) 1 1 0 0 0 0"]
}
#endif
