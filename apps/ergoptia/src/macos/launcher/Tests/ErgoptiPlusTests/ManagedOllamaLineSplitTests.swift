// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedOllamaLineSplitTests.swift

// ==============================================================================
// MODULE: Managed Ollama Line Split Tests
// DESCRIPTION:
// A line of the local model server's answer whose two ending bytes arrive in two
// reads: the limit bounds the line, never the first byte of its ending.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedOllamaLineSplitTests: XCTestCase {
	private var pair: [Int32] = [-1, -1]

	override func setUp() {
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
	}
	override func tearDown() {
		for descriptor in pair where descriptor >= 0 { Darwin.close(descriptor) }
	}

	/// A connection that has already read the first part; the second is still to come.
	private func connection(holding first: String, then second: String) -> ManagedOllamaConnection {
		let connection = ManagedOllamaConnection(pair[0], deadline: nil, idleMilliseconds: 2000,
			lastProgress: ProcessInfo.processInfo.systemUptime, parent: getppid(), cancellation: .init())
		connection.buffered = Data(first.utf8)
		XCTAssertEqual(second.withCString { Darwin.write(pair[1], $0, strlen($0)) }, second.utf8.count)
		return connection
	}

	func testTheEmptyLineAfterTheLastChunkMayArriveByteByByte() throws {
		XCTAssertEqual(try connection(holding: "\r", then: "\n").line(limit: 0), Data())
	}

	func testALineAsLongAsTheLimitMayHaveItsEndingSplit() throws {
		XCTAssertEqual(try connection(holding: "abc\r", then: "\n").line(limit: 3), Data("abc".utf8))
	}

	func testALineLongerThanTheLimitIsStillRefusedWithoutReadingOn() {
		for held in ["a", "abcd", "abcd\r"] {
			let limit = held == "a" ? 0 : 3
			XCTAssertThrowsError(try connection(holding: held, then: "\r\n").line(limit: limit), held) {
				XCTAssertEqual($0 as? ManagedOllamaFailure, .protocolError, held)
			}
		}
	}
}
