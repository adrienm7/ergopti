// apps/ergoptia/src/ios/tests/unit/KeylayoutPartsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The parts of a .keylayout file that the files of the library do not have, but those of other makers do.
final class KeylayoutPartsTests: XCTestCase {
	/// The numbers a Mac gives to the keys of the letters, in the order of the alphabet.
	private static let numbers = [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6]
	private static let selects = "<keyMapSelect mapIndex='0'><modifier keys=''/></keyMapSelect>"

	/// A file whose keys write the alphabet, but for the parts given.
	private func file(
		first: String = "<key code='0' output='a'/>", selects: String = KeylayoutPartsTests.selects, maps: String = "", map: String = "",
		actions: String = "", name: String = "name='Essai'", set: String = "id='s'", mapSet: String = "mapSet='s'", encoding: String = "UTF-8"
	) -> String {
		let others = zip("abcdefghijklmnopqrstuvwxyz", KeylayoutPartsTests.numbers).dropFirst()
			.map { "<key code='\($0.1)' output='\($0.0)'/>" }.joined()
		return """
			<?xml version="1.1" encoding="\(encoding)"?>
			<!DOCTYPE keyboard SYSTEM "file://localhost/System/Library/DTDs/KeyboardLayout.dtd">
			<keyboard \(name)><layouts><layout first='0' last='0' modifiers='m' \(mapSet)/></layouts>
			<modifierMap id='m' defaultIndex='0'>\(selects)</modifierMap>
			<keyMapSet \(set)><keyMap index='0' \(map)>\(first)\(others)</keyMap>\(maps)</keyMapSet>\(actions)</keyboard>
			"""
	}

	private func read(_ text: String) throws -> Layout { try layout(Data(text.utf8)) }

	private func layout(_ file: Data) throws -> Layout { try Layout(id: "x", json: LayoutFile.read(file).json) }

	private func assertRefused(_ file: Data, _ message: String, line: UInt = #line) {
		XCTAssertThrowsError(try LayoutFile.read(file), line: line) { XCTAssertEqual("\($0)", message, line: line) }
	}

	func testAFileSaysItsName() throws {
		let read = try LayoutFile.read(Data(file().utf8))
		XCTAssertEqual(read.id, "own-essai")
		let written = try XCTUnwrap(JSONSerialization.jsonObject(with: read.json) as? [String: Any])
		XCTAssertEqual(written["source"] as? String, "Importée")
		XCTAssertEqual(written["language"] as? String, "")
		XCTAssertEqual(try self.read(file(name: "name=''")).name, "Sans nom")
	}

	/// Old Macs wrote two bytes for each sign, in the order of their processor.
	func testAFileOfTwoBytesASignIsRead() throws {
		let text = file(first: "<key code='0' output='é'/>", encoding: "UTF-16")
		for (mark, encoding) in [([0xFF, 0xFE], String.Encoding.utf16LittleEndian), ([0xFE, 0xFF], .utf16BigEndian)] as [([UInt8], String.Encoding)] {
			let layout = try layout(Data(mark) + XCTUnwrap(text.data(using: encoding)))
			XCTAssertEqual(layout.value("KeyA", []), "é")
			XCTAssertEqual(layout.value("KeyZ", []), "z")
		}
	}

	func testBytesThatAreNoTextAreRefused() { assertRefused(Data([0x3C, 0xFF, 0x80, 0x3E]), "fichier illisible") }

