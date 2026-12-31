// apps/ergoptia/src/ios/tests/unit/BoardTests.swift

import XCTest

@testable import KeyboardCore

final class BoardTests: XCTestCase {
	private static let wholeRow = "alt:1.3,shift:1.5,star:1.2,space:3,back:1.6,word:1.2,enter:1.4"
	private static let splitRow = "alt,shift,star,space:3,|,space:3,back,word,enter"
	private static let slack: Float = 0.01

	private func shapes() -> [Board.Shape] {
		var out: [Board.Shape] = []
		for gap in [Float(0), 3] {
			for hasDigits in [false, true] {
				for last in Board.LastColumn.allCases {
					for middle in Board.MiddleKey.allCases {
						var shape = Board.Shape()
						(shape.gap, shape.hasDigits, shape.last, shape.middle) = (gap, hasDigits, last, middle)
						shape.row = gap > 0 ? BoardTests.splitRow : BoardTests.wholeRow
						out.append(shape)
					}
				}
			}
		}
		return out
	}

	/// Why a board cannot be used, or nil.
	private func problem(_ board: Board) -> String? {
		let slack = BoardTests.slack
		for (i, a) in board.keys.enumerated() {
			if a.x < -slack || a.y < -slack || a.x + a.width > board.width + slack || a.y + a.height > board.height + slack {
				return "\(a) stands outside \(board.width) × \(board.height)"
			}
			for b in board.keys.dropFirst(i + 1)
			where a.x + a.width > b.x + slack && b.x + b.width > a.x + slack && a.y + a.height > b.y + slack
				&& b.y + b.height > a.y + slack
			{ return "\(a) covers \(b)" }
		}
		let kinds = Set(board.keys.map(\.kind))
		let missing = [KeyKind.space, .back, .enter, .star].filter { !kinds.contains($0) }
		return missing.isEmpty ? nil : "without \(missing)"
	}

	/// On a phone on its side, a row is too low for two arrows one above the other: they stand side by side there.
	func testTwoArrowsShareTheWidthWhereTheRowsAreLow() throws {
		func arrows(row: Double, width: Double = 860) throws -> (up: Key, down: Key, all: Float) {
			let model = try Fixtures.model(Field(), nil) {
				$0["split"] = .flag(true)
				$0["split_row"] = .text("left,updown:2,right,shift,star,space:2,|,space:3,back,word,enter")
			}
			model.setWide(true)
			model.setWidth(width, centerMargin: 0)
			model.setRow(row)
			return (
				try XCTUnwrap(model.board.keys.first { $0.kind == .up }), try XCTUnwrap(model.board.keys.first { $0.kind == .down }),
				model.board.width
			)
		}
		let (up, down, _) = try arrows(row: 54)
		XCTAssertEqual(up.x, down.x)
		XCTAssertEqual(down.y, up.y + up.height)
		let (left, right, all) = try arrows(row: 34)
		XCTAssertEqual(left.y, right.y)
		XCTAssertEqual(right.x, left.x + left.width, accuracy: 0.001)
		XCTAssertEqual(left.height, 2 * up.height)
		XCTAssertGreaterThanOrEqual(Double(left.width / all) * 860, 24)
		let (low, high, _) = try arrows(row: 34, width: 400)
		XCTAssertEqual(low.x, high.x, "too narrow to share the width")
	}

	/// Two arrows the user put on keys of their own stay where they are, however low the rows.
	func testArrowsThatStandApartStay() throws {
		let model = try Fixtures.model(Field(), nil) {
			$0["split"] = .flag(true)
			$0["split_row"] = .text("left,up:2,right,down:2,shift,star,space:2,|,space:3,back,word,enter")
		}
		model.setWide(true)
		model.setWidth(860, centerMargin: 0)
		// Those of the last row: between the hands, two others share a key.
		func places() -> [[Float]] { model.board.keys.filter { [.up, .down].contains($0.kind) && $0.y == 4 }.map { [$0.x, $0.y, $0.width, $0.height] } }
		model.setRow(54)
		let usual = places()
		XCTAssertEqual(usual.count, 2)
		model.setRow(20)
		XCTAssertEqual(places(), usual)
	}

	/// Every layout of the library, on every board and with every choice.
	func testEveryLayoutFitsEveryBoard() throws {
		let folder = Fixtures.resources.appendingPathComponent("layouts")
		let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
		let drawn = try JSONDecoder().decode([String: [String]].self, from: Data(Fixtures.text("boards.json").utf8))
			.mapValues { try $0.map(Board.Column.init) }
		let shapes = shapes()
		var wrong: [String] = []
		for id in files.map({ $0.replacingOccurrences(of: ".json", with: "") }).sorted() {
			let layout = try Fixtures.layout(id)
			// A layout with big keys comes with its own board, the only one it is ever shown on: BigKeysTests looks at it.
			if layout.big != nil { continue }
			let letters = layout.rows.keys.filter { $0 != "Space" && layout.isWanted($0) }
			let digits = Set(["Backquote", "Minus", "Equal"]).union((0...9).map { "Digit\($0)" })
			func check(_ board: Board, _ name: String, _ expected: [String]) {
				if let problem = problem(board) { wrong.append("\(id), \(name): \(problem)") }
				let lost = Set(expected).subtracting(board.keys.compactMap(\.code))
				if !lost.isEmpty { wrong.append("\(id), \(name): lost \(lost)") }
			}
			for shape in shapes {
				let board = Board.compact(layout, shape)
				let isWhole = shape.last != .hide && shape.middle != .hide
				check(board, "compact \(shape)", isWhole ? letters.filter { !digits.contains($0) } : [])
			}
			for shape in shapes where shape.middle == .right && (shape.last == .show || shape.last == .hide) {
				let expected = shape.last == .show ? letters : []
				for isAnsi in [false, true] { check(Board.full(layout, shape, isAnsi: isAnsi), "full \(isAnsi)", expected) }
				for (name, columns) in drawn { check(Board.columns(layout, columns, shape), name, expected) }
			}
		}
		XCTAssertGreaterThan(files.count, 700)
		XCTAssertEqual(wrong.count, 0, wrong.prefix(8).joined(separator: "\n"))
	}

