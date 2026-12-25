// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPACTextTests.swift

// ==============================================================================
// MODULE: Managed PAC Text Tests
// DESCRIPTION:
// The bytes, addresses and sizes at the edge of what a proxy script may be: every
// malformed UTF-16 sequence, the exact limit of each encoding, the ports and
// credentials of its address, and the arguments bound to it.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPACTextTests: XCTestCase {
	private let limit = 1_048_576

	private func utf16(_ units: [UInt16], little: Bool) -> Data {
		Data(([0xFEFF] + units).flatMap { unit in
			let bytes = [UInt8(unit & 0xFF), UInt8(unit >> 8)]
			return little ? bytes : bytes.reversed()
		})
	}

	private func assertRefused(_ expected: ManagedPACSource.Refusal, _ name: String = "",
							   _ body: () throws -> Any) {
		XCTAssertThrowsError(try body(), name) { XCTAssertEqual($0 as? ManagedPACSource.Refusal, expected, name) }
	}

	func testBothUTF16OrdersReadEveryPlane() throws {
		let text = "Aé\u{D7FF}\u{E000}\u{FFFF}\u{10000}😀\u{10FFFF}"
		for little in [true, false] {
			XCTAssertEqual(try ManagedPACSource.decode(utf16(Array(text.utf16), little: little)), text)
		}
	}

	func testAnySurrogateWithoutItsPairIsRefused() {
		let malformed: [[UInt16]] = [
			[0xD800], [0xDBFF], [0xDC00], [0xDFFF], [0xD800, 0x41], [0xD800, 0xDBFF], [0xD800, 0xE000],
			[0xDC00, 0xD800], [0xD83D, 0xDE00, 0xDE00], [0x41, 0xDFFF, 0x42],
		]
		for units in malformed {
			for little in [true, false] {
				assertRefused(.decoding, "\(units)") { try ManagedPACSource.decode(self.utf16(units, little: little)) }
			}
		}
		assertRefused(.decoding, "half a unit") { try ManagedPACSource.decode(Data([255, 254, 65, 0, 66])) }
	}

	func testTheLimitCountsTheBytesReceivedAndTheTextRead() throws {
		let longest = Data(repeating: 65, count: limit)
		XCTAssertEqual(try ManagedPACSource.decode(longest).utf8.count, limit)
		assertRefused(.size, "one byte too many") { try ManagedPACSource.decode(longest + [65]) }
		assertRefused(.size, "the mark counts") { try ManagedPACSource.decode(Data([239, 187, 191]) + longest) }
		assertRefused(.size, "empty") { try ManagedPACSource.decode(Data()) }
		// Two bytes received become three of text.
		let units = limit / 3
		XCTAssertNoThrow(try ManagedPACSource.decode(utf16(Array(repeating: 0x20AC, count: units), little: true)))
		assertRefused(.size, "the text outgrows the limit") {
			try ManagedPACSource.decode(self.utf16(Array(repeating: 0x20AC, count: units + 1), little: true))
		}
	}

	func testAnAddressHasTheDefaultPortOfItsScheme() throws {
		let port = { (text: String) in try ManagedPACSource.Authority(XCTUnwrap(URL(string: text))).port }
		XCTAssertEqual(try port("http://pac.example/a"), 80)
		XCTAssertEqual(try port("https://pac.example/a"), 443)
		XCTAssertEqual(try port("http://pac.example:1/a"), 1)
		XCTAssertEqual(try port("http://pac.example:65535/a"), 65535)
	}

	func testAnAddressWithCredentialsNoHostOrNoRealPortIsRefused() throws {
		for text in ["http://user@pac.example/a", "http://:secret@pac.example/a", "http:///a", "http:a",
					 "http://pac.example:0/a", "http://pac.example:65536/a"] {
			guard let url = URL(string: text) else { continue }
			assertRefused(.location, text) { try ManagedPACSource.Authority(url) }
			assertRefused(.location, text) { try ManagedPACSource.bind("function FindProxyForURL(){}", url: url) }
		}
	}

	func testABoundScriptKeepsItsOwnTextThenItsRequest() throws {
		let url = try XCTUnwrap(URL(string: "http://pac.example/a?b=%22"))
		let bound = try ManagedPACSource.bind("SCRIPT", url: url)
		XCTAssertTrue(bound.hasPrefix("SCRIPT\n;(function(global){'use strict';"))
		XCTAssertTrue(bound.contains("typeof descriptor.value!=='function'){throw new Error('PAC function refused');}"
			+ "var original=descriptor.value;var args=["))
		XCTAssertTrue(bound.contains("\"pac.example\"];var bound=function(){FindProxyForURL=original;try{return original"))
		XCTAssertTrue(bound.hasSuffix("})(this);\n"))
	}

	func testABoundScriptMayFillTheLimitExactly() throws {
		let url = try XCTUnwrap(URL(string: "http://pac.example/a"))
		let added = try ManagedPACSource.bind("x", url: url).utf8.count - 1
		let largest = String(repeating: "x", count: limit - added)
		XCTAssertEqual(try ManagedPACSource.bind(largest, url: url).utf8.count, limit)
		assertRefused(.size) { try ManagedPACSource.bind(largest + "x", url: url) }
	}
}
