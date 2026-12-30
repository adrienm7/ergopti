// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageRequestTests.swift

// ==============================================================================
// MODULE: Suspended Image Request Tests
// DESCRIPTION:
// The request that starts the local AI engine: which program, for whom, on which
// port. One field wrong refuses it whole, and what the engine is told comes from
// the request alone.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageRequestTests: XCTestCase {
	private let home = "/Users/someone", mark = "0123456789abcdef0123456789abcdef"
	private var cut: String { String(mark.dropLast()) }
	private let other = "fedcba9876543210fedcba9876543210"
	private var support: String { home + "/" + kMacOSSupportHomeRelativePath }
	private var sessions: String { support + "/ollama-native-sessions/" }
	private var program: String { support + "/ollama-native-http/.ergopti-image-" + mark }
	private var plain: [String: Any] {
		["version": 1, "executable": program, "arguments": ["serve"], "device": "4294967295", "inode": "2", "session_path": sessions + "daemon-\(mark).json",
		 "remaining_ms": 30_000, "home": home, "models_path": "", "network_policy": home + "/policy.json", "host": "127.0.0.1:11434", "proxy_url": ""]
	}
	private var outgoing: [String: Any] {
		["outgoing_worker": "/Applications/A.app/Contents/MacOS/\(Identifiers.App.name)", "outgoing_device": "4294967295", "outgoing_inode": "9",
		 "outgoing_sha256": String(repeating: "9f", count: 32)]
	}
	private var bootstrap: [String: Any] {
		["bootstrap_path": sessions + "network-\(mark).json", "bootstrap_device": "4294967295", "bootstrap_inode": "3", "store_mode": "default",
		 "store_cwd": FileManager.default.currentDirectoryPath]
	}
	private func parse(_ parts: [String: Any]..., launcher: String = "/bin/ls") -> OwnedSuspendedImageRequest? {
		var fields = plain
		for part in parts { fields.merge(part) { $1 } }
		return (try? JSONSerialization.data(withJSONObject: fields)).flatMap { OwnedSuspendedImageRequest.parse($0, launcher: launcher) }
	}
	private func without(_ keys: String..., in extra: [String: Any] = [:]) -> OwnedSuspendedImageRequest? {
		var fields = plain.merging(extra) { $1 }
		keys.forEach { fields[$0] = nil }
		return (try? JSONSerialization.data(withJSONObject: fields)).flatMap { OwnedSuspendedImageRequest.parse($0, launcher: "/bin/ls") }
	}

	func testTheEngineIsToldOnlyWhatTheRequestSays() throws {
		let request = try XCTUnwrap(parse())
		var launcher = stat()
		XCTAssertEqual(lstat("/bin/ls", &launcher), 0)
		XCTAssertEqual([request.executable, request.sessionPath, request.outgoingWorker], [program, sessions + "daemon-\(mark).json", "/bin/ls"])
		XCTAssertEqual(request.arguments, ["serve"])
		XCTAssertEqual([request.device, request.inode, UInt64(request.remainingMilliseconds)], [4_294_967_295, 2, 30_000])
		XCTAssertNil(request.outgoingSHA256)
		XCTAssertNil(request.bootstrap)
		XCTAssertNil(request.relay)
		XCTAssertNil(request.logDirectory)
		XCTAssertFalse(request.listenerEvent)
		XCTAssertEqual(request.environment, [
			"HOME": home, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8", "OLLAMA_HOST": "127.0.0.1:11434",
			"ERGOPTI_OLLAMA_NATIVE_HTTP": "1", "ERGOPTI_OLLAMA_NATIVE_SESSION": sessions + "daemon-\(mark).json",
			"ERGOPTI_OLLAMA_NETWORK_POLICY": home + "/policy.json", "ERGOPTI_OLLAMA_NATIVE_HTTP_IDLE_TIMEOUT": "60",
			"ERGOPTI_LAUNCHER_EXECUTABLE": "/bin/ls", "ERGOPTI_LAUNCHER_DEVICE": String(UInt32(bitPattern: launcher.st_dev)),
			"ERGOPTI_LAUNCHER_INODE": String(launcher.st_ino),
		])
	}

	func testEachOptionAddsItsOwnWords() throws {
		let models = try XCTUnwrap(parse(["models_path": home + "/models", "proxy_url": "http://127.0.0.1:8080"]))
		XCTAssertEqual(models.environment["OLLAMA_MODELS"], home + "/models")
		XCTAssertEqual(models.environment["https_proxy"], "http://127.0.0.1:8080")
		let other = try XCTUnwrap(parse(outgoing, launcher: "/absent"))
		XCTAssertEqual(other.environment["ERGOPTI_LAUNCHER_EXECUTABLE"], other.outgoingWorker)
		XCTAssertEqual(other.environment["ERGOPTI_LAUNCHER_DEVICE"], "4294967295")
		XCTAssertEqual(other.environment["ERGOPTI_LAUNCHER_INODE"], "9")
		XCTAssertEqual(other.outgoingSHA256, String(repeating: "9f", count: 32))
		let started = try XCTUnwrap(parse(bootstrap, ["listener_event": true, "log_directory": "/logs"]))
		XCTAssertEqual(started.environment["ERGOPTI_OLLAMA_NETWORK_BOOTSTRAP"], sessions + "network-\(mark).json")
		XCTAssertEqual(started.environment["ERGOPTI_OLLAMA_NETWORK_BOOTSTRAP_DEVICE"], "4294967295")
		XCTAssertEqual(started.environment["ERGOPTI_OLLAMA_NETWORK_BOOTSTRAP_INODE"], "3")
		XCTAssertEqual(started.bootstrap?.storeMode, "default")
		XCTAssertEqual(started.bootstrap?.cwd, FileManager.default.currentDirectoryPath)
		XCTAssertTrue(started.listenerEvent)
		XCTAssertEqual(started.logDirectory, "/logs")
		let store = try XCTUnwrap(parse(bootstrap, ["store_mode": "environment", "models_path": "models"]))
		XCTAssertEqual(store.environment["OLLAMA_MODELS"], "models", "with the snapshot, the user's own words are kept")
		for extra in [["listener_event": true], ["log_directory": "/logs"], ["listener_event": true, "log_directory": "/logs"]] as [[String: Any]] {
			XCTAssertNotNil(parse(extra))
			XCTAssertNotNil(parse(extra, outgoing))
			XCTAssertNotNil(parse(extra, outgoing, bootstrap))
		}
	}

	private func assertRefused(_ changes: [(String, Any)], with extra: [String: Any] = [:], line: UInt = #line) {
		XCTAssertNotNil(parse(extra), line: line)
		for (key, value) in changes { XCTAssertNil(parse(extra, [key: value]), "\(key) = \(value)", line: line) }
	}

	func testOneWrongFieldRefusesTheRequest() {
		let runtime = support + "/ollama-native-http/", long = "/" + String(repeating: "a", count: Int(PATH_MAX) - 1)
		let part0: [(String, Any)] = [
			("version", 2), ("version", true), ("version", 1.5), ("version", "1"), ("version", -1),
			("arguments", []), ("arguments", ["serve", "serve"]), ("arguments", "serve"),
			("device", 1), ("device", "4294967296"), ("device", "01"), ("device", "+1"), ("device", ""),
		]
		let part1: [(String, Any)] = [
			("inode", "0"), ("inode", 2), ("inode", "02"),
			("remaining_ms", 0), ("remaining_ms", 30_001), ("remaining_ms", -1), ("remaining_ms", true), ("remaining_ms", 1.5), ("remaining_ms", "1"),
			("home", "/Users/other"), ("home", "Users"), ("home", "/Users/someone/"), ("home", "/Users//someone"), ("home", "/Users/./someone"), ("home", "/Users/../someone"),
		]
		let part2: [(String, Any)] = [
			("models_path", "models"), ("models_path", "/models"), ("models_path", home), ("models_path", home + "/a\0"),
			("network_policy", "policy"), ("network_policy", "/a\0"), ("network_policy", long), ("network_policy", ""),
			("host", "127.0.0.1"), ("host", "127.0.0.1:"), ("host", "127.0.0.1:0"), ("host", "127.0.0.1:65536"), ("host", "127.0.0.1:080"), ("host", "0.0.0.0:80"),
		]
		let part3: [(String, Any)] = [
			("proxy_url", "127.0.0.1:8080"), ("proxy_url", "http://127.0.0.1:0"), ("proxy_url", "https://127.0.0.1:80"), ("proxy_url", "http://127.0.0.1:80/"),
			("executable", program + "0"), ("executable", String(program.dropLast())), ("executable", String(program.dropLast()) + "g"),
			("executable", String(program.dropLast()) + "/"), ("executable", String(program.dropLast()) + ":"), ("executable", String(program.dropLast()) + "`"),
		]
		let part4: [(String, Any)] = [
			("executable", runtime + ".ergopti-imago-" + mark), ("executable", "/elsewhere/.ergopti-image-" + mark),
			("session_path", sessions + "daemon-\(mark)0.json"), ("session_path", sessions + "daemon-\(cut).json"),
			("session_path", sessions + "daemon-\(cut)g.json"), ("session_path", sessions + "daemon-\(cut):.json"),
		]
		let part5: [(String, Any)] = [
			("session_path", sessions + "daemon-\(cut)`.json"), ("session_path", sessions + "daemon-\(mark).jsox"),
			("session_path", sessions + "demons-\(mark).json"), ("session_path", "/elsewhere/daemon-\(mark).json"),
			("listener_event", false), ("listener_event", 1), ("listener_event", "true"), ("log_directory", "logs"), ("log_directory", 1), ("extra", 1),
		]
		for part in [part0, part1, part2, part3, part4, part5] { assertRefused(part) }
		for key in plain.keys { XCTAssertNil(without(key), "without \(key)") }
		XCTAssertNotNil(parse(["remaining_ms": 1, "device": "0", "inode": "1", "host": "127.0.0.1:1", "network_policy": String(long.dropLast())]))
		XCTAssertNotNil(parse(["host": "127.0.0.1:65535"]))
		XCTAssertNil(parse(launcher: "/absent"), "a launcher that is not there")
		XCTAssertNil(parse(launcher: "/bin"), "a folder")
		XCTAssertNil(parse(launcher: "sh"))
	}

	func testTheOtherLauncherIsNamedWhole() {
		let path = "/Applications/A.app/Contents/MacOS/\(Identifiers.App.name)", hash = String(repeating: "9f", count: 32)
		let changes: [(String, Any)] = [
			("outgoing_worker", "A.app/Contents/MacOS/\(Identifiers.App.name)"), ("outgoing_worker", path + "2"), ("outgoing_worker", 1),
			("outgoing_device", "4294967296"), ("outgoing_device", 1), ("outgoing_inode", "0"), ("outgoing_inode", 9),
			("outgoing_sha256", String(hash.dropLast())), ("outgoing_sha256", hash + "0"), ("outgoing_sha256", "/" + hash.dropFirst()),
			("outgoing_sha256", ":" + hash.dropFirst()), ("outgoing_sha256", "`" + hash.dropFirst()), ("outgoing_sha256", "g" + hash.dropFirst()),
		]
		assertRefused(changes, with: outgoing)
		for key in outgoing.keys { XCTAssertNil(without(key, in: outgoing), "without \(key)") }
	}

	func testTheNetworkSnapshotBelongsToThisSession() {
		let changes: [(String, Any)] = [
			("bootstrap_path", sessions + "network-\(other).json"), ("bootstrap_path", "/elsewhere/network-\(mark).json"), ("bootstrap_path", 1),
			("bootstrap_device", "4294967296"), ("bootstrap_device", 1), ("bootstrap_inode", "0"), ("bootstrap_inode", 3),
			("store_mode", "environment"), ("store_mode", "other"), ("store_mode", 1), ("models_path", "models"), ("models_path", "a\0"),
			("store_cwd", "/elsewhere"), ("store_cwd", "."), ("proxy_url", "http://127.0.0.1:8080"),
		]
		assertRefused(changes, with: bootstrap)
		for key in bootstrap.keys { XCTAssertNil(without(key, in: bootstrap), "without \(key)") }
	}

	func testARequestIsBoundedAndIsOneObject() {
		for text in ["", "[]", "1", "{"] { XCTAssertNil(OwnedSuspendedImageRequest.parse(Data(text.utf8), launcher: "/bin/ls"), text) }
		func padded(_ size: Int) -> Data? {
			(try? JSONSerialization.data(withJSONObject: plain)).map { $0 + Data(repeating: 32, count: size - $0.count) }
		}
		XCTAssertNotNil(padded(65_536).flatMap { OwnedSuspendedImageRequest.parse($0, launcher: "/bin/ls") })
		XCTAssertNil(padded(65_537).flatMap { OwnedSuspendedImageRequest.parse($0, launcher: "/bin/ls") })
	}
}
