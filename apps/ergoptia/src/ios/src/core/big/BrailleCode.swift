// apps/ergoptia/src/ios/src/core/big/BrailleCode.swift

import Foundation

/// What the cells of a braille code mean, as the shared files say it: letter by letter, or with the contractions of its
/// language. Both phones read the same files (BrailleCode.java).
public struct BrailleCode: Sendable {
	/// The dots of one cell, a bit for each.
	typealias Cell = UInt8

	/// Between the language of a code and what it is besides: « fr_contracted ».
	private static let more: Character = "_"
	private static let dots = "123456"

	fileprivate struct Sign: Decodable {
		let text, dots: String
	}

	fileprivate struct Base: Decodable {
		let letters, digits, pairs: [Sign]
		let opens: [Sign]?
		let capital, number, letter: String
	}

	fileprivate struct More: Decodable {
		struct Group: Decodable {
			let text, dots, left, right: String
		}

		struct Ending: Decodable {
			let dots, after, text: String
		}

		struct Apostrophe: Decodable {
			let elided: Bool?
			let after: [String]?
			let short: [Sign]?
		}

		let opens, words, closes: [Sign]
		let groups: [Group]
		let endings: [Ending]
		let prefixes: [String]
		let apostrophe: Apostrophe
		let plural: String?
		let emphasis: String?
		let spelledNames: Bool?
	}

	/// What must stand at the left of a group of letters.
	enum Left: String {
		case any, start, after
		/// At the start of the word, or after one of the prefixes that open it.
		case prefix
	}

	/// What must stand at its right.
	enum Right {
		case any, end, letter, vowel, consonant
		case one(of: String)

		init(_ name: String) {
			switch name {
			case "any": self = .any
			case "end": self = .end
			case "letter": self = .letter
			case "vowel": self = .vowel
			case "consonant": self = .consonant
			default: self = .one(of: name)
			}
		}
	}

	/// Letters that share cells, and what must stand around them.
	struct Group: Sendable {
		let text: String
		let cells: [Cell]
		let left: Left
		let right: [Right]
	}

	/// What may follow the sign of a word: `text` then takes the place of its end `after`.
	struct Ending: Sendable {
		let cells: [Cell]
		let after, text: String
	}

	/// What only the contracted codes have.
	struct Contractions: Sendable {
		let words: [[Cell]: String]
		let closes: [(cells: [Cell], text: String)]
		/// By their first cell. Of two that begin alike, the longer one comes first: it is meant.
		let groups: [Cell: [Group]]
		let endings: [Ending]
		let prefixes: Set<Cell>
		let plural: String
		let emphasis: Cell?
		/// Whether a capital opens a name, which nothing abbreviates.
		let spelledNames: Bool
		/// Whether the sign of a word loses its last letter before an apostrophe, and what a few signs mean there.
		let isElided: Bool
		let shorts: [[Cell]: String]
		/// What may follow the apostrophe of a word written by its sign, with what comes before it.
		let owns: [(before: String, after: String)]
	}

	let letters, digits, opens: [Cell: String]
	let pairs: [[Cell]: String]
	/// The cell that announces a capital, the one that announces digits, and the one that ends them.
	let capital, number, letter: Cell
	let contractions: Contractions?

	/// - Parameters:
	///   - id: The code the settings choose.
	///   - file: Gives a file of the codes by its name.
	init(_ id: String, file: (String) throws -> Data) throws {
		let decoder = JSONDecoder()
		let base = try decoder.decode(Base.self, from: file(id.split(separator: BrailleCode.more).first.map(String.init) ?? id))
		let more = id.contains(BrailleCode.more) ? try decoder.decode(More.self, from: file(id)) : nil
		letters = try BrailleCode.single(base.letters)
		digits = try BrailleCode.single(base.digits)
		let pairs = try BrailleCode.several(base.pairs)
		self.pairs = pairs
		opens = try BrailleCode.single(more?.opens ?? base.opens ?? [])
		(capital, number, letter) = try (BrailleCode.cell(base.capital), BrailleCode.cell(base.number), BrailleCode.cell(base.letter))
		contractions = try more.map { try Contractions($0, pairs: pairs) }
	}

	// ======= Cells =======

	/// The cell of these dots, in any order; nil when one is no dot.
	static func cell(of dots: String) -> Cell? {
		var cell: Cell = 0
		for dot in dots.utf8 {
			guard (UInt8(ascii: "1")...UInt8(ascii: "6")).contains(dot) else { return nil }
			cell |= 1 << (dot - UInt8(ascii: "1"))
		}
		return cell == 0 ? nil : cell
	}

