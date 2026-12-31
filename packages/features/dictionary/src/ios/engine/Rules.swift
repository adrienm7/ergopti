// packages/features/dictionary/src/ios/engine/Rules.swift

/// How much an aid does; the user's choice, beside its own switch.
public enum Strength: String, CaseIterable, Sendable {
	case quiet, normal, eager
}

/// The numbers of context.toml the engine decides with. The file has only
/// tables of whole numbers, lists of words and inline tables of strengths, so
/// this reads those and refuses a missing number instead of guessing one.
public final class Rules: Sendable {
	private let values: [String: String]

	/// - Parameter toml: The content of context.toml.
	public init(_ toml: String) throws {
		var values: [String: String] = [:]
		var table = ""
		for raw in toml.split(separator: "\n") {
			let line = Rules.trim(raw)
			if line.isEmpty || line.hasPrefix("#") { continue }
			if line.hasPrefix("[") {
				table = String(line.dropFirst().dropLast())
				continue
			}
			guard let equals = line.firstIndex(of: "=") else { throw WordDataError("context.toml: « \(line) »") }
			let key = "\(table).\(Rules.trim(line[..<equals]))"
			let value = Rules.trim(line[line.index(after: equals)...])
			guard value.hasPrefix("{") else {
				values[key] = String(value)
				continue
			}
			for pair in value.dropFirst().dropLast().split(separator: ",") {
				let sides = pair.split(separator: "=")
				guard sides.count == 2 else { throw WordDataError("context.toml: « \(line) »") }
				values["\(key).\(Rules.trim(sides[0]))"] = String(Rules.trim(sides[1]))
			}
		}
		self.values = values
	}

	private static func trim(_ text: Substring) -> Substring {
		var out = text
		while let first = out.first, first.isWhitespace { out.removeFirst() }
		while let last = out.last, last.isWhitespace { out.removeLast() }
		return out
	}

	private func text(_ key: String) throws -> String {
		guard let value = values[key] else { throw WordDataError("context.toml: \(key) is missing") }
		return value
	}

	/// A whole number, for instance « ranking.fallback_cost ».
	public func number(_ key: String) throws -> Int {
		guard let number = Int(try text(key)) else { throw WordDataError("context.toml: \(key) is no whole number") }
		return number
	}

	/// A whole number a language may leave out, nil then.
	func numberIfAny(_ key: String) throws -> Int? { values[key] == nil ? nil : try number(key) }

	/// The numbers the strengths stand for, for instance « correction.margin ».
	func strengths(_ key: String) throws -> [Strength: Int] {
		var out: [Strength: Int] = [:]
		for strength in Strength.allCases { out[strength] = try number("\(key).\(strength.rawValue)") }
		return out
	}

	/// The numbers a language has of its own for the strengths, or nil.
	func strengthsIfAny(_ key: String) throws -> [Strength: Int]? {
		values["\(key).\(Strength.quiet.rawValue)"] == nil ? nil : try strengths(key)
	}

	/// A list of words, for instance « languages.fr.stock_names ».
	public func list(_ key: String) throws -> [String] {
		try text(key).filter { !"[]\" ".contains($0) }.split(separator: ",").map(String.init)
	}

	/// A list of texts that may hold spaces, empty when a language leaves it out.
	public func texts(_ key: String) throws -> [String] {
		guard let list = values[key] else { return [] }
		return list.dropFirst().dropLast().split(separator: ",").map {
			String(Rules.trim($0).filter { $0 != "\"" })
		}.filter { !$0.isEmpty }
	}

	/// Texts of a list, each cut at its spaces: « ["o au", "f ph"] ».
	func sets(_ key: String) throws -> [[Units]] {
		try texts(key).map { $0.split(separator: " ").map { Units($0.utf16) } }
	}

	/// How some languages use an apostrophe and a dot.
	public func signs(_ languages: some Sequence<String>) throws -> Context.Signs {
		var elisions: [String] = []
		var shortened = try texts("sentence.shortened")
		for language in languages {
			elisions += try list("languages.\(language).elisions")
			shortened += try texts("languages.\(language).shortened")
		}
		return Context.Signs(elisions: Set(elisions.map { Units($0.utf16) }), shortened: Set(shortened.map { Units($0.utf16) }))
	}
}
