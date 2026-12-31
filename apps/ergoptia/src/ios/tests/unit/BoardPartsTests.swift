// apps/ergoptia/src/ios/tests/unit/BoardPartsTests.swift

import XCTest

@testable import KeyboardCore

/// The parts of a board that only some choices, layouts or drawings ask for.
final class BoardPartsTests: XCTestCase {
	private static let slack: Float = 0.01

	private func compact(_ layout: String, _ change: (inout Board.Shape) -> Void) throws -> Board {
		var shape = Board.Shape()
		shape.row = "shift,star,space:3,back,enter"
		change(&shape)
		return Board.compact(try Fixtures.layout(layout), shape)
	}

	/// Asserts that no key covers another one or goes out of the board.
	private func assertDrawn(_ board: Board, _ name: String = "", line: UInt = #line) {
		let slack = BoardPartsTests.slack
		for (i, a) in board.keys.enumerated() {
			XCTAssertTrue(a.x >= -slack && a.y >= -slack && a.x + a.width <= board.width + slack && a.y + a.height <= board.height + slack, "\(name): \(a)", line: line)
			for b in board.keys.dropFirst(i + 1) {
				let isOver = a.x + a.width > b.x + slack && b.x + b.width > a.x + slack && a.y + a.height > b.y + slack && b.y + b.height > a.y + slack
				XCTAssertFalse(isOver, "\(name): \(a) covers \(b)", line: line)
			}
		}
	}

	private func first(_ board: Board, _ kind: KeyKind) throws -> Key { try XCTUnwrap(board.keys.first { $0.kind == kind }, "\(kind)") }

	func testAKeyOfADrawingThatCannotBeReadIsAnError() throws {
		let key = try Board.Column("KeyA 1 2.5 3")
		XCTAssertEqual([key.x, key.y, key.row], [1, 2.5, 3])
		for text in ["", "KeyA 1 2", "KeyA x 2 3", "KeyA 1 x 3", "KeyA 1 2 x", "KeyA 1 2 3 4"] {
			XCTAssertThrowsError(try Board.Column(text), text) { XCTAssertEqual("\($0)", "boards: malformed key « \(text) »") }
		}
	}

	/// The page that changes the keys of a layout shows each of them once.
	func testTheKeysToChangeAreEachThereOnce() {
		let all = Board.rows.flatMap { $0 }
		XCTAssertEqual(all.count, Set(all).count)
		XCTAssertEqual(all.count, 49)
		XCTAssertEqual(Board.rows.last, ["Space"])
	}

	/// A drawing with a hand alone, or without a key this layout has, still gives a row of thumb keys.
	func testADrawingWithFewKeysIsStillAKeyboard() throws {
		let json = #"{"name":"x","rows":{"KeyT":["t",null,null,null]},"dead":{}}"#
		let layout = try Layout(id: "x", json: Data(json.utf8))
		var shape = Board.Shape()
		(shape.row, shape.hasDigits) = ("space,back", true)
		for columns in [["KeyT 4 0 1", "KeyY 6 0 1"], ["KeyT 0 0 1"], ["KeyT 4 0 1", "KeyY 6 0 1", "Tab 0 0 1", "Enter 9 0 1"]] {
			let board = Board.columns(layout, try columns.map(Board.Column.init), shape)
			assertDrawn(board, "\(columns)")
			XCTAssertEqual(board.keys.compactMap(\.code), ["KeyT"])
			XCTAssertEqual(board.keys.compactMap(\.text).count, 10, "the digits it has no key for")
		}
		XCTAssertEqual(Board.columns(layout, [], Board.Shape()).keys.compactMap(\.code), ["KeyT"], "a letter that is not drawn finds a place")
	}

	/// Beside the digits stands the next key of the layout, then the one after it where a column is free.
	func testTheKeysBesideTheDigits() throws {
		func beside(_ zero: String) throws -> [Key] {
			let board = try compact("bepo") { ($0.hasDigits, $0.zero, $0.last) = (true, zero, .show) }
			assertDrawn(board, zero)
			return board.keys.filter { $0.y < 0.5 && Int($0.text ?? "") == nil }.sorted { $0.x < $1.x }
		}
		XCTAssertEqual(try beside("layout=Minus").map(\.code), ["Minus", "Equal"])
		XCTAssertEqual(try beside("undo,redo").map(\.kind), [.undo, .redo])
		let own = try beside("text=a=b,redo")
		XCTAssertEqual(own.map(\.text), ["a", nil])
		XCTAssertEqual(own.map(\.label), ["b", nil])
		XCTAssertEqual(try beside("").count, 0)
	}

	func testTheDigitsGoDownOnlyWhenTheyAreThere() throws {
		var without = try compact("ergopti") { _ in }
		let before = without.keys.map(\.y)
		without.sinkDigits()
		XCTAssertEqual(without.keys.map(\.y), before)
		var with = try compact("ergopti") { $0.hasDigits = true }
		with.sinkDigits()
		assertDrawn(with)
		XCTAssertEqual(with.keys.first { $0.text == "5" }?.y, with.height - 1)
	}

