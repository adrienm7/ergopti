// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InstalledOllamaServer.swift

// ==============================================================================
// MODULE: Installed Ollama Server
// DESCRIPTION:
// A home of its own where the server of the local AI is installed and runs: a copy
// of the launcher that listens, started under its own name or under a second one.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import Sparkle
import XCTest
@testable import ErgoptiPlus

final class InstalledOllamaServer {
	private enum Failure: Error { case silent }
	let home: URL
	private let server = Process(), alias: ManagedImageAlias?
	private(set) var port = 0
	private let program: URL, identity: stat, former: String
	private var source: Int32 = -1

	/// - Parameter isAliased: Whether it runs under a second name, with its receipt.
	init(isAliased: Bool) throws {
		home = FileManager.default.temporaryDirectory.appendingPathComponent("ollama-installed-" + UUID().uuidString).resolvingSymlinksInPath()
		program = home.appendingPathComponent("\(kMacOSSupportHomeRelativePath)/ollama-native-http/ollama")
		let folder = program.deletingLastPathComponent(), frameworks = folder.deletingLastPathComponent().appendingPathComponent("Frameworks")
		for place in [folder, frameworks] {
			try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		}
		try FileManager.default.copyItem(at: OwnedProgramForwardingTests.launcherExecutable(), to: program)
		try FileManager.default.copyItem(at: Bundle(for: SPUUpdater.self).bundleURL, to: frameworks.appendingPathComponent("Sparkle.framework"))
		source = Darwin.open(program.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
		var identity = stat()
		XCTAssertEqual(fstat(source, &identity), 0)
		self.identity = identity
		let fingerprint = try ManagedImageAlias.fingerprint(source, progress: {})
		alias = isAliased ? try ManagedImageAlias.acquire(retainedSource: source, directory: folder.path, device: UInt64(UInt32(truncatingIfNeeded: identity.st_dev)),
			inode: UInt64(identity.st_ino), fingerprint: fingerprint, register: { _ in }, progress: {}) : nil
		former = String(cString: getenv("HOME"))
		setenv("HOME", home.path, 1)
		server.executableURL = alias.map { URL(fileURLWithPath: $0.executable) } ?? program
		server.arguments = [ManagedOllamaListenerFixture.flag, home.path, "length", "8"]
		server.standardInput = FileHandle.nullDevice; server.standardOutput = FileHandle.nullDevice; server.standardError = FileHandle.nullDevice
		try server.run()
		let limit = ProcessInfo.processInfo.systemUptime + 10
		while port == 0 {
			guard ProcessInfo.processInfo.systemUptime < limit else { throw Failure.silent }
			usleep(LauncherTimings.testPoll.microseconds)
			let profile = try? JSONSerialization.jsonObject(with: Data(contentsOf: home.appendingPathComponent("profile.json"))) as? [String: Any]
			port = profile?["port"] as? Int ?? 0
		}
	}
	func leave() throws {
		if server.isRunning { kill(server.processIdentifier, SIGKILL) }
		server.waitUntilExit()
		setenv("HOME", former, 1)
		try alias?.retire()
		Darwin.close(source)
		try FileManager.default.removeItem(at: home)
	}

	/// What a caller asks to learn who listens.
	var probe: [String: Any] {
		var fields: [String: Any] = ["version": 1, "executable": program.path, "device": String(UInt32(truncatingIfNeeded: identity.st_dev)),
			"inode": String(identity.st_ino), "port": port, "timeout_ms": 5000]
		if let alias { fields["source_alias"] = alias.proof.fields }
		return fields
	}
	/// What a caller asks of the listener it knows.
	func request(to listener: [String: Any]) -> [String: Any] {
		let word = String(repeating: "a", count: 64), digest = SHA256.hash(data: Data()).map { String(format: "%02x", $0) }.joined()
		var fields = probe
		for key in ["pid", "start_seconds", "start_microseconds"] { fields[key] = listener[key] }
		return fields.merging(["method": "GET", "path": "/api/ergopti-native-http-admission", "body": "", "idle_ms": 5000,
			"headers": [["X-Ergopti-Native-Session", word], ["X-Ergopti-Native-Challenge", word], ["X-Ergopti-Native-Body-SHA256", digest]]]) { $1 }
	}
}
