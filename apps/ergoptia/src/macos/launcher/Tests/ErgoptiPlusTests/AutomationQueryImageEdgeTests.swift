// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/AutomationQueryImageEdgeTests.swift

// ==============================================================================
// MODULE: Automation Query Image Edge Tests
// DESCRIPTION:
// Which file the bridge of a Shortcuts question accepts as its own program, the
// files it lets go of, and a few words at the limit of what it believes.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class AutomationQueryImageEdgeTests: XCTestCase {
	private typealias Worker = OwnedAutomationQueryWorker
	private let discover = ["launcher", "--automation-query-worker", "discover", "19"]

	/// Where the system says this program is.
	private func runningProgram() throws -> String {
		var code: SecCode?, file: SecStaticCode?, information: CFDictionary?
		XCTAssertEqual(SecCodeCopySelf([], &code), errSecSuccess)
		XCTAssertEqual(SecCodeCopyStaticCode(try XCTUnwrap(code), [], &file), errSecSuccess)
		XCTAssertEqual(SecCodeCopySigningInformation(try XCTUnwrap(file), [], &information), errSecSuccess)
		let fields = try XCTUnwrap(information as? [String: Any])
		return try XCTUnwrap(fields[kSecCodeInfoMainExecutable as String] as? URL).path
	}

	/// Only the file this program runs from is its own image, and no file stays open after.
	func testOnlyTheRunningProgramIsItsOwnImage() throws {
		// Not the first argument: on a Mac xctest hands over to another program of the same name.
		let own = try runningProgram()
		let system = Worker.BridgeSystem()
		func admits(_ path: String) -> Bool { system.image(path) != nil }
		let files = openFileCount()
		XCTAssertFalse(admits("/bin/ls"), "a program that is not the one running")
		XCTAssertFalse(admits("/absent"))
		XCTAssertEqual(openFileCount(), files, "a refused file is closed")
		var image = system.image(own)
		XCTAssertTrue(image != nil)
		XCTAssertEqual(image?.current(), true)
		image = nil
		XCTAssertEqual(openFileCount(), files, "the held file is closed with the image")
	}

	func testAFileNoNameLeadsToAnyMoreIsNoSource() throws {
		let folder = try OwnedRuntimeFixtureDirectory.create()
		defer { try? FileManager.default.removeItem(at: folder) }
		let file = folder.appendingPathComponent("file").path
		XCTAssertTrue(FileManager.default.createFile(atPath: file, contents: Data("x".utf8)))
		let descriptor = open(file, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(descriptor) }
		XCTAssertNotNil(Worker.SourceGeneration.descriptor(descriptor))
		// Descriptor zero is a descriptor like the others.
		let input = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10)
		XCTAssertEqual(dup2(descriptor, STDIN_FILENO), STDIN_FILENO)
		let first = Worker.SourceGeneration.descriptor(STDIN_FILENO)
		if input >= 0 { XCTAssertEqual(dup2(input, STDIN_FILENO), STDIN_FILENO); Darwin.close(input) } else { Darwin.close(STDIN_FILENO) }
		XCTAssertNotNil(first)
		XCTAssertEqual(unlink(file), 0)
		XCTAssertNil(Worker.SourceGeneration.descriptor(descriptor))
	}

	func testAReceiptOutOfBoundsIsNotTakenInTheTranscript() {
		for line in ["Q1 RETIRED 256", "Q1 PENDING -1", "Q1 RETIRED 01"] {
			var transcript = Worker.BridgeTranscript()
			XCTAssertFalse(transcript.accept(line, arguments: discover), line)
			XCTAssertNil(transcript.terminal, line)
		}
	}

	func testAnAnswerMayFillItsBoundExactly() throws {
		let head = "{\"version\":1,\"nonce\":19,\"operation\":\"discover\",\"rows\":\"", tail = "\"}"
		func packet(_ size: Int) -> Data { Data((head + String(repeating: "a", count: size - head.utf8.count - tail.utf8.count) + tail).utf8) }
		XCTAssertTrue(Worker.bridgePacketMatches(packet(65_536), arguments: discover))
		XCTAssertFalse(Worker.bridgePacketMatches(packet(65_537), arguments: discover))
	}

	/// A target that answers anything but "not running" is asked no further.
	func testTheFirstAnswerOfAStartedTargetEndsTheAsking() {
		var answers: [OSStatus] = [OSStatus(procNotFound), 0, -1743, -1743], asked = 0, clock = 0.0, pauses = 0
		let status = Worker.determinePermission(deadline: 3, now: { clock += 1; return clock },
			query: { asked += 1; return answers.removeFirst() }, launch: { true }, pause: { pauses += 1 })
		XCTAssertEqual(status, 0)
		XCTAssertEqual(asked, 2)
		XCTAssertEqual(pauses, 0)
	}
}
