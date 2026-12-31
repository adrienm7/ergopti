// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OpenFilesCountTests.swift

// ==============================================================================
// MODULE: Open Files Count Tests
// DESCRIPTION:
// What the other tests count to say that an owner gave everything back: its files
// and pipes, and never the running program, which Security keeps open on a Mac
// while a code object lives.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OpenFilesCountTests: XCTestCase {
	func testAFileAndBothEndsOfAPipeAreCounted() throws {
		let before = openDescriptors()
		let file = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(Darwin.pipe(&ends), 0)
		defer { ([file] + ends).forEach { Darwin.close($0) } }
		XCTAssertTrue(openDescriptors().isSuperset(of: before.union([file] + ends)))
		XCTAssertFalse(isRunningProgram(file))
	}

	func testTheRunningProgramIsLeftToSecurity() throws {
		let program = Darwin.open(try XCTUnwrap(OwnedRuntimePublisherIdentity.Surroundings().executable()).path, O_RDONLY | O_CLOEXEC)
		XCTAssertGreaterThanOrEqual(program, 0)
		defer { Darwin.close(program) }
		XCTAssertTrue(isRunningProgram(program))
		XCTAssertFalse(openDescriptors().contains(program))
	}

	func testANumberThatIsClosedIsNoProgram() { XCTAssertFalse(isRunningProgram(-1)) }
}
