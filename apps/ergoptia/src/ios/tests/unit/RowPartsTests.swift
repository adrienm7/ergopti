// apps/ergoptia/src/ios/tests/unit/RowPartsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// Rows of keys written by hand or by another version: a part that cannot be read costs that part alone.
final class RowPartsTests: XCTestCase {
	func testAWidthThatIsNoNumberIsTheUsualOne() {
		XCTAssertEqual(RowKeys("space:x,back:2").items.map(\.width), [1, 2])
		XCTAssertEqual(ThumbRow("space:x,back:2").parts[0].map(\.width), [1, 2])
		XCTAssertEqual(RowKeys("space:0.1,back:40").items.map(\.width), [0.6, 9], "what a finger can press and a screen can hold")
	}

	/// Each of these stopped the keyboard at every opening, or gave a key no size at all.
	func testARowWrittenByHandStopsNothing() {
		for row in ["space,:,back", "space, ,back", "space, : ,back:", " space ,back:1:2", "space:nan,back:x"] {
			XCTAssertEqual(RowKeys(row).items.map(\.action), ["space", "back"], row)
			XCTAssertEqual(RowKeys(row).items.map(\.width), [1, 1], row)
			XCTAssertEqual(ThumbRow(row).parts[0].map(\.kind), [.space, .back], row)
			XCTAssertEqual(ThumbRow(row).parts[0].map(\.width), [1, 1], row)
		}
		XCTAssertEqual(ThumbRow("space:0,back:-3,enter:inf").parts[0].map(\.width), [0.6, 0.6, 9])
		XCTAssertEqual(RowKeys("").items, [])
		XCTAssertEqual(ThumbRow(" even , space, | ,back").parts.map(\.count), [1, 1])
		XCTAssertTrue(ThumbRow(" even ,space").isEven)
	}

	func testAKeyOfTheUserThatCannotBeReadIsNoKey() {
		let row = RowKeys("text=%zz=%zz:1,text=a+b=c:1,back:1")
		XCTAssertEqual(row.items.map(\.text), ["", "a b", ""])
		XCTAssertEqual(row.items.map(\.label), ["", "c", ""])
		XCTAssertEqual(row.row, "text=a%20b=c:1,back:1")
		XCTAssertEqual(ThumbRow("text=%zz=c,text==c,text,back").parts[0].map(\.kind), [.back])
	}

	func testTheKeysOfTheLayoutAndOfTheUserInARow() throws {
		let cells = ThumbRow("layout=Backquote:1.5,text=%C3%A9=E,text=a=,text=b").parts[0]
		XCTAssertEqual(cells.map(\.kind), [.character, .text, .text, .text])
		XCTAssertEqual(cells.map(\.code), ["Backquote", nil, nil, nil])
		XCTAssertEqual(cells[0].width, 1.5)
		XCTAssertEqual(cells.map(\.text), [nil, "é", "a", "b"])
		XCTAssertEqual(cells.map(\.label), [nil, "E", nil, nil], "an empty label is none")
	}

	func testAKeyIsChangedWhereItStands() {
		var row = RowKeys("text=a=:1,back:1")
		var item = row.items[0]
		(item.text, item.label, item.width) = ("bonjour", "bjr", 2)
		row.change(item)
		XCTAssertEqual(row.row, "text=bonjour=bjr:2,back:1")
		row.remove([0])
		row.change(item)
		XCTAssertEqual(row.row, "back:1", "a key that is gone does not come back")
	}

	/// The file of signs of the build: an empty list is a mistake, not « no sign ».
	func testAnEmptyListOfSignsIsRefused() throws {
		let json = try Fixtures.text("magic_key_space.json")
		var signs = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
		signs["quote"] = ""
		XCTAssertThrowsError(try AutomaticSpace(json: JSONSerialization.data(withJSONObject: signs)))
	}

	func testEachLookOfAnOfferSaysWhatItDraws() {
		typealias Key = BarChoices.TipKey
		XCTAssertEqual(Key.allCases.filter(\.isLight), [.lightPart, .lightKey, .light])
		XCTAssertEqual(Key.allCases.filter(\.isPart), [.part, .lightPart])
		XCTAssertEqual(Key.allCases.filter(\.isCap), [.key, .lightKey])
	}

	// ======= The fingers =======

	private func typed(_ text: String, _ fingers: inout Fingers) { for unit in text.utf16 { fingers.touch(unit, x: 1, y: 2) } }

	func testShiftTappedTwiceWasMeant() {
		var fingers = Fingers()
		fingers.slip(x: 0, y: 0)
		typed("bo", &fingers)
		XCTAssertEqual(fingers.fell(Array("bo".utf16)).strays.count, 0, "before the word it is a capital")
		fingers.slip(x: 0, y: 0)
		XCTAssertEqual(fingers.fell(Array("bo".utf16)).strays.count, 1)
		fingers.slip(x: 0, y: 0)
		typed("n", &fingers)
		XCTAssertEqual(fingers.fell(Array("bon".utf16)).strays.count, 0)
	}

	/// Letters without a space, as in an address, are no word: they do not gather for ever.
	func testAVeryLongWordIsForgotten() {
		var fingers = Fingers()
		let long = String(repeating: "a", count: 40)
		typed(long, &fingers)
		XCTAssertEqual(fingers.fell(Array(long.utf16)).touches?.count, 40)
		typed("b", &fingers)
		XCTAssertNil(fingers.fell(Array((long + "b").utf16)).touches)
		XCTAssertEqual(fingers.fell(Array("b".utf16)).touches?.count, 1)
	}
}