	private static func cell(_ dots: String) throws -> Cell {
		guard let cell = cell(of: dots) else { throw KeyboardDataError("braille: « \(dots) » is no cell") }
		return cell
	}

	fileprivate static func cells(_ dots: String) throws -> [Cell] { try dots.split(separator: " ").map { try cell(String($0)) } }

	private static func single(_ signs: [Sign]) throws -> [Cell: String] {
		Dictionary(try signs.map { (try cell($0.dots), $0.text) }, uniquingKeysWith: { $1 })
	}

	fileprivate static func several(_ signs: [Sign]) throws -> [[Cell]: String] {
		Dictionary(try signs.map { (try cells($0.dots), $0.text) }, uniquingKeysWith: { $1 })
	}

	/// « 1 2 5 ».
	static func points(_ cell: Cell) -> String {
		dots.enumerated().filter { cell & (1 << $0.offset) != 0 }.map { String($0.element) }.joined(separator: " ")
	}

	/// « point 6, puis points 1 2 ».
	private static func said(_ cells: [Cell]) -> String {
		cells.map { ($0.nonzeroBitCount == 1 ? "point " : "points ") + points($0) }.joined(separator: ", puis ")
	}

	/// How each text is written, for who learns: the letters, the digits, the signs, then the words and the groups of letters,
	/// each in their order. Made when it is asked: a keyboard never shows it.
	var guide: [(text: String, how: String)] {
		func listed(_ signs: [(cells: [Cell], text: String)]) -> [(text: String, how: String)] {
			signs.sorted { ($0.text, $0.cells.count) < ($1.text, $1.cells.count) }.map { ($0.text, BrailleCode.said($0.cells)) }
		}
		let groups = contractions?.groups.values.joined().filter { pairs[$0.cells] != $0.text } ?? []
		return listed(letters.map { ([$0], $1) }) + listed(digits.map { ([number, $0], $1) }) + listed(pairs.map { ($0, $1) })
			+ listed((contractions?.words ?? [:]).map { ($0, $1) }) + listed(groups.map { ($0.cells, $0.text) })
	}

	/// Whether a longer sign begins with these cells.
	func begins(_ cells: [Cell]) -> Bool { pairs.keys.contains { $0.count > cells.count && $0.starts(with: cells) } }
}

extension BrailleCode.Contractions {
	fileprivate init(_ file: BrailleCode.More, pairs: [[BrailleCode.Cell]: String]) throws {
		words = try BrailleCode.several(file.words)
		closes = try file.closes.map { (try BrailleCode.cells($0.dots), $0.text) }
		endings = try file.endings.map { .init(cells: try BrailleCode.cells($0.dots), after: $0.after, text: $0.text) }
		prefixes = Set(try file.prefixes.flatMap(BrailleCode.cells))
		(plural, spelledNames) = (file.plural ?? "", file.spelledNames ?? false)
		emphasis = try file.emphasis.map(BrailleCode.cells)?.first
		isElided = file.apostrophe.elided ?? false
		shorts = try BrailleCode.several(file.apostrophe.short ?? [])
		owns = try (file.apostrophe.after ?? []).map { own in
			let parts = own.split(separator: "'", omittingEmptySubsequences: false).map(String.init)
			guard parts.count == 2 else { throw KeyboardDataError("braille: « \(own) » has no apostrophe") }
			return (parts[0], parts[1])
		}
		var all = try file.groups.map { group -> BrailleCode.Group in
			guard let left = BrailleCode.Left(rawValue: group.left) else { throw KeyboardDataError("braille: nothing is at the left « \(group.left) »") }
			let right = group.right.split(separator: " ").map { BrailleCode.Right(String($0)) }
			return .init(text: group.text, cells: try BrailleCode.cells(group.dots), left: left, right: right)
		}
		// « é » of the English code is a letter of several cells.
		all += pairs.filter { $0.value.allSatisfy(\.isLetter) }.map { .init(text: $0.value, cells: $0.key, left: .any, right: [.any]) }
		groups = Dictionary(grouping: all) { $0.cells[0] }.mapValues { groups in
			// The order of the file stands between two of one length, whatever the sort does with equals.
			groups.enumerated().sorted { ($1.element.cells.count, $0.offset) < ($0.element.cells.count, $1.offset) }.map(\.element)
		}
	}
}
