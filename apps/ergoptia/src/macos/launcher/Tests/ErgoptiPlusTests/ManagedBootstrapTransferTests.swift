// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedBootstrapTransferTests.swift

// ==============================================================================
// MODULE: Managed Bootstrap Transfer Tests
// DESCRIPTION:
// Whole downloads over answers this test plays in place of the network: what is
// published, the one word that names each failure, and that no failure leaves a
// file behind.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedBootstrapTransferTests: XCTestCase {
	private let body = Data("release archive".utf8)
	private let policy = ManagedBootstrapPolicy(maximumSelections: 8, maximumRedirects: 2, loopbackHosts: ["localhost"])
	private var folder: URL!
	private var output: String { folder.path + "/archive" }
	/// The requests the played network received.
	private var asked: [ManagedHTTPRequest] = []

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("transfer-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
			attributes: [.posixPermissions: 0o700])
		asked = []
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	/// One played answer: its frames, then the transport's status.
	private struct Answer {
		var status: Int32 = 0
		var frames: [(UInt8, Data)]
		var fallback: [ManagedHTTPFailureStage] = []
		var then: () -> Void = {}

		private static func json(_ fields: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: fields) }
		static func headers(_ status: Int, _ headers: [[String]] = []) -> (UInt8, Data) {
			(72, json(["version": 1, "status": status, "headers": headers]))
		}
		static func end(_ reason: String = "complete") -> (UInt8, Data) {
			(67, json(["version": 1, "success": reason == "complete", "reason": reason]))
		}
		static func file(_ parts: Data...) -> Answer { Answer(frames: [headers(200)] + parts.map { (68, $0) } + [end()]) }
		static func redirect(_ location: String, status: Int = 302, answered: Int32 = 1) -> Answer {
			Answer(status: answered, frames: [headers(status, [["Location", location]]), end("protocol")])
		}
	}

	private func download(_ answers: [Answer], digest: String? = nil, size: Int64? = nil, idle: Int? = nil,
						  output: String? = nil, started: TimeInterval = ProcessInfo.processInfo.systemUptime) -> String {
		let request = ManagedBootstrapRequest(url: URL(string: "https://a.example/dir/f")!,
			sha256: digest ?? SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined(),
			output: output ?? self.output, timeoutMilliseconds: 20_000, idleTimeoutMilliseconds: idle, size: size)
		var left = answers
		return ManagedBootstrapDownload.execute(request, policy: policy, started: started, environment: [:],
			settingsProvider: { nil }) { native, fallback, send in
			self.asked.append(native)
			guard !left.isEmpty else { return 1 }
			let answer = left.removeFirst()
			answer.fallback.forEach(fallback)
			// A refused frame cancels the rest, except the end that closes the session.
			var open = true
			for (tag, bytes) in answer.frames where open || tag == 67 {
				open = send(ManagedHTTPFrame.encode(tag: tag, bytes: bytes)!) && open
			}
			answer.then()
			return answer.status
		}
	}

	private func contents() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path) }

	private func errors(_ body: () -> Void) throws -> String {
		let file = NSTemporaryDirectory() + "transfer-errors-" + UUID().uuidString
		let writing = Darwin.open(file, O_RDWR | O_CREAT | O_TRUNC, 0o600), saved = dup(STDERR_FILENO)
		defer { unlink(file) }
		dup2(writing, STDERR_FILENO)
		body()
		dup2(saved, STDERR_FILENO)
		Darwin.close(saved)
		Darwin.close(writing)
		return try String(contentsOfFile: file, encoding: .utf8)
	}

	func testAPinnedFileIsPublishedWholeAndAlone() throws {
		let descriptor = nextFreeDescriptor()
		XCTAssertEqual(download([.file(body.prefix(4), body.dropFirst(4))], size: Int64(body.count), idle: 1500), "complete")
		XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: output)), body)
		XCTAssertEqual(try contents(), ["archive"])
		XCTAssertEqual(nextFreeDescriptor(), descriptor)
		let request = asked[0]
		XCTAssertEqual(request.method, "GET")
		XCTAssertEqual(request.headers.map { [$0.0, $0.1] }, [["Accept-Encoding", "identity"]])
		XCTAssertEqual(request.timeout, 20)
		XCTAssertEqual(request.idleTimeout, 1.5)
		XCTAssertFalse(request.direct)
	}

	func testARedirectIsFollowedFromWhereItWasGiven() throws {
		for status in [301, 302, 303, 307, 308] {
			asked = []
			XCTAssertEqual(download([.redirect("../g?x=1", status: status), .redirect("https://localhost/h"), .file(body)]),
				"complete", "\(status)")
			XCTAssertEqual(asked.map(\.url.absoluteString),
				["https://a.example/dir/f", "https://a.example/g?x=1", "https://localhost/h"])
			XCTAssertEqual(asked.map(\.direct), [false, false, true])
			XCTAssertEqual(asked.map(\.idleTimeout), [20, 20, 20], "no idle limit of its own")
			try FileManager.default.removeItem(atPath: output)
		}
	}

	func testEachFailureHasItsWordAndLeavesNoFile() throws {
		let complete = Answer.end(), text = (UInt8(68), body)
		let cases: [(String, String, [Answer])] = [
			("http", "one redirect too many", [.redirect("/1"), .redirect("/2"), .redirect("/3"), .file(body)]),
			("http", "a redirect without protection", [.redirect("http://a.example/f"), .file(body)]),
			("http", "a redirect that is a success", [.redirect("/1", answered: 0), .file(body)]),
			("http", "a redirect to nowhere", [Answer(status: 1, frames: [Answer.headers(302), Answer.end("protocol")])]),
			("http", "a redirect ended by another cause",
				[Answer(status: 1, frames: [Answer.headers(302, [["location", "/1"]]), Answer.end("offline")]), .file(body)]),
			("http", "absent", [Answer(status: 1, frames: [Answer.headers(404), Answer.end("protocol")])]),
			("verify", "other bytes", [.file(Data("release archivE".utf8))]),
			("verify", "longer than its size", [.file(body + [0])]),
			("verify", "shorter than its size", [.file(body.dropLast())]),
			("offline", "no network", [Answer(status: 1, frames: [Answer.end("offline")])]),
			("connect", "cut after the file", [Answer(status: 1, frames: [Answer.headers(200), text, Answer.end("connect")])]),
			("protocol", "never ended", [Answer(status: 1, frames: [Answer.headers(200), text])]),
			("protocol", "a file before its headers", [Answer(frames: [text, complete])]),
			("verify", "ended with a failed status", [Answer(status: 1, frames: [Answer.headers(200), text, complete])]),
		]
		for (expected, name, answers) in cases {
			XCTAssertEqual(download(answers, size: Int64(body.count)), expected, name)
			XCTAssertEqual(try contents(), [], name)
		}
	}

	func testAnExistingFileOrAFolderNotOursStopsTheDownload() throws {
		try Data("mine".utf8).write(to: URL(fileURLWithPath: output))
		XCTAssertEqual(download([.file(body)]), "file_publish")
		XCTAssertEqual(try String(contentsOfFile: output, encoding: .utf8), "mine")
		XCTAssertEqual(try contents(), ["archive"])
		asked = []
		for path in [folder.path + "/absent/f", folder.path + "/..", folder.path + "/.", "/usr/f"] {
			XCTAssertEqual(download([.file(body)], output: path), "file_create", path)
		}
		XCTAssertEqual(chmod(folder.path, 0o770), 0)
		XCTAssertEqual(download([.file(body)]), "file_create", "a folder others may write")
		XCTAssertEqual(asked.count, 0)
	}

	func testATimeAlreadySpentAsksNothing() {
		XCTAssertEqual(download([.file(body)], started: ProcessInfo.processInfo.systemUptime - 21), "deadline")
		XCTAssertEqual(asked.count, 0)
	}

	func testACaptureSwappedDuringTheDownloadIsNeitherPublishedNorRemoved() throws {
		var answer = Answer.file(body)
		answer.then = {
			let name = try! FileManager.default.contentsOfDirectory(atPath: self.folder.path)[0]
			XCTAssertTrue(name.hasPrefix(".ergopti-bootstrap."))
			XCTAssertEqual(rename(self.folder.path + "/" + name, self.folder.path + "/moved"), 0)
			try! self.body.write(to: self.folder.appendingPathComponent(name))
		}
		XCTAssertEqual(download([answer]), "cleanup")
		XCTAssertEqual(try contents().count, 2)
		XCTAssertFalse(FileManager.default.fileExists(atPath: output))
	}

	func testADirectAttemptIsAnnouncedOnceAndItsOutcomeToo() throws {
		var first = Answer.redirect("/1"), second = Answer.file(body)
		(first.fallback, second.fallback) = ([.pacDownload], [.proxyLookup])
		var result = ""
		let started = "__ERGOPTI_PAC_DIRECT_FALLBACK_V1__:native_pac_download\nWARNING: The automatic network configuration "
			+ "could not be used (native_pac_download). Trying a direct connection.\n"
		XCTAssertEqual(try errors { result = download([first, second]) }, started
			+ "The direct connection worked after the automatic network configuration failed (native_pac_download).\n")
		XCTAssertEqual(result, "complete")
		try FileManager.default.removeItem(atPath: output)
		var failed = Answer(status: 1, frames: [Answer.end("connect")])
		failed.fallback = [.pacDownload]
		XCTAssertEqual(try errors { result = download([failed]) }, started
			+ "The automatic network configuration was unreachable (native_pac_download) and the direct connection failed (connect).\n")
		XCTAssertEqual(result, "connect")
		XCTAssertEqual(try errors { _ = download([.file(body)]) }, "", "an ordinary download is silent")
	}

	// MARK: - The role's process

	private func run(_ input: Data, milliseconds: String = "1000", policy: Data? = nil, reason: String = "complete")
		throws -> (Int32, String, [String]) {
		let reading = folder.path + "/in", writing = folder.appendingPathComponent("out")
		try input.write(to: URL(fileURLWithPath: reading))
		FileManager.default.createFile(atPath: writing.path, contents: nil)
		let descriptor = Darwin.open(reading, O_RDONLY), handle = try FileHandle(forWritingTo: writing)
		defer { Darwin.close(descriptor); try? handle.close() }
		var admitted: [String] = []
		let status = ManagedBootstrapDownload.run(arguments: ["launcher", ManagedBootstrapDownload.flag, milliseconds],
			input: descriptor, output: handle, policyBytes: { policy }, download: { request, policy, _ in
				admitted.append("\(request.url) \(policy.maximumRedirects)")
				return reason
			})
		return (status, try String(contentsOf: writing, encoding: .utf8), admitted)
	}

	func testTheRoleRunsOneAdmittedRequestAndAnswersOneLine() throws {
		let input = try JSONSerialization.data(withJSONObject: ["version": 1, "url": "https://a.example/f",
			"sha256": String(repeating: "0", count: 64), "output": "/o/f", "timeout_ms": 1000])
		var shared = URL(fileURLWithPath: #filePath)
		for _ in 0..<5 { shared.deleteLastPathComponent() }
		let policy = try Data(contentsOf: shared.appendingPathComponent("_shared/core/network/data/proxy_policy.json"))
		let answer = { (line: String) in
			try JSONSerialization.jsonObject(with: Data(line.utf8)) as? NSDictionary
		}
		for (reason, status) in [("complete", 0), ("deadline", 75), ("offline", 74)] as [(String, Int32)] {
			let result = try run(input, policy: policy, reason: reason)
			XCTAssertEqual(result.0, status)
			XCTAssertEqual(try answer(result.1), ["version": 1, "success": reason == "complete", "reason": reason])
			XCTAssertTrue(result.1.hasSuffix("}\n"))
			XCTAssertEqual(result.2.count, 1)
		}
		let unread = try run(input, policy: Data("{}".utf8))
		XCTAssertEqual(unread.0, 74)
		XCTAssertEqual(try answer(unread.1), ["version": 1, "success": false, "reason": "unavailable"])
		XCTAssertEqual(try run(input).2, [], "no policy, no download")
		for milliseconds in ["999", "0", "-1", "x", "\(Int(Int32.max) + 1)"] {
			let refused = try run(input, milliseconds: milliseconds, policy: policy)
			XCTAssertEqual(refused.0, 64, milliseconds)
			XCTAssertEqual(refused.2, [])
		}
		XCTAssertEqual(try run(Data("{}".utf8), policy: policy).0, 64)
		let largest = try run(Data(repeating: 32, count: 65_536 - input.count) + input, policy: policy)
		XCTAssertEqual(largest.2.count, 1)
		let larger = try run(Data(repeating: 32, count: 65_537 - input.count) + input, policy: policy)
		XCTAssertEqual(try answer(larger.1), ["version": 1, "success": false, "reason": "protocol"])
	}
}
