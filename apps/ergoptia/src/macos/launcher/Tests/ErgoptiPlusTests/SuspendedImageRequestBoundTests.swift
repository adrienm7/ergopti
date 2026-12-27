// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageRequestBoundTests.swift

// ==============================================================================
// MODULE: Suspended Image Request Bound Tests
// DESCRIPTION:
// The request of the local AI engine at its limits: paths as long as the system
// allows and one byte longer, places that only look like the right ones, and
// numbers written another way.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageRequestBoundTests: XCTestCase {
	private let mark = "0123456789abcdef0123456789abcdef"
	private func plain(_ home: String) -> [String: Any] {
		let support = home + "/" + kMacOSSupportHomeRelativePath
		return ["version": 1, "executable": support + "/ollama-native-http/.ergopti-image-" + mark, "arguments": ["serve"], "device": "1",
			"inode": "2", "session_path": support + "/ollama-native-sessions/daemon-\(mark).json", "remaining_ms": 30_000, "home": home,
			"models_path": "", "network_policy": home + "/policy.json", "host": "127.0.0.1:11434", "proxy_url": ""]
	}
	private func snapshot(_ home: String, cwd: String = FileManager.default.currentDirectoryPath) -> [String: Any] {
		["bootstrap_path": home + "/" + kMacOSSupportHomeRelativePath + "/ollama-native-sessions/network-\(mark).json",
			"bootstrap_device": "1", "bootstrap_inode": "1", "store_mode": "default", "store_cwd": cwd]
	}
	private func parse(_ fields: [String: Any], launcher: String = "/bin/ls") -> OwnedSuspendedImageRequest? {
		(try? JSONSerialization.data(withJSONObject: fields)).flatMap { OwnedSuspendedImageRequest.parse($0, launcher: launcher) }
	}
	private let someone = "/Users/someone"
	private func changed(_ key: String, _ value: Any, _ extra: [String: Any] = [:]) -> [String: Any] {
		var fields = plain(someone).merging(extra) { $1 }
		fields[key] = value
		return fields
	}
	/// A home for which the path made by `make` has exactly this many bytes.
	private func home(_ length: Int, for make: (String) -> Any?) -> String {
		let fixed = (make("") as? String)?.utf8.count ?? 0
		return "/" + String(repeating: "h", count: length - fixed - 1)
	}

	func testAPathAsLongAsTheSystemAllowsIsTooLong() {
		let session: (String) -> Any? = { self.plain($0)["session_path"] }
		XCTAssertNotNil(parse(plain(home(Int(PATH_MAX) - 1, for: session))))
		XCTAssertNil(parse(plain(home(Int(PATH_MAX), for: session))))
		let network: (String) -> Any? = { self.snapshot($0)["bootstrap_path"] }
		for (length, admitted) in [(Int(PATH_MAX) - 1, true), (Int(PATH_MAX), false)] {
			let long = home(length, for: network)
			XCTAssertEqual(parse(plain(long).merging(snapshot(long)) { $1 }) != nil, admitted, "\(length)")
		}
	}

	func testAFolderThatOnlyLooksRightIsRefused() {
		let support = someone + "/" + kMacOSSupportHomeRelativePath
		XCTAssertNil(parse(changed("executable", support + "/ollama-native-httq/.ergopti-image-" + mark)))
		XCTAssertNil(parse(changed("session_path", support + "/ollama-native-sessionz/daemon-\(mark).json")))
		XCTAssertNil(parse(changed("session_path", support + "/ollama-native-sessions/daemon-g\(mark.dropFirst()).json")), "the first letter counts too")
		XCTAssertNil(parse(changed("host", "192.0.0.1:11434")))
		XCTAssertNil(parse(changed("proxy_url", "http://192.0.0.1:8080")))
	}

	func testAPathWithAnEmptyOrADottedStepIsRefused() {
		for bad in ["/a//b", "/a/./b", "/a/../b", "/a/", "/"] {
			XCTAssertNil(parse(changed("network_policy", bad)), bad)
		}
		XCTAssertNil(parse(changed("models_path", someone + "/a/../b")), "a store of the user's is a whole path")
		XCTAssertNotNil(parse(changed("network_policy", "/a/.b/b..")))
	}

	func testTheRootIsNeverTheStoresFolder() {
		let former = FileManager.default.currentDirectoryPath
		defer { XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(former)) }
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath("/"))
		XCTAssertNil(parse(plain(someone).merging(snapshot(someone, cwd: "/")) { $1 }))
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath("/bin"))
		let bin = FileManager.default.currentDirectoryPath
		XCTAssertNotNil(parse(plain(someone).merging(snapshot(someone, cwd: bin)) { $1 }), "the first inode is one like any other")
	}

	func testAWholeNumberWrittenWithADecimalPointIsRefused() throws {
		let text = String(decoding: try JSONSerialization.data(withJSONObject: plain(someone)), as: UTF8.self)
		XCTAssertNotNil(OwnedSuspendedImageRequest.parse(Data(text.utf8), launcher: "/bin/ls"))
		for (key, whole) in [("version", "1"), ("remaining_ms", "30000")] {
			let other = text.replacingOccurrences(of: "\"\(key)\":\(whole)", with: "\"\(key)\":\(whole).0")
			XCTAssertNotEqual(other, text)
			XCTAssertNil(OwnedSuspendedImageRequest.parse(Data(other.utf8), launcher: "/bin/ls"), key)
		}
	}

	func testTheLauncherIsNamedWholeEvenWhenAnotherWorkerAnswers() {
		let worker: [String: Any] = ["outgoing_worker": "/A.app/Contents/MacOS/\(Identifiers.App.name)", "outgoing_device": "1",
			"outgoing_inode": "1", "outgoing_sha256": String(repeating: "a", count: 64)]
		let fields = plain(someone).merging(worker) { $1 }
		XCTAssertNotNil(parse(fields, launcher: "/absent"))
		XCTAssertNil(parse(fields, launcher: "launcher"))
		XCTAssertNil(parse(fields, launcher: ""))
	}
}