	func testSpaceStandsInTheMiddleOfAnEvenRow() throws {
		var shape = Board.Shape()
		shape.row = "even,shift,star,space,back,word,delete,enter"
		let board = Board.compact(try Fixtures.layout("ergopti"), shape)
		let space = try XCTUnwrap(board.keys.first { $0.kind == .space })
		XCTAssertEqual(space.x + space.width / 2, board.width / 2, accuracy: BoardTests.slack)
	}

	func testARowMissingWhatTypingNeedsIsCompleted() throws {
		var shape = Board.Shape()
		shape.row = "voice,space"
		let kinds = Board.compact(try Fixtures.layout("azerty"), shape).keys.map(\.kind)
		for kind in [KeyKind.star, .enter, .page] { XCTAssertTrue(kinds.contains(kind), "\(kind)") }
	}

	func testTheSideColumnsStandBesideTheLettersOfEveryShape() throws {
		for id in ["ergopti", "azerty", "bepo", "qwerty"] {
			let layout = try Fixtures.layout(id)
			for column in ["keyboard", "layout=Backquote,cut,copy,paste", "undo,back,word,delete"] {
				for var shape in shapes() where shape.middle == .right {
					let bare = Board.compact(layout, shape).width
					(shape.before, shape.beyond) = (column, column)
					let board = Board.compact(layout, shape)
					XCTAssertNil(problem(board), "\(id) \(shape)")
					XCTAssertEqual(board.width, bare + 2, accuracy: BoardTests.slack)
				}
			}
		}
	}

	/// Before the 1 stands the key a computer has there, or the copied texts when it writes no new sign.
	func testTheKeyBeforeTheOneBringsASign() throws {
		let folder = Fixtures.resources.appendingPathComponent("layouts")
		var own = 0, kept = 0
		for file in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
			let layout = try Fixtures.layout(file.replacingOccurrences(of: ".json", with: ""))
			var shape = Board.Shape()
			(shape.before, shape.hasDigits) = ("layout=Backquote,cut,copy,paste", true)
			let board = Board.compact(layout, shape)
			let first = try XCTUnwrap(board.keys.first { $0.x < 0.5 && $0.y < 0.5 }, file)
			guard first.code == "Backquote" else {
				XCTAssertEqual(first.kind, .clips, file)
				kept += 1
				continue
			}
			own += 1
			let sign = layout.value("Backquote", [])
			XCTAssertEqual(board.keys.filter { $0.text == sign || $0.code.flatMap { layout.value($0, []) } == sign }.count, 1, file)
		}
		XCTAssertGreaterThan(own, 100)
		XCTAssertGreaterThan(kept, 0)
		var shape = Board.Shape()
		(shape.before, shape.hasDigits) = ("layout=Backquote,cut,copy,paste", false)
		let board = Board.compact(try Fixtures.layout("ergopti"), shape)
		XCTAssertFalse(board.keys.contains { $0.code == "Backquote" }, "it stands beside the digits alone")
	}

	func testTheNumberPadHoldsEveryDigit() {
		var pad = Board.Pad()
		pad.sign = ","
		XCTAssertEqual(Set(Board.numberPad(pad).keys.compactMap(\.text)), Set((0...9).map(String.init) + [","]))
	}

	/// The digits keep their place whatever stands beside them, and Apple's key to change the keyboard finds one.
	func testTheToolsStandBesideTheNumbers() {
		for sides in Board.PadSides.allCases {
			for sign in [nil, ","] as [String?] {
				for needsGlobe in [false, true] {
					var pad = Board.Pad()
					(pad.sides, pad.sign, pad.needsGlobe) = (sides, sign, needsGlobe)
					let board = Board.numberPad(pad)
					let kinds = board.keys.map(\.kind)
					XCTAssertEqual(kinds.contains(.globe), needsGlobe, "\(sides)")
					XCTAssertEqual(kinds.contains(.clips), sides != .none)
					XCTAssertTrue(Set(kinds).isSuperset(of: [.back, .enter]))
					XCTAssertEqual(board.width, sides == .none ? 5.5 : 6.5)
					let area = board.keys.reduce(0) { $0 + $1.width * $1.height }
					XCTAssertEqual(area, board.width * board.height, accuracy: 0.001, "no hole and no key over another")
					let back = board.keys.first { $0.kind == .back }
					XCTAssertEqual(back?.x == 0, sides == .right)
				}
			}
		}
	}
}
