// apps/ergoptia/src/ios/tests/unit/BoardCasesTests.swift

import XCTest

@testable import KeyboardCore

/// Where every key of a board stands, on every phone alike (boards.cases.json, which says how a case reads).
final class BoardCasesTests: XCTestCase {
	private struct Case: Decodable {
		let layout, shape: String
		let gap: Float?
		let digits, sunk: Bool?
		let row, last, middle, before, beyond, zero, center: String?
		let keys: [String]
	}
	private struct Cases: Decodable {
		let cases: [Case]
		let rows: [[String]]
	}

	private func cases() throws -> Cases {
		try JSONDecoder().decode(Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/boards.cases.json")))
	}

	private func board(_ one: Case, _ drawn: [String: [Board.Column]]) throws -> Board {
		let layout = try Fixtures.layout(one.layout)
		var shape = Board.Shape()
		(shape.gap, shape.hasDigits, shape.row) = (one.gap ?? 0, one.digits ?? false, one.row ?? "")
		(shape.before, shape.beyond, shape.zero) = (one.before ?? "", one.beyond ?? "", one.zero ?? "")
		shape.center = one.center ?? ""
		if let last = one.last { shape.last = try XCTUnwrap(Board.LastColumn(rawValue: last)) }
		if let middle = one.middle { shape.middle = try XCTUnwrap(Board.MiddleKey(rawValue: middle)) }
		var board = switch one.shape {
		case "compact": Board.compact(layout, shape)
		case "iso", "ansi": Board.full(layout, shape, isAnsi: one.shape == "ansi")
		default: Board.columns(layout, try XCTUnwrap(drawn[one.shape]), shape)
		}
		if one.sunk == true { board.sinkDigits() }
		return board
	}

	/// A thousandth of a key, a half always up: each language rounds a half its own way.
	private func number(_ value: Float) -> String {
		var text = String(format: "%.3f", (Double(value) * 1000 + 0.5).rounded(.down) / 1000)
		while text.hasSuffix("0") { text.removeLast() }
		return text.hasSuffix(".") ? String(text.dropLast()) : text
	}

	private func named(_ key: Key) -> String {
		let name = key.kind == .character ? key.code! : key.kind == .text ? "=\(key.text!)" : key.kind.rawValue
		let (width, height) = (number(key.width), number(key.height))
		let size = height == "1" ? (width == "1" ? "" : " \(width)") : " \(width) \(height)"
		return "\(name) \(number(key.x))\(size)"
	}

	/// The size of a board, then what stands at each height, from left to right.
	private func shown(_ board: Board) -> [String] {
		var rows = ["\(number(board.width)) x \(number(board.height))"]
		var height = ""
		for key in board.keys.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
			let y = number(key.y)
			if y == height { rows[rows.count - 1] += ", \(named(key))" } else { rows.append("\(y) | \(named(key))") }
			height = y
		}
		return rows
	}

	func testEveryBoard() throws {
		let drawn = try JSONDecoder().decode([String: [String]].self, from: Data(Fixtures.text("boards.json").utf8))
			.mapValues { try $0.map(Board.Column.init) }
		let cases = try cases().cases
		XCTAssertGreaterThan(cases.count, 100)
		for one in cases { XCTAssertEqual(try shown(board(one, drawn)), one.keys, "\(one)") }
	}

	func testEveryRow() throws {
		let rows = try cases().rows
		XCTAssertGreaterThan(rows.count, 9)
		for row in rows {
			let keys = ThumbRow(row[0]).parts.joined().map { cell in
				let text = cell.text.map { " « \($0) »" + (cell.label.map { " \($0)" } ?? "") } ?? ""
				return "\(cell.kind.rawValue) \(number(cell.width))\(text)"
			}
			XCTAssertEqual(keys.joined(separator: ", "), row[1], row[0])
		}
	}
}
