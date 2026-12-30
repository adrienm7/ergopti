// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/AutomationQueryDialogueTests.swift

// ==============================================================================
// MODULE: Automation Query Dialogue Tests
// DESCRIPTION:
// The list of the user's Shortcuts goes through three processes. A script plays
// the one that asks macOS: its answer is passed on only once it has left by
// itself, quietly, within its bounds, and after exactly one order to start.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class AutomationQueryDialogueTests: XCTestCase {
	typealias Worker = OwnedAutomationQueryWorker
	private var folder: URL!
	private let identifier = "11111111-1111-1111-1111-111111111111"

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("query " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func text(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }
	/// The guardian, held, with this script as the process that asks macOS.
	private func guardian(_ script: String, _ request: [String] = ["discover", "19"]) throws -> LauncherRoleProcess {
		let program = path("role")
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\necho \"$@\" > arguments\n" + script + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		return try LauncherRoleProcess(["--automation-query-guardian"] + request, named: program)
	}
	/// Everything said by a guardian whose query was started.
	private func answers(_ script: String, _ request: [String] = ["discover", "19"], line: UInt = #line) throws -> [String] {
		let guardian = try guardian(script, request)
		defer { guardian.end() }
		XCTAssertEqual(guardian.next(), "Q1 HELD", line: line)
		XCTAssertNil(text("arguments"), "nothing runs before the order", line: line)
		guardian.say("ACTIVATE\n")
		let said = guardian.rest()
		XCTAssertEqual(guardian.exit(), 0, line: line)
		return said
	}

	func testAnAnswerIsPassedWholeOnceItsProcessLeftWell() throws {
		XCTAssertEqual(try answers("printf '{\"a\":1}'"), ["Q1 DATA " + Data("{\"a\":1}".utf8).base64EncodedString(), "Q1 RETIRED 0"])
		XCTAssertEqual(text("arguments"), "--automation-query-role discover 19\n")
		unlink(path("arguments"))
		XCTAssertEqual(try answers("printf x", ["revalidate", "20", identifier]).last, "Q1 RETIRED 0")
		XCTAssertEqual(text("arguments"), "--automation-query-role revalidate 20 \(identifier)\n")
		unlink(path("arguments"))
		let most = Data(repeating: 65, count: 65_536).base64EncodedString()
		XCTAssertEqual(try answers("head -c 65536 /dev/zero | tr '\\0' A"), ["Q1 DATA " + most, "Q1 RETIRED 0"])
	}

	func testAnAnswerThatIsNotGivenWellIsDropped() throws {
		let scripts: [(String, String)] = [
			("exit 0", "Q1 RETIRED 0"), ("printf x; exit 3", "Q1 RETIRED 3"), ("printf x; kill -9 $$", "Q1 RETIRED 137"),
		]
		for (script, end) in scripts {
			unlink(path("arguments"))
			XCTAssertEqual(try answers(script), [end], script)
		}
		for script in ["printf x; printf private >&2; sleep 60", "head -c 65537 /dev/zero | tr '\\0' A; sleep 60"] {
			unlink(path("arguments"))
			let said = try answers(script)
			// It may be gone before its end is awaited: the word for that wait is then not said.
			XCTAssertTrue([[], ["Q1 PENDING 0"]].contains(Array(said.dropLast())), "\(script): \(said)")
			XCTAssertEqual(said.last?.hasPrefix("Q1 RETIRED "), true, script)
			XCTAssertFalse(said.contains { $0.contains("private") })
		}
	}

	func testAnythingButOneOrderEndsTheHeldQuery() throws {
		for words in ["CANCEL\n", "ACTIVATE\nACTIVATE\n", "activate\n", "\n", String(repeating: "A", count: 33)] {
			unlink(path("ran"))
			unlink(path("arguments"))
			let guardian = try guardian("sleep 60; echo ran > ran; printf x")
			XCTAssertEqual(guardian.next(), "Q1 HELD")
			guardian.say(words)
			let said = guardian.rest()
			XCTAssertEqual(said.last?.hasPrefix("Q1 RETIRED "), true, words)
			XCTAssertNotEqual(said.last, "Q1 RETIRED 0", words)
			XCTAssertFalse(said.contains { $0.hasPrefix("Q1 DATA") }, words)
			XCTAssertLessThanOrEqual(said.count, 2, words)
			XCTAssertEqual(guardian.exit(), 0, words)
			XCTAssertNil(text("ran"))
			guardian.end()
		}
	}

	func testAHangUpEndsTheQueryButASignalDoesNot() throws {
		let gone = try guardian("sleep 60; printf x")
		XCTAssertEqual(gone.next(), "Q1 HELD")
		gone.say("ACTIVATE\n")
		LeaseGuardianFixture.until("it runs") { text("arguments") != nil }
		gone.hangUp()
		XCTAssertEqual(gone.rest().last?.hasPrefix("Q1 RETIRED "), true)
		XCTAssertEqual(gone.exit(), 0)
		gone.end()
		unlink(path("arguments"))
		let kept = try guardian("while [ ! -e go ]; do sleep 0.02; done; printf x")
		XCTAssertEqual(kept.next(), "Q1 HELD")
		for signal in [SIGTERM, SIGINT] { XCTAssertEqual(kill(kept.process, signal), 0) }
		kept.say("ACTIVATE\n")
		try Data().write(to: folder.appendingPathComponent("go"))
		XCTAssertEqual(kept.rest(), ["Q1 DATA eA==", "Q1 RETIRED 0"])
		kept.end()
	}

	func testAProgramThatCannotStartIsRefused() throws {
		let absent = try LauncherRoleProcess(["--automation-query-guardian", "discover", "19"], named: path("absent"))
		XCTAssertEqual(absent.rest(), ["Q1 REFUSED \(ESTALE)"])
		XCTAssertEqual(absent.exit(), 0)
		absent.end()
		try Data("text".utf8).write(to: folder.appendingPathComponent("text"))
		let text = try LauncherRoleProcess(["--automation-query-guardian", "discover", "19"], named: path("text"))
		XCTAssertEqual(text.rest(), ["Q1 REFUSED \(EACCES)"])
		text.end()
		for arguments in [["--automation-query-guardian"], ["--automation-query-role", "discover", "0"], ["--automation-query-worker", "erase", "1"]] {
			XCTAssertEqual(Worker.run(arguments: ["launcher"] + arguments), 64, "\(arguments)")
		}
		XCTAssertEqual(Worker.run(arguments: ["launcher", "--other", "discover", "19"]), 64)
	}

	// ===== The words =====

	func testARequestNamesOneQuestionAndOneNumber() {
		func valid(_ arguments: String...) -> Bool { Worker.validRequest(arguments: ["launcher", "--automation-query-worker"] + arguments) }
		for nonce in ["1", "9007199254740991"] { XCTAssertTrue(valid("discover", nonce), nonce) }
		XCTAssertTrue(valid("revalidate", "1", identifier))
		XCTAssertTrue(valid("permission-observation", "1"))
		for nonce in ["0", "-1", "9007199254740992", "01", "+1", "x", ""] { XCTAssertFalse(valid("discover", nonce), nonce) }
		XCTAssertFalse(valid("discover"))
		XCTAssertFalse(valid("discover", "1", identifier))
		XCTAssertFalse(valid("revalidate", "1"))
		XCTAssertFalse(valid("revalidate", "1", identifier, "x"))
		XCTAssertFalse(valid("revalidate", "1", "x"))
		XCTAssertFalse(valid("erase", "1"))
		XCTAssertFalse(Worker.validIdentifier(String(identifier.dropLast())))
		XCTAssertFalse(Worker.validIdentifier(String(repeating: "x", count: 36)))
		XCTAssertFalse(Worker.validIdentifier(identifier + "1"))
		for flag in ["--automation-query-worker", "--automation-query-role", "--automation-query-guardian"] {
			XCTAssertTrue(Worker.handles(arguments: ["launcher", flag]), flag)
			XCTAssertFalse(Worker.handles(arguments: [flag]), flag)
		}
		XCTAssertFalse(Worker.handles(arguments: ["launcher", "--other"]))
	}

	func testAReceiptHasOneExactText() {
		let most = Data(repeating: 1, count: 65_536).base64EncodedString()
		for line in ["Q1 HELD", "Q1 PENDING 0", "Q1 PENDING 300", "Q1 RETIRED 0", "Q1 RETIRED 255", "Q1 REFUSED 1", "Q1 REFUSED 300", "Q1 DATA eA==", "Q1 DATA " + most] {
			XCTAssertTrue(Worker.validBridgeReceipt(line), String(line.prefix(40)))
		}
		for line in ["", "HELD", "Q1", "Q1 HELD ", "Q2 RETIRED 0", "Q1  RETIRED 0", "Q1 RETIRED", "Q1 RETIRED 0 0", "Q1 RETIRED 256", "Q1 RETIRED x", "Q1 GONE 1",
					 "Q1 DATA eB==", "Q1 DATA " + Data(repeating: 1, count: 65_537).base64EncodedString()] {
			XCTAssertFalse(Worker.validBridgeReceipt(line), String(line.prefix(40)))
		}
	}

	func testTheFactsOfASetupAreRelationsNeverNumbersOfProcesses() {
		func fact(_ phase: String, _ code: Int32, _ change: (Int, String)? = nil) -> String {
			var fields = ["Q1", "SETUP", phase, "1", "0", "1", "0", String(code), "0", "7", "0", "1", "0", "1"]
			if let change { fields[change.0] = change.1 }
			return fields.joined(separator: " ")
		}
		let codes: [(String, [Int32], [Int32])] = [("getsid", [-1, 0, 1], [-2, 2]), ("setsid", [-1, 0, 1], [-2, 2]), ("getfl", [-1, 0, 32_770], [-2]), ("setfl", [-1, 0], [-2, 1])]
		for (phase, good, bad) in codes {
			for code in good { XCTAssertTrue(Worker.validBridgeReceipt(fact(phase, code)), "\(phase) \(code)") }
			for code in bad { XCTAssertFalse(Worker.validBridgeReceipt(fact(phase, code)), "\(phase) \(code)") }
		}
		for field in [3, 4, 5, 6, 10, 11, 12, 13] {
			XCTAssertFalse(Worker.validBridgeReceipt(fact("getsid", 0, (field, "2"))), "\(field)")
			XCTAssertFalse(Worker.validBridgeReceipt(fact("getsid", 0, (field, "01"))), "\(field)")
		}
		for field in [8, 9] { XCTAssertFalse(Worker.validBridgeReceipt(fact("getsid", 0, (field, "-1"))), "\(field)") }
		for (field, word) in [(0, "Q2"), (1, "HELD"), (2, "fork"), (7, "x")] { XCTAssertFalse(Worker.validBridgeReceipt(fact("getsid", 0, (field, word))), word) }
		XCTAssertFalse(Worker.validBridgeReceipt(fact("getsid", 0) + " 1"))
	}

	private let discover = ["launcher", "--automation-query-worker", "discover", "19"]
	private func accepted(_ lines: [String], _ arguments: [String]? = nil) -> [Bool] {
		var transcript = Worker.BridgeTranscript()
		return lines.map { transcript.accept($0, arguments: arguments ?? discover) }
	}
	private func data(_ packet: [String: Any]) throws -> String { "Q1 DATA " + (try JSONSerialization.data(withJSONObject: packet)).base64EncodedString() }

	func testTheSetupOfATestIsToldInItsOwnOrder() {
		let fixture = ["launcher", "--automation-query-worker", "fixture", "19"]
		let facts = ["getsid", "setsid", "getfl", "setfl"].reduce(into: [:]) { $0[$1] = "Q1 SETUP \($1) 1 0 1 0 0 0 0 1 0 1 0" }
		func told(_ phases: String...) -> Bool { accepted(phases.compactMap { facts[$0] }, fixture).allSatisfy { $0 } }
		XCTAssertTrue(told("getsid", "setsid", "getfl", "setfl"))
		XCTAssertTrue(told("getsid", "getfl", "setfl"))
		for wrong in [["setsid"], ["getfl"], ["setfl"], ["getsid", "getsid"], ["getsid", "setfl"], ["getsid", "setsid", "setfl"], ["getsid", "getfl", "getfl"]] {
			XCTAssertFalse(accepted(wrong.compactMap { facts[$0] }, fixture).allSatisfy { $0 }, "\(wrong)")
		}
		for name in ["fixture-overflow", "fixture-stderr", "fixture-wait"] {
			XCTAssertEqual(accepted([facts["getsid"] ?? ""], ["launcher", "--automation-query-worker", name, "19"]), [true], name)
		}
		XCTAssertEqual(accepted([facts["getsid"] ?? ""]), [false], "never for a real question")
		XCTAssertEqual(accepted(["Q1 HELD", facts["getsid"] ?? ""], fixture), [true, false])
		for line in ["Q1 HELD", "Q1 PENDING 0", "Q1 RETIRED 0"] {
			XCTAssertEqual(accepted([facts["getsid"] ?? "", line], fixture), [true, false], "a setup is told only before a refusal: \(line)")
		}
		XCTAssertEqual(accepted([facts["getsid"] ?? "", "Q1 REFUSED 1"], fixture), [true, true])
	}

	func testTheWordsOfAGuardianComeInOneOrder() throws {
		let answer = try data(["version": 1, "nonce": 19, "operation": "discover"])
		XCTAssertEqual(accepted(["Q1 HELD", answer, "Q1 RETIRED 0", "Q1 HELD"]), [true, true, true, false])
		XCTAssertEqual(accepted(["Q1 HELD", "Q1 PENDING 0", "Q1 RETIRED 9"]), [true, true, true])
		for wrong in [["Q1 HELD", "Q1 HELD"], ["Q1 PENDING 0", "Q1 HELD"], ["Q1 PENDING 0", "Q1 PENDING 0"], ["Q1 HELD", answer, "Q1 PENDING 0"],
					  ["Q1 HELD", answer, answer], [answer], ["Q1 HELD", answer, "Q1 RETIRED 9"], ["Q1 HELD", "Q1 REFUSED 1"], ["Q1 PENDING 0", "Q1 REFUSED 1"],
					  ["Q1 REFUSED 1", "Q1 RETIRED 0"], ["Q1 HELD", "Q1 GONE 1"]] {
			XCTAssertEqual(accepted(wrong).last, false, "\(wrong)")
			XCTAssertEqual(accepted(wrong).dropLast().allSatisfy { $0 }, true, "\(wrong)")
		}
		var lost = Worker.BridgeTranscript()
		for line in ["Q1 HELD", "Q1 PENDING 0", "Q1 RETIRED 0"] { XCTAssertTrue(lost.accept(line, arguments: discover)) }
		XCTAssertNil(lost.publishablePayload(guardianStatus: 0, cancelled: false, beforeDeadline: true))
	}

	func testAnAnswerIsForThisQuestionAndThisNumber() throws {
		func matches(_ change: [String: Any?] = [:], _ arguments: [String]? = nil) throws -> Bool {
			var packet: [String: Any] = ["version": 1, "nonce": 19, "operation": "discover"]
			for (key, value) in change { packet[key] = value }
			return Worker.bridgePacketMatches(try JSONSerialization.data(withJSONObject: packet), arguments: arguments ?? discover)
		}
		XCTAssertTrue(try matches())
		let wrong: [[String: Any?]] = [["version": 2], ["version": true], ["version": "1"], ["version": nil], ["nonce": 20], ["nonce": true], ["nonce": nil], ["nonce": 19.5],
			["operation": "revalidate"], ["operation": nil], ["operation": 1]]
		for change in wrong { XCTAssertFalse(try matches(change), "\(change)") }
		let one = ["launcher", "--automation-query-worker", "discover", "1"]
		XCTAssertFalse(try matches(["nonce": true], one), "true is no number")
		XCTAssertTrue(try matches(["nonce": 1], one))
		let again = ["launcher", "--automation-query-worker", "revalidate", "19", identifier]
		XCTAssertTrue(try matches(["operation": "revalidate"], again))
		XCTAssertFalse(try matches([:], again))
		XCTAssertFalse(try matches([:], ["launcher"]))
		XCTAssertFalse(Worker.bridgePacketMatches(Data("[]".utf8), arguments: discover))
		let long = try JSONSerialization.data(withJSONObject: ["version": 1, "nonce": 19, "operation": "discover", "rows": String(repeating: "a", count: 65_536)])
		XCTAssertFalse(Worker.bridgePacketMatches(long, arguments: discover))
	}

	func testAnObservationOfThePermissionIsNoPermission() throws {
		func packet(_ address: OSStatus, _ permission: OSStatus?, _ nonce: Int64 = 19) -> [String: Any]? {
			Worker.permissionObservationPacket(nonce: nonce, addressStatus: address, permissionStatus: permission)
		}
		XCTAssertEqual(packet(0, -1743)?["observation"] as? String, "native-returned")
		XCTAssertEqual(packet(0, -1743)?["osstatus"] as? OSStatus, -1743)
		XCTAssertEqual(packet(-50, nil)?["observation"] as? String, "address-refused")
		XCTAssertEqual(packet(-50, nil)?["osstatus"] as? OSStatus, -50)
		XCTAssertNotNil(packet(0, 0, 9_007_199_254_740_991))
		XCTAssertNotNil(packet(0, 0, 1))
		for (address, permission, nonce) in [(0, nil, 19), (-50, 0, 19), (0, 0, 0), (0, 0, 9_007_199_254_740_992)] as [(OSStatus, OSStatus?, Int64)] {
			XCTAssertNil(packet(address, permission, nonce))
		}
		let asked = ["launcher", "--automation-query-worker", "permission-observation", "19"]
		let refused = try XCTUnwrap(packet(-50, nil))
		XCTAssertTrue(Worker.bridgePacketMatches(try JSONSerialization.data(withJSONObject: refused), arguments: asked))
		var well = refused
		well["osstatus"] = 0
		XCTAssertFalse(Worker.bridgePacketMatches(try JSONSerialization.data(withJSONObject: well), arguments: asked), "a refusal without its reason")
	}

	func testASourceIsAPlainFileThatHoldsSomething() throws {
		typealias Source = Worker.SourceGeneration
		XCTAssertNil(Source.path(folder.path))
		XCTAssertNil(Source.path(path("absent")))
		XCTAssertNil(Source.descriptor(-1))
		try Data().write(to: folder.appendingPathComponent("empty"))
		XCTAssertNil(Source.path(path("empty")))
		try Data("x".utf8).write(to: folder.appendingPathComponent("file"))
		let first = try XCTUnwrap(Source.path(path("file")))
		XCTAssertEqual(first.fields.count, 9)
		XCTAssertEqual(symlink(path("file"), path("link")), 0)
		XCTAssertNil(Source.path(path("link")))
		XCTAssertEqual(chmod(path("file"), 0o600), 0)
		XCTAssertNotEqual(Source.path(path("file")), first)
	}
}
