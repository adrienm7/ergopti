// Tests/ErgoptiPlusTests/KeyboardSourceProbeOutputTests.swift

// ==============================================================================
// MODULE: Keyboard Source Probe Output Tests
// DESCRIPTION:
// What the probe role writes on its real standard output, the status it ends
// with when that output is refused, and a key that leaves no dead state.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class KeyboardSourceProbeOutputTests: XCTestCase {
	private let arguments = ["launcher", kKeyboardSourceProbeFlag, "org.example.layout", "0"]
	private func receipt(_ invocation: KeyboardSourceProbeInvocation) -> KeyboardSourceProbeReceipt {
		KeyboardSourceProbeReceipt(version: 1, sourceID: invocation.sourceID, keyboardType: 40,
			levels: invocation.codes.map { KeyboardSourceProbeLevel(code: $0, text: "a", dead: false, direct: true) })
	}

	/// Runs the role with its real writer while standard output is this descriptor.
	private func run(standardOutput descriptor: Int32) -> Int32 {
		fflush(nil)
		let saved = dup(STDOUT_FILENO)
		XCTAssertGreaterThanOrEqual(saved, 0)
		dup2(descriptor, STDOUT_FILENO)
		let status = KeyboardSourceProbeWorker.run(arguments: arguments, probe: { self.receipt($0) })
		dup2(saved, STDOUT_FILENO)
		close(saved)
		return status
	}

	func testTheReceiptReachesStandardOutput() throws {
		let capture = Pipe()
		let status = run(standardOutput: capture.fileHandleForWriting.fileDescriptor)
		try capture.fileHandleForWriting.close()
		let written = try capture.fileHandleForReading.readToEnd() ?? Data()
		XCTAssertEqual(status, 0)
		XCTAssertEqual(try JSONDecoder().decode(KeyboardSourceProbeReceipt.self, from: written).sourceID, "org.example.layout")
	}

	func testARefusedOutputIsAnIOError() throws {
		let readOnly = open("/dev/null", O_RDONLY)
		XCTAssertGreaterThanOrEqual(readOnly, 0)
		defer { close(readOnly) }
		XCTAssertEqual(run(standardOutput: readOnly), 74)
	}

	func testAKeyThatLeavesNoDeadStateIsDirect() throws {
		var layout = UCKeyboardLayout()
		let level = try withUnsafePointer(to: &layout) {
			try directKeyboardLevel(layout: $0, code: 3, keyboardType: 40,
				translate: { _, _, _, _ in KeyboardKeyTranslation(units: [97], length: 1) })
		}
		XCTAssertEqual(level, KeyboardSourceProbeLevel(code: 3, text: "a", dead: false, direct: true))
	}
}
