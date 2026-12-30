// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedBootstrapOutcomeTests.swift

// ==============================================================================
// MODULE: Managed Bootstrap Outcome Tests
// DESCRIPTION:
// What a download concludes from an answer that looks whole but is not, and
// what the role answers when its input cannot be read or never ends.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedBootstrapOutcomeTests: XCTestCase {
	private var folder: URL!
	private let body = Data("artifact".utf8)
	private var digest: String { SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined() }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
			.appendingPathComponent("bootstrap-outcome-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
			attributes: [.posixPermissions: 0o700])
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func contents() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path) }

	private func json(_ tag: UInt8, _ fields: [String: Any]) -> Data {
		ManagedHTTPFrame.encode(tag: tag, bytes: try! JSONSerialization.data(withJSONObject: fields))!
	}
	private func headers(_ status: Int = 200, _ headers: [[String]] = []) -> Data {
		json(72, ["version": 1, "status": status, "headers": headers])
	}
	private func end(success: Bool = true, reason: String = "complete") -> Data {
		json(67, ["version": 1, "success": success, "reason": reason])
	}
	private var file: [Data] { [headers(), ManagedHTTPFrame.encode(tag: 68, bytes: body)!] }

	private func download(_ frames: [Data], status: Int32 = 0, size: Int64? = nil, milliseconds: Int = 20_000,
						  then: @escaping () -> Void = {}) -> String {
		let request = ManagedBootstrapRequest(url: URL(string: "https://a.example/f")!, sha256: digest,
			output: folder.path + "/archive", timeoutMilliseconds: milliseconds, idleTimeoutMilliseconds: nil, size: size)
		let policy = ManagedBootstrapPolicy(maximumSelections: 8, maximumRedirects: 2)
		var asked = 0
		return ManagedBootstrapDownload.execute(request, policy: policy, environment: [:], settingsProvider: { nil }) { _, _, send in
			asked += 1
			guard asked == 1 else {
				(self.file + [self.end()]).forEach { _ = send($0) }
				return 0
			}
			frames.forEach { _ = send($0) }
			then()
			return status
		}
	}

	func testLessThanASecondIsStillTimeToDownload() throws {
		XCTAssertEqual(download(file + [end()], milliseconds: 900), "complete")
		XCTAssertEqual(try contents(), ["archive"])
	}

	func testAnAnswerThatDidNotSucceedIsNeverPublished() throws {
		XCTAssertEqual(download(file), "protocol", "no end at all")
		XCTAssertEqual(download(file + [end(success: false)]), "verify")
		XCTAssertEqual(download(file + [end()], size: Int64(body.count + 1)), "verify", "not the pinned size")
		XCTAssertEqual(try contents(), [])
	}

	func testARedirectWhoseSessionSucceededIsNotFollowed() throws {
		XCTAssertEqual(download([headers(302, [["Location", "/next"]]), end(reason: "protocol")], status: 1), "http")
		XCTAssertEqual(try contents(), [])
	}

	func testAWaitingFileRewrittenBeforePublicationIsNotPublished() throws {
		let result = download(file + [end()], then: {
			let name = (try? self.contents())?.first { $0.hasPrefix(".ergopti-bootstrap.") }
			let handle = FileHandle(forWritingAtPath: self.folder.path + "/" + (name ?? "absent"))
			handle?.write(Data("A".utf8))
			try? handle?.close()
		})
		XCTAssertEqual(result, "verify")
		XCTAssertEqual(try contents(), [])
	}

	// MARK: - The role's process

	func testTheRoleAnswersToItsOwnFlagAlone() {
		XCTAssertTrue(ManagedBootstrapDownload.handles(arguments: ["launcher", "--managed-bootstrap-download", "1"]))
		XCTAssertFalse(ManagedBootstrapDownload.handles(arguments: ["launcher", "--other"]))
		XCTAssertFalse(ManagedBootstrapDownload.handles(arguments: ["launcher"]))
	}

	private struct Answer: Equatable {
		let status: Int32
		let reason: String?
	}

	private func role(_ input: Int32, milliseconds: String, extra: [String] = [],
					  download: String = "complete") throws -> Answer {
		let path = folder.appendingPathComponent("answer")
		FileManager.default.createFile(atPath: path.path, contents: nil)
		let handle = try FileHandle(forWritingTo: path)
		defer { try? handle.close() }
		var shared = URL(fileURLWithPath: #filePath)
		for _ in 0..<5 { shared.deleteLastPathComponent() }
		let policy = try Data(contentsOf: shared.appendingPathComponent("_shared/core/network/data/proxy_policy.json"))
		let status = ManagedBootstrapDownload.run(
			arguments: ["launcher", ManagedBootstrapDownload.flag, milliseconds] + extra,
			input: input, output: handle, policyBytes: { policy }, download: { _, _, _ in download })
		let line = try? JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any]
		return Answer(status: status, reason: line?["reason"] as? String)
	}

	private func request(_ milliseconds: Int) throws -> Int32 {
		let path = folder.path + "/request"
		try JSONSerialization.data(withJSONObject: ["version": 1, "url": "https://a.example/f", "sha256": digest,
			"output": "/o/f", "timeout_ms": milliseconds] as [String: Any]).write(to: URL(fileURLWithPath: path))
		return Darwin.open(path, O_RDONLY)
	}

	func testTheLongestBudgetIsAdmittedAndNoLonger() throws {
		let longest = Int(Int32.max)
		let admitted = try request(longest)
		defer { Darwin.close(admitted) }
		XCTAssertEqual(try role(admitted, milliseconds: String(longest)), Answer(status: 0, reason: "complete"))
		// A folder cannot be read: a refused call never tries.
		let unreadable = Darwin.open(folder.path, O_RDONLY)
		defer { Darwin.close(unreadable) }
		XCTAssertEqual(try role(unreadable, milliseconds: String(longest + 1)), Answer(status: 64, reason: nil))
	}

	func testACallWithOneArgumentTooManyIsRefused() throws {
		let admitted = try request(1000)
		defer { Darwin.close(admitted) }
		XCTAssertEqual(try role(admitted, milliseconds: "1000", extra: ["x"]), Answer(status: 64, reason: nil))
	}

	func testAnInputThatCannotBeReadIsAProtocolFailure() throws {
		let unreadable = Darwin.open(folder.path, O_RDONLY)
		defer { Darwin.close(unreadable) }
		XCTAssertEqual(try role(unreadable, milliseconds: "1000"), Answer(status: 74, reason: "protocol"))
	}

	func testAnInputThatNeverEndsStopsAtTheDeadline() throws {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		defer { Darwin.close(ends[0]); Darwin.close(ends[1]) }
		let started = ProcessInfo.processInfo.systemUptime
		XCTAssertEqual(try role(ends[0], milliseconds: "200"), Answer(status: 75, reason: "deadline"))
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 10)
	}
}
