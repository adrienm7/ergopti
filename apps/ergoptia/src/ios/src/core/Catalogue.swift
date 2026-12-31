// apps/ergoptia/src/ios/src/core/Catalogue.swift

import Foundation

/// What the application says in one language, as the build packs it (phone-texts.cjs): how the language counts, then a
/// line for each text. A text is found by its number and decoded when it is shown, so opening the keyboard reads none of
/// them (Catalogue.java).
public struct Catalogue: Sendable {
	/// Between the forms of a counted text.
	private static let forms: Character = "\u{1f}"

	private let bytes: [UInt8]
	/// Where each line starts, and one past the end.
	private let starts: [Int]

	public init(_ data: Data) {
		let read = [UInt8](data)
		let ends = read.indices.filter { read[$0] == UInt8(ascii: "\n") }
		bytes = read
		starts = [0] + ends.map { $0 + 1 } + [read.count + 1]
	}

	/// The language of the application among those of the phone, in its order: the first one of the list when it has none.
	public static func language(_ languages: [String], phone: [String]) -> String {
		let known = languages.map { $0.split(separator: " ").map(String.init) }
		for tag in phone {
			let asked = tag.prefix { $0 != "-" && $0 != "_" }.lowercased()
			if let codes = known.first(where: { $0.contains(asked) }) { return codes[0] }
		}
		return known[0][0]
	}

	/// A text by its number.
	public func text(_ number: Int) -> String { line(number + 1) }

	/// The form of a counted text that a number takes.
	public func text(_ number: Int, count: Int) -> String {
		let rules = line(0).split(separator: ";", omittingEmptySubsequences: false)
		let form = rules.firstIndex { Self.holds($0, count) }!
		return String(text(number).split(separator: Self.forms)[form])
	}

	private func line(_ index: Int) -> String {
		String(decoding: bytes[starts[index]..<starts[index + 1] - 1], as: UTF8.self)
	}

	/// Whether every test of a form holds: « 10=2-4&100!12-14 ».
	private static func holds(_ tests: Substring, _ count: Int) -> Bool {
		tests.split(separator: "&").allSatisfy { test in
			let parts = test.split { "=!-".contains($0) }.map { Int($0)! }
			let left = parts[0] == 0 ? count : count % parts[0]
			return (parts[1]...parts[2]).contains(left) != test.contains("!")
		}
	}
}
