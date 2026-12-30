// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/RequestSpellingTests.swift

// ==============================================================================
// MODULE: Request Spelling Tests
// DESCRIPTION:
// The same letters can be written with other bytes, and the same bytes can be a
// text of another length. The limits of a request are those of the system, in
// bytes of UTF-8, however its caller spelled it.
// ==============================================================================

#if os(Linux)
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class RequestSpellingTests: XCTestCase {
	private let mark = String(repeating: "0a", count: 16)
	private func engineRequest(home: String, engineHome: String? = nil) -> [String: Any] {
		let support = "/" + kMacOSSupportHomeRelativePath
		return ["version": 1, "executable": (engineHome ?? home) + support + "/ollama-native-http/.ergopti-image-" + mark, "arguments": ["serve"],
			"device": "1", "inode": "2", "session_path": home + support + "/ollama-native-sessions/daemon-\(mark).json", "remaining_ms": 30_000,
			"home": home, "models_path": "", "network_policy": "/policy.json", "host": "127.0.0.1:11434", "proxy_url": ""]
	}

	/// A program whose name is too long for the system is refused, though the short spelling of its folder is not.
	func testAnEngineSpelledTooLongIsRefused() throws {
		for (letters, isOne) in [(100, true), (Int(PATH_MAX) / 3, false)] {
			let short = "/" + String(repeating: "\u{e9}", count: letters), long = "/" + String(repeating: "e\u{301}", count: letters)
			XCTAssertEqual(short, long, "the same letters")
			XCTAssertLessThan(short.utf8.count, Int(PATH_MAX) - 200)
			let request = try JSONSerialization.data(withJSONObject: engineRequest(home: short, engineHome: long))
			XCTAssertEqual(OwnedSuspendedImageRequest.parse(request, launcher: "/bin/ls") != nil, isOne, "\(letters)")
		}
	}

	/// The folder of the models has its longest size, which a request in UTF-16 can pass while it is short enough itself.
	func testTheModelsHaveTheirLongestName() throws {
		let home = "/someone"
		var fields = engineRequest(home: home)
		fields.merge(["bootstrap_path": home + "/" + kMacOSSupportHomeRelativePath + "/ollama-native-sessions/network-\(mark).json", "bootstrap_device": "1",
			"bootstrap_inode": "3", "store_mode": "environment", "store_cwd": FileManager.default.currentDirectoryPath]) { $1 }
		let longest = ManagedNetworkBootstrapPolicy.maximumProxyBytes
		for (size, isOne) in [(longest, true), (longest + 1, false)] {
			fields["models_path"] = String(repeating: "\u{6a21}", count: size / 3) + String(repeating: "a", count: size % 3)
			let text = String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self)
			let request = try XCTUnwrap(text.data(using: .utf16LittleEndian))
			XCTAssertLessThan(request.count, 65_536)
			XCTAssertEqual(OwnedSuspendedImageRequest.parse(request, launcher: "/bin/ls") != nil, isOne, "\(size)")
		}
	}

	/// A mark on the first bar makes it another letter: such a place is not one from the root.
	func testAMarkedBarIsNotTheRoot() throws {
		for (program, isOne) in [("/x/ollama", true), ("/\u{301}x/ollama", false)] {
			let environment = [["PROJECT_ROOT", "/a"], ["ERGOPTI_NATIVE_ARCH", "arm64"], ["ERGOPTI_NATIVE_PYTHONS", ""], ["ERGOPTI_BOOTSTRAP_OLLAMA_RESOLVED_BIN", program],
				["ERGOPTI_BOOTSTRAP_OLLAMA_INSTALL_DIR", ""], ["ERGOPTI_BOOTSTRAP_PYTHON", ""]]
			let fields: [String: Any] = ["version": 1, "source_path": "/engine/ensure-ollama-deps.sh", "source_sha256": String(repeating: "9f", count: 32),
				"environment": environment, "timeout_ms": 1000, "receipt_path": "/receipt", "nonce": "a"]
			XCTAssertEqual(ManagedPTYRequest.parse(try JSONSerialization.data(withJSONObject: fields)) != nil, isOne, program)
		}
	}
}
#endif