	/// A key that is not in its map is that of the map it is made from, however long the way, but not without end.
	func testAMapTakesTheKeysOfAnother() throws {
		let selects = KeylayoutPartsTests.selects + "<keyMapSelect mapIndex='1'><modifier keys='anyShift'/></keyMapSelect>"
		let upper = "<keyMap index='1' baseMapSet='s' baseIndex='0'><key code='0' output='A'/></keyMap>"
		let layout = try read(file(selects: selects, maps: upper))
		XCTAssertEqual(layout.value("KeyA", .shift), "A")
		XCTAssertEqual(layout.value("KeyB", .shift), "b", "from the first map")
		let loop = "<keyMap index='1' baseMapSet='s' baseIndex='1'><key code='0' output='A'/></keyMap>"
		XCTAssertEqual(try read(file(selects: selects, maps: loop)).rows["KeyB"], ["b", nil, "b", "b"], "it leads to itself")
		let nowhere = "<keyMap index='1' baseMapSet='z' baseIndex='1'><key code='0' output='A'/></keyMap>"
		XCTAssertEqual(try read(file(selects: selects, maps: nowhere)).rows["KeyB"], ["b", nil, "b", "b"])
		let wrong = "<keyMap index='1' baseMapSet='s'><key code='0' output='A'/></keyMap>"
		assertRefused(Data(file(selects: selects, maps: wrong).utf8), "nombre attendu : baseIndex")
	}

	/// « anyOption? » is either, « command » is another shortcut.
	func testTheModifiersChooseTheMap() throws {
		let selects = """
			<keyMapSelect mapIndex='1'><modifier keys='command'/><modifier keys='anyOption'/></keyMapSelect>
			<keyMapSelect mapIndex='2'><modifier keys='anyShift caps? anyOption?'/></keyMapSelect>
			<keyMapSelect mapIndex='0'><modifier/></keyMapSelect>
			"""
		let maps = (1...2).map { "<keyMap index='\($0)'><key code='0' output='\($0)'/></keyMap>" }.joined()
		let layout = try read(file(selects: selects, maps: maps))
		XCTAssertEqual(layout.value("KeyA", []), "a")
		XCTAssertEqual(layout.value("KeyA", .altgr), "1")
		XCTAssertEqual(layout.value("KeyA", .shift), "2")
		XCTAssertEqual(layout.value("KeyA", [.shift, .altgr]), "2")
	}

	/// An action may stand in its key; one that writes nothing by itself is no sign.
	func testTheActionsOfTheKeys() throws {
		let inside = "<key code='0'><action><when state='none' output='à'/></action></key>"
		XCTAssertEqual(try read(file(first: inside)).value("KeyA", []), "à")
		XCTAssertNil(try read(file(first: "<key code='0'/>")).value("KeyA", []))
		XCTAssertNil(try read(file(first: "<key code='0' action='gone'/>")).value("KeyA", []))
		XCTAssertNil(try read(file(first: "<key code='0' output=''/>")).value("KeyA", []))
		let actions = "<actions><action id='late'><when state='^' output='â'/></action></actions>"
		XCTAssertNil(try read(file(first: "<key code='0' action='late'/>", actions: actions)).value("KeyA", []))
	}

	/// What a dead key writes alone is its end; one that the actions already give stays.
	func testTheEndOfADeadKey() throws {
		let actions = """
			<actions><action id='a'><when state='none' next='^'/><when state='´' output='á'/><when state='^' next='´'/><when state='x' output=''/></action>
			<action id='space'><when state='none' output=' '/><when state='´' output='&#x27;'/></action></actions>
			<terminators><when state='^' output='^'/><when state='´' output='´'/><when state='¨'/><when output='z'/><when state='ˇ' output='ˇ'/></terminators>
			"""
		let layout = try read(file(first: "<key code='0' action='a'/>", actions: actions))
		XCTAssertEqual(Layout.deadKey(layout.value("KeyA", [])), "^")
		XCTAssertEqual(layout.combined(" ", after: "^"), "^")
		XCTAssertEqual(layout.combined(" ", after: "´"), "'")
		XCTAssertEqual(layout.combined(" ", after: "ˇ"), "ˇ", "no action speaks of it")
	}

	/// A set without a name is that of a layout which names none.
	func testAFileWithoutNamesIsRead() throws { XCTAssertEqual(try read(file(set: "", mapSet: "")).value("KeyB", []), "b") }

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
