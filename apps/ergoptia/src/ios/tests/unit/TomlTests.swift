// apps/ergoptia/src/ios/tests/unit/TomlTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The settings file against the cases the computers and Android answer too.
final class TomlTests: XCTestCase {
	/// These replace a whole table by one value, which no setting of a phone does.
	private static let tables = Set([
		"empty-header-table-deleted-comments-kept", "header-table-descendants-and-interleaved-blocks-replaced-by-scalar",
		"header-table-without-parent-header-deleted"
	])

	private func vectors(_ name: String) throws -> [[String: Any]] {
		let data = try Data(contentsOf: Fixtures.corpus.appendingPathComponent("toml/\(name)"))
		let file = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
		return try XCTUnwrap(file["vectors"] as? [[String: Any]])
	}

	/// A value of the cases; JSON has flags and numbers of one kind once read, so the file is asked again.
	private enum Given: Decodable {
		/// A table is no value of a line: only the cases a computer refuses have one.
		case value(Toml.Value), table

		var given: Toml.Value? {
			if case .value(let value) = self { return value }
			return nil
		}

		private struct Number: Decodable {
			let digits: String
			private enum CodingKeys: String, CodingKey { case digits = "$number" }
		}

		init(from decoder: Decoder) throws {
			let box = try decoder.singleValueContainer()
			if let flag = try? box.decode(Bool.self) { self = .value(.flag(flag)) } else if let whole = try? box.decode(Int.self) {
				self = .value(.whole(whole))
			} else if let real = try? box.decode(Double.self) { self = .value(.real(real)) } else if let text = try? box.decode(String.self) {
				self = .value(.text(text))
			} else if let list = try? box.decode([Given].self) {
				self = .value(.list(list.compactMap(\.given)))
			} else {
				guard let number = try? box.decode(Number.self).digits else {
					self = .table
					return
				}
				self = .value(try Int(number).map(Toml.Value.whole) ?? .real(XCTUnwrap(Double(number))))
			}
		}
	}

	private struct Written: Decodable {
		struct Case: Decodable {
			let id, source: String
			let rows: [Row]
			let expect: Expected
		}
		struct Row: Decodable {
			let section, key: String
			let delete: Bool?
			let value: Given?
		}
		struct Expected: Decodable {
			let ok: Bool
			let content: String?
		}
		let vectors: [Case]
	}

	/// The writer of the computers and this one make the same bytes, but for the files a computer refuses whole.
	func testWritesAsTheComputersDo() throws {
		let data = try Data(contentsOf: Fixtures.corpus.appendingPathComponent("toml/batch_write_vectors.json"))
		var ran = 0
		for test in try JSONDecoder().decode(Written.self, from: data).vectors where !Self.tables.contains(test.id) {
			guard test.expect.ok, let content = test.expect.content else { continue }
			var toml = Toml(test.source)
			for row in test.rows {
				// A section with a sign no bare name takes, as Lua gives it, has no quotes: its dots alone cut it.
				let table = Toml("[\(row.section)]\nkey = 0\n").entries.first?.path.dropLast() ?? row.section.split(separator: ".").map(String.init)[...]
				var value: Toml.Value?
				if row.delete != true { value = row.value?.given }
				toml = toml.with(table + [row.key], value)
			}
			XCTAssertEqual(toml.text, content, test.id)
			ran += 1
		}
		XCTAssertGreaterThan(ran, 80)
	}

	/// A line that says nothing costs that line, whatever it opens.
	func testABrokenLineCostsItself() throws {
		for test in try vectors("broken_line_vectors.json") {
			let (id, text) = (test["id"] as? String ?? "", try XCTUnwrap(test["toml"] as? String))
			let toml = Toml(text)
			XCTAssertEqual(toml[["seen", "after"]], .whole(1), id)
			XCTAssertEqual(toml.broken.count, text.components(separatedBy: "junk").count - 1, id)
			let lines = text.components(separatedBy: "\n")
			for line in toml.broken { XCTAssertTrue(lines[line - 1].hasPrefix("junk"), id) }
		}
	}

	func testReadsTheIntegersOfTheComputers() throws {
		for test in try vectors("integer_range_vectors.json") {
			let toml = Toml(try XCTUnwrap(test["toml"] as? String))
			let id = test["id"] as? String ?? ""
			if let whole = test["integer"] as? String { XCTAssertEqual(toml[["n"]], Int(whole).map(Toml.Value.whole), id) }
			if let line = test["refused_line"] as? Int { XCTAssertEqual(toml.broken.first, line, id) }
		}
	}

	/// A table whose name is damaged takes its values with it: they would go to the table before.
	func testABrokenTableGivesNothingToItsNeighbor() {
		let toml = Toml("[a]\nx = 1\n[b\nx = 2\n[c]\nx = 3\n")
		XCTAssertEqual([toml[["a", "x"]], toml[["c", "x"]]], [.whole(1), .whole(3)])
		XCTAssertEqual(toml.broken, [3, 4])
	}

	/// Swift reads more numbers than a file may hold, and fewer signs than one may have.
	func testReadsTheNumbersOfAFile() {
		for (text, value) in [("1.5", 1.5), ("-0.5", -0.5), ("+2.0", 2), ("1e3", 1000), ("1E3", 1000), ("2.5e-1", 0.25)] {
			XCTAssertEqual(Toml("n = \(text)")[["n"]], .real(value), text)
		}
		for text in ["1.", ".5", "1e", "1e+", "1x3", "1e3x", "nan", "0x1p3", "01.5"] {
			let toml = Toml("n = \(text)")
			XCTAssertNil(toml[["n"]], text)
			XCTAssertEqual(toml.broken, [1], text)
		}
	}

	func testEveryTextComesBack() {
		for text in ["", "a\"b\\c", "\u{0}\u{1}\u{7F}\n\t", "é😀\u{2028}", "'''", "# = [x]"] {
			let toml = Toml("").with(["a b", "c"], .text(text)).with(["a b", "d"], .list([.text(text), .flag(true), .real(0.5)]))
			XCTAssertEqual(Toml(toml.text)[["a b", "c"]], .text(text))
			XCTAssertEqual(Toml(toml.text)[["a b", "d"]], .list([.text(text), .flag(true), .real(0.5)]))
			XCTAssertEqual(toml.broken, [])
		}
	}
}
