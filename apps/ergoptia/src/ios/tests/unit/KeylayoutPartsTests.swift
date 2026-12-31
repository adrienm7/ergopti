// apps/ergoptia/src/ios/tests/unit/KeylayoutPartsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The parts of a .keylayout file that the files of the library do not have, but those of other makers do.
final class KeylayoutPartsTests: XCTestCase {
	/// The numbers a Mac gives to the keys of the letters, in the order of the alphabet.
	private static let numbers = [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6]

	private func file(_ first: String, _ encoding: String) -> String {
		let others = zip("abcdefghijklmnopqrstuvwxyz", KeylayoutPartsTests.numbers).dropFirst()
			.map { "<key code='\($0.1)' output='\($0.0)'/>" }.joined()
		return """
			<?xml version="1.1" encoding="\(encoding)"?>
			<keyboard name='Essai'><layouts><layout first='0' last='0' modifiers='m' mapSet='s'/></layouts>
			<modifierMap id='m' defaultIndex='0'/><keyMapSet id='s'><keyMap index='0'>\(first)\(others)</keyMap></keyMapSet></keyboard>
			"""
	}

	private func layout(_ file: Data) throws -> Layout { try Layout(id: "x", json: LayoutFile.read(file).json) }

	private func assertRefused(_ file: Data, _ message: String, line: UInt = #line) {
		XCTAssertThrowsError(try LayoutFile.read(file), line: line) { XCTAssertEqual("\($0)", message, line: line) }
	}

	func testAFileSaysItsName() throws {
		let read = try LayoutFile.read(Data(file("", "UTF-8").utf8))
		XCTAssertEqual(read.id, "own-essai")
		let written = try XCTUnwrap(JSONSerialization.jsonObject(with: read.json) as? [String: Any])
		XCTAssertEqual(written["source"] as? String, "Importée")
		XCTAssertEqual(written["language"] as? String, "")
	}

	/// Old Macs wrote two bytes for each sign, in the order of their processor.
	func testAFileOfTwoBytesASignIsRead() throws {
		let text = file("<key code='0' output='é'/>", "UTF-16")
		for (mark, encoding) in [([0xFF, 0xFE], String.Encoding.utf16LittleEndian), ([0xFE, 0xFF], .utf16BigEndian)] as [([UInt8], String.Encoding)] {
			let layout = try layout(Data(mark) + XCTUnwrap(text.data(using: encoding)))
			XCTAssertEqual(layout.value("KeyA", []), "é")
			XCTAssertEqual(layout.value("KeyZ", []), "z")
		}
	}

	func testBytesThatAreNoTextAreRefused() { assertRefused(Data([0x3C, 0xFF, 0x80, 0x3E]), "fichier illisible") }

	/// A letter that has no plain form is told by the sign at the end; a dash of print is no letter.
	func testTheNameOfAFileKeepsEveryLetter() {
		XCTAssertNotEqual(LayoutFile.id("Œuvre"), LayoutFile.id("uvre"))
		XCTAssertEqual(LayoutFile.id("Été – 2"), "own-ete-2")
	}

	func testALayoutWithFewKeysIsRefused() {
		assertRefused(Data(#"{"name":"a","rows":{"KeyA":["a",null,null,null]},"dead":{}}"#.utf8), "moins de 20 touches lues")
	}

	/// The levels a key says nothing of are empty.
	func testAKeyChangedWithFewLevels() throws {
		let layout = try Fixtures.layout("azerty").changed(["KeyB": ["ß"]])
		XCTAssertEqual(layout.rows["KeyB"], ["ß", nil, nil, nil])
	}
}
