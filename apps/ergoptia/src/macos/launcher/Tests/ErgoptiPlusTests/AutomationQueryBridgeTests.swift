// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/AutomationQueryBridgeTests.swift

// ==============================================================================
// MODULE: Automation Query Bridge Tests
// DESCRIPTION:
// The process between the interface and the guardian of a Shortcuts question. A
// script plays the guardian: the list is given only after one order, by the
// very program that was started, in time and once everything has ended well.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class AutomationQueryBridgeTests: XCTestCase {
	private typealias Worker = OwnedAutomationQueryWorker
	private var folder: URL!
	private var system = OwnedAutomationQueryWorker.BridgeSystem()
	private var same = true, matches = true, files = 0
	private let data = "Q1 DATA " + Data("{\"nonce\":19,\"operation\":\"discover\",\"version\":1}".utf8).base64EncodedString()

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("bridge " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		// As the role does before its bridge.
		_ = Darwin.signal(SIGPIPE, SIG_IGN)
		files = openFileCount(); begin()
	}
	override func tearDownWithError() throws {
		XCTAssertEqual(openFileCount(), files, "every pipe is closed again")
		try FileManager.default.removeItem(at: folder)
	}
	private func begin() {
		system = .init(); same = true; matches = true
		system.image = { [unowned self] _ in ({ self.same }, { _ in self.matches }) }
	}
	private func text(_ name: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }

	/// Runs the bridge in this process, with a script as its guardian.
	/// - Parameters:
	///   - words: What the interface has already said when it starts.
	///   - hangsUp: Whether the interface leaves once it has said so.
	///   - reply: What the interface adds when it reads its first line.
	private func bridge(_ script: String, _ words: String = "ACTIVATE\n", hangsUp: Bool = false, reply: String? = nil) throws -> (said: [String], exit: Int32) {
		let program = folder.appendingPathComponent("guardian").path
		for name in ["heard", "arguments"] { unlink(folder.appendingPathComponent(name).path) }
		// The guardian's input never blocks, which a shell cannot read: the script waits for its words.
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\nperl -e 'use Fcntl; fcntl(STDIN, F_SETFL, 0) or die'\necho \"$@\" > arguments\n" + script + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		var feed: [Int32] = [-1, -1], ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&feed), 0); XCTAssertEqual(pipe(&ends), 0)
		for descriptor in feed + ends { XCTAssertEqual(fcntl(descriptor, F_SETFD, FD_CLOEXEC), 0) }
		fflush(stdout)
		let output = fcntl(STDOUT_FILENO, F_DUPFD_CLOEXEC, 10), input = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10)
		XCTAssertEqual(dup2(feed[0], STDIN_FILENO), STDIN_FILENO); XCTAssertEqual(dup2(ends[1], STDOUT_FILENO), STDOUT_FILENO)
		Darwin.close(feed[0]); Darwin.close(ends[1])
		XCTAssertEqual(words.withCString { Darwin.write(feed[1], $0, strlen($0)) }, words.utf8.count)
		if hangsUp { Darwin.close(feed[1]) }
		let done = DispatchSemaphore(value: 0)
		var said = Data()
		Thread.detachNewThread {
			var bytes = [UInt8](repeating: 0, count: 65_536), reply = reply
			while true {
				let count = Darwin.read(ends[0], &bytes, bytes.count)
				if count <= 0 { break }
				said.append(contentsOf: bytes.prefix(count))
				if let words = reply, said.contains(10) { _ = words.withCString { Darwin.write(feed[1], $0, strlen($0)) }; reply = nil }
			}
			done.signal()
		}
		let status = Worker.runBridge(arguments: [program, "--automation-query-worker", "discover", "19"], system)
		XCTAssertEqual(dup2(output, STDOUT_FILENO), STDOUT_FILENO); XCTAssertEqual(dup2(input, STDIN_FILENO), STDIN_FILENO)
		done.wait()
		for descriptor in [output, input, ends[0]] + (hangsUp ? [] : [feed[1]]) { Darwin.close(descriptor) }
		XCTAssertEqual(waitpid(-1, nil, WNOHANG), -1, "no child is left")
		return (String(decoding: said, as: UTF8.self).split(separator: "\n").map(String.init), status)
	}
	private var whole: String { "echo 'Q1 HELD'; read -r word; echo \"$word\" > heard; printf '\(data)\\nQ1 RETIRED 0\\n'" }
	private func assertSays(_ lines: [String], _ exit: Int32, _ script: String, _ words: String = "ACTIVATE\n", hangsUp: Bool = false, name: String = "",
							line: UInt = #line) throws {
		let (said, status) = try bridge(script, words, hangsUp: hangsUp)
		XCTAssertEqual(said, lines, "\(name) \(script)", line: line)
		XCTAssertEqual(status, exit, "\(name) \(script)", line: line)
	}

	func testTheListIsGivenOnceTheGuardianLeftWell() throws {
		try assertSays(["Q1 HELD", data, "Q1 RETIRED 0"], 0, whole)
		XCTAssertEqual(text("arguments"), "--automation-query-guardian discover 19\n")
		XCTAssertEqual(text("heard"), "ACTIVATE\n")
		try assertSays(["Q1 HELD", "Q1 PENDING 5", "Q1 RETIRED 137"], 0, "echo 'Q1 HELD'; read -r word; printf 'Q1 PENDING 5\\nQ1 RETIRED 137\\n'")
		try assertSays(["Q1 REFUSED 12"], 0, "echo 'Q1 REFUSED 12'")
		let (said, exit) = try bridge(whole, "", reply: "ACTIVATE\n")
		XCTAssertEqual(said, ["Q1 HELD", data, "Q1 RETIRED 0"], "an order given after the guardian is held")
		XCTAssertEqual(exit, 0)
	}

	func testWithoutExactlyOneOrderNothingIsListed() throws {
		let script = "echo 'Q1 HELD'; cat > heard; printf '\(data)\\nQ1 RETIRED 0\\n'"
		for words in ["activate\n", "CANCEL\n", "\n", "ACTIVATE\nACTIVATE\n", String(repeating: "A", count: 33)] {
			try assertSays(["Q1 HELD", "Q1 RETIRED 0"], 0, script, words)
			XCTAssertEqual(text("heard"), "", words)
		}
		try assertSays(["Q1 HELD", "Q1 RETIRED 0"], 0, script, "", hangsUp: true)
		XCTAssertEqual(text("heard"), "")
		try assertSays(["Q1 HELD", "Q1 RETIRED 0"], 0, script, "ACTIVATE\n", hangsUp: true, name: "it left before the answer")
		let (said, _) = try bridge("echo 'Q1 HELD'; read -r word; echo 'Q1 PENDING 0'; cat > heard; printf 'Q1 RETIRED 0\\n'", reply: "ACTIVATE\n")
		XCTAssertEqual(said, ["Q1 HELD", "Q1 PENDING 0", "Q1 RETIRED 0"], "a second order ends it")
		XCTAssertEqual(text("heard"), "")
	}

	func testAGuardianThatSaysAnythingElseIsNotBelieved() throws {
		for (script, said) in [
			("echo 'Q1 HELD'; read -r word; printf 'Q1 GONE\\nQ1 RETIRED 0\\n'", ["Q1 HELD"]), ("echo 'Q1 HELD'; read -r word; printf 'Q1 RETIRED 0\\nQ1'", ["Q1 HELD"]),
			("printf 'Q1 HELD\\nQ1 HELD\\nQ1 RETIRED 0\\n'", ["Q1 HELD"]), ("echo 'Q1 HELD'; printf '\\377\\nQ1 RETIRED 0\\n'", ["Q1 HELD"]),
			("printf 'Q1 HELD\\nQ1 RETIRED 0\\n'; head -c 90001 /dev/zero", ["Q1 HELD"]),
		] {
			try assertSays(said, 70, script)
		}
	}

	/// The query it held may still run: the bridge keeps its place rather than say it is over.
	func testAnEndThatIsNotProvenIsNeverSaid() throws {
		for (script, said) in [
			("exit 0", []), ("echo 'Q1 HELD'", ["Q1 HELD"]), ("echo 'Q1 HELD'; read -r word; printf 'Q1 RETIRED 0\\n'; exit 3", ["Q1 HELD"]),
			("printf 'Q1 REFUSED 1\\n'; kill -9 $$", []),
		] as [(String, [String])] {
			begin()
			var pauses = 0
			system.guardian.pause = { _ in pauses += 1; return pauses < 4 }
			try assertSays(said, 70, script)
			XCTAssertEqual(pauses, 4, script)
		}
	}

	func testAListOfAnotherProgramOrTooLateIsNotGiven() throws {
		let changes: [(String, () -> Void)] = [
			("changed while it was asked", { self.system.image = { [unowned self] _ in ({ self.same }, { _ in self.same = false; return true }) } }),
		]
		for (name, change) in changes {
			begin(); change()
			try assertSays(["Q1 HELD", "Q1 RETIRED 0"], 0, whole, name: name)
		}
		begin(); matches = false
		try assertSays(["Q1 REFUSED \(ESTALE)"], 0, whole, name: "another program was started")
		XCTAssertNil(text("arguments"))
		begin(); system.image = { _ in nil }
		try assertSays(["Q1 REFUSED \(ESTALE)"], 0, whole, name: "an image that cannot be proven")
		XCTAssertNil(text("arguments"))
	}

	func testTheTimeOfAQuestionIsBounded() throws {
		// The clock jumps once the guardian runs, then before it runs at all.
		var asked = 0
		system.now = { asked += 1; return asked <= 2 ? 100 : 119.9 }
		try assertSays(["Q1 HELD", data, "Q1 RETIRED 0"], 0, whole)
		asked = 0
		system.now = { asked += 1; return asked <= 2 ? 100 : 120 }
		try assertSays(["Q1 HELD", "Q1 RETIRED 0"], 0, "echo 'Q1 HELD'; cat > heard; echo 'Q1 RETIRED 0'")
		XCTAssertEqual(text("heard"), "")
		asked = 0
		system.now = { asked += 1; return asked == 1 ? 100 : 120 }
		try assertSays(["Q1 REFUSED \(ESTALE)"], 0, whole)
		XCTAssertNil(text("arguments"))
	}

	func testAProgramThatCannotStartIsRefused() throws {
		try Data("text".utf8).write(to: folder.appendingPathComponent("text"))
		for (name, reason) in [("absent", ESTALE), ("text", EACCES)] {
			var ends: [Int32] = [-1, -1]
			XCTAssertEqual(pipe(&ends), 0)
			fflush(stdout)
			let output = dup(STDOUT_FILENO)
			dup2(ends[1], STDOUT_FILENO)
			let status = Worker.runBridge(arguments: [folder.appendingPathComponent(name).path, "--automation-query-worker", "discover", "19"], system)
			dup2(output, STDOUT_FILENO)
			Darwin.close(ends[1]); Darwin.close(output)
			let said = FileHandle(fileDescriptor: ends[0], closeOnDealloc: true).readDataToEndOfFile()
			XCTAssertEqual(String(decoding: said, as: UTF8.self), "Q1 REFUSED \(reason)\n", name)
			XCTAssertEqual(status, 0, name)
		}
	}
}