	func testACalculatorHasItsHighestDigitsAtTheTop() {
		func top(_ isCalculator: Bool) -> [String] {
			var pad = Board.Pad()
			pad.isCalculator = isCalculator
			return Board.numberPad(pad).keys.filter { $0.y == 0 && $0.kind == .text }.sorted { $0.x < $1.x }.compactMap(\.text)
		}
		XCTAssertEqual(top(true), ["7", "8", "9"])
		XCTAssertEqual(top(false), ["1", "2", "3"])
	}

	/// Between the hands a free row keeps its height, a high one is higher, and those at the top give way on a low keyboard.
	func testTheRowsBetweenTheHands() throws {
		func center(_ text: String, hasDigits: Bool) throws -> Board {
			let board = try compact("ergopti") {
				($0.gap, $0.hasDigits, $0.center, $0.row) = (4, hasDigits, text, "shift,star,space:3,|,space:3,enter")
			}
			assertDrawn(board, text)
			return board
		}
		let high = try center("back:1.6*3", hasDigits: true)
		XCTAssertEqual(try first(high, .back).height, 3)
		XCTAssertEqual(try first(center("back:1.6*9", hasDigits: true), .back).height, 3, "no more")
		XCTAssertEqual(try first(center("back:1.6*x", hasDigits: true), .back).height, 1, "no height it can read")
		let low = try center("-/-/-/-/back:1.5", hasDigits: false)
		XCTAssertEqual(try first(low, .back).y, low.height - 1, accuracy: BoardPartsTests.slack, "beside the last row, as with the digits")
		let tall = try center("-/-/-/-/back:1.5", hasDigits: true)
		XCTAssertEqual(try first(tall, .back).y, tall.height - 1, accuracy: BoardPartsTests.slack)
	}

	/// AltGr is of no use to a layout that puts nothing there: its key leads to the signs, or is Tab once another one does.
	func testAKeyWithoutUseIsAnotherOne() throws {
		let json = #"{"name":"x","rows":{"KeyA":["a",null,null,null]},"dead":{}}"#
		let layout = try Layout(id: "x", json: Data(json.utf8))
		func kinds(_ row: String) -> [KeyKind] {
			var shape = Board.Shape()
			(shape.row, shape.hasDigits) = (row, true)
			return Board.compact(layout, shape).keys.map(\.kind).filter { $0 != .character && $0 != .text }
		}
		XCTAssertEqual(kinds("alt,star,space,back,enter"), [.page, .star, .space, .back, .enter])
		XCTAssertEqual(kinds("page,alt,star,space,back,enter"), [.page, .tab, .star, .space, .back, .enter])
		XCTAssertEqual(kinds("alt,alt,star,space,back,enter"), [.page, .tab, .star, .space, .back, .enter])
	}

	func testARowWithoutSpaceSharesItsWidth() throws {
		let board = try compact("ergopti") { ($0.row, $0.hasDigits) = ("even,star,back,enter,shift", true) }
		let widths = board.keys.filter { $0.y == board.height - 1 }.map(\.width)
		XCTAssertEqual(widths.count, 4)
		for width in widths { XCTAssertEqual(width, board.width / 4, accuracy: BoardPartsTests.slack) }
	}

	/// Columns that stand lower than others keep their step under the letters, and their digits are whole.
	func testTheDigitsOfSteppedColumnsGoDownWhole() throws {
		let columns = ["Digit4 0 0.25 0", "Digit5 1 0 0", "KeyT 1 1 1", "KeyY 2 1 1", "KeyA 0 1.25 2"]
		var shape = Board.Shape()
		(shape.row, shape.hasDigits) = ("shift,star,space:3,back,enter", true)
		var board = Board.columns(try Fixtures.layout("azerty"), try columns.map(Board.Column.init), shape)
		board.sinkDigits()
		assertDrawn(board)
		let digits = ["Digit4", "Digit5"].compactMap { code in board.keys.first { $0.code == code }?.y }
		XCTAssertEqual(digits.count, 2)
		XCTAssertEqual(digits[0], board.height - 1)
		XCTAssertEqual(digits[1], board.height - 1.25)
	}

	/// A big key that does something no key does is a fault of the data, not a key that does nothing.
	func testABigKeyThatDoesNothingKnownIsRefused() throws {
		func board(_ does: String) throws -> BigBoard {
			let key = #"{"does": "\#(does)", "x": 0, "y": 0, "w": 1, "h": 1}"#
			return try JSONDecoder().decode(BigBoard.self, from: Data(#"{"columns": 1, "rows": 1, "row": 54, "most": 104, "keys": [\#(key)]}"#.utf8))
		}
		XCTAssertNoThrow(try board("shift"))
		XCTAssertThrowsError(try board("fly")) { XCTAssertEqual("\($0)", "no key does « fly »") }
	}
}
