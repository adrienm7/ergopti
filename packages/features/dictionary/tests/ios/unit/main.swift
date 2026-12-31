// packages/features/dictionary/tests/ios/unit/main.swift

import ErgoptiDictionary
import Foundation

// Answers the shared cases (context.cases.json) with the Swift engine, line by
// line as ReplayContextCases.java does: « operation TAB arguments ». The check
// that starts both (test-word-context.cjs) compares their answers.
// ReplayContextCases <catalog folder> fr=french…

/// The likelihood from which a letter counts as expected.
let expectedShare: Float = 0.05
/// More words than this are « many »: their number changes with every dictionary.
let manyWords = 100_000

final class Replay {
	private let letters: Letters
	/// The rules of the keyboard, and those of the last « rules » line.
	private let shipped: Rules
	private var rules: Rules
	private var languages: [String: Vocabulary] = [:]
	/// The languages of a few words that stand in place of whole ones, until « forget-all ».
	private var few: [String: Vocabulary] = [:]
	private var keyboards: [String: KeyNeighbours] = [:]
	private var user: UserWords
	/// Whether the engines asked make the words agree, as the last « grammar » line said.
	private var grammar = true
	/// The coarse words of the engines asked, by language, as the last « coarse » line said.
	private var coarse: [String: Set<[UInt16]>] = [:]

	init(catalog: URL, sources: [String]) throws {
		func text(_ path: String) throws -> String {
			try String(contentsOf: catalog.appendingPathComponent(path), encoding: .utf8)
		}
		func bytes(_ path: String) throws -> [UInt8] {
			[UInt8](try Data(contentsOf: catalog.appendingPathComponent(path)))
		}
		letters = try Letters(text("common/charset.txt"))
		shipped = try Rules(text("languages/context.toml"))
		rules = shipped
		user = try UserWords(letters, rules)
		// A language has the words the desktop ships, or its own beside its words in context.
		let folder = catalog.appendingPathComponent("common/dictionaries").path
		let shipped = Set(try FileManager.default.contentsOfDirectory(atPath: folder).map { String($0.prefix { $0 != "." }) })
		for source in sources {
			let sides = source.split(separator: "=").map(String.init)
			let image = try VocabularyImage.build(
				dictionary: bytes(shipped.contains(sides[0]) ? "common/dictionaries/\(sides[0]).txt" : "languages/\(sides[1])/words.txt"),
				context: bytes("languages/\(sides[1])/context.txt"), letters: letters
			)
			languages[sides[0]] = try Vocabulary(WordFile(image))
		}
	}

	private static func units(_ text: String) -> [UInt16] { Array(text.utf16) }

	private static func numbers(_ text: some StringProtocol) -> [Float] { text.split(separator: ",").map { Float($0)! } }

	/// A character, or « U+002C » for one that parts the fields.
	private static func character(_ field: String) -> UInt16 {
		field.hasPrefix("U+") ? UInt16(field.dropFirst(2), radix: 16)! : field.utf16.first!
	}

	/// Reads « letter,left,top,width,height,shifted;… ».
	private static func keyboard(_ text: String) -> KeyNeighbours {
		KeyNeighbours(text.split(separator: ";").map { key in
			let fields = key.split(separator: ",").map(String.init)
			let n = fields[1...4].map { Float($0)! }
			let drawn = KeyNeighbours.Key(letter: character(fields[0]), left: n[0], top: n[1], width: n[2], height: n[3])
			return fields.count > 5 ? drawn.typing([character(fields[5])]) : drawn
		})
	}

	/// The touches of a question that wrote nothing, « at,x,y,erased;… ».
	private static func strays(_ f: [String]) -> [Stray] {
		guard f.count > 10 else { return [] }
		return f[10].split(separator: ";").map { stray in
			let part = stray.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
			return Stray(at: Int(part[0])!, x: Float(part[1])!, y: Float(part[2])!, erased: units(part[3]))
		}
	}

	/// The coarse words of each language, « fr=un,deux;en=one ».
	private static func coarse(_ text: String) -> [String: Set<[UInt16]>] {
		Dictionary(uniqueKeysWithValues: text.split(separator: ";").map { list in
			let part = list.split(separator: "=")
			return (String(part[0]), Set(part[1].split(separator: ",").map { units(String($0)) }))
		})
	}

	private func named(_ list: String) -> [Vocabulary] { list.split(separator: ",").map { language(String($0)) } }

	private func language(_ name: String) -> Vocabulary { few[name] ?? languages[name]! }

	/// A whole text that a line holds in one field: its line breaks and its tabs have signs of their own.
	private static func whole(_ field: String) -> String {
		String(field.map { $0 == "\u{1E}" ? "\n" : $0 == "\u{1F}" ? "\t" : $0 })
	}

	/// Takes a language of a few words, or says that its files are refused.
	private func few(_ f: [String]) -> String {
		do {
			let image = try VocabularyImage.build(
				dictionary: Array(Replay.whole(f[2]).utf8), context: Array(Replay.whole(f[3]).utf8), letters: letters)
			few[f[1]] = try Vocabulary(WordFile(image))
			return ""
		} catch { return "refused" }
	}

	/// Whether an engine takes the rules of a language.
	private func accepts(_ name: String) -> String {
		let made = try? WordEngine(
			letters: letters, rules: rules, languages: named(name), guards: named(name), neighbours: KeyNeighbours([]), user: user)
		return made == nil ? "refused" : "accepted"
	}

	private func ask(_ f: [String]) throws -> String {
		let engine = try WordEngine(
			letters: letters, rules: rules, languages: named(f[1]), guards: named(f[2]), neighbours: keyboards[f[3]]!,
			user: user
		)
		engine.grammar = grammar
		engine.setCoarse(coarse)
		let first = String(f[1].split(separator: ",")[0])
		let context = Context(before: f[5], signs: try rules.signs([first]), letters: letters)
		let strength = Strength(rawValue: f[4])!
		switch f[0] {
		case "correct", "mend", "join":
			let n = Replay.numbers(f[6])
			let touches = n.isEmpty ? nil : stride(from: 0, to: n.count, by: 2).map { WordEngine.Touch(x: n[$0], y: n[$0 + 1]) }
			let next = f.count > 8 && !f[8].isEmpty ? Replay.units(f[8]) : nil
			let beyond = f.count > 9 && !f[9].isEmpty ? Replay.units(f[9]) : nil
			let made: WordEngine.Correction?
			switch f[0] {
			case "join": made = engine.join(context, next: next, strength)
			case "mend": made = engine.mend(f[5], next: next, strength, touches: touches)
			default: made = engine.correct(context, next: next, beyond: beyond, strength, touches: touches, strays: Replay.strays(f))
			}
			return made.map { "\($0.kind.rawValue)|\($0.text)" } ?? ""
		case "alternatives":
			return engine.alternatives(context, count: Int(f[7])!).joined(separator: "|")
		case "language-of": return engine.language(of: context) ?? ""
		case "next-letters":
			let shares = engine.nextLetters(context).filter { $0.value >= expectedShare }
			let order = shares.keys.sorted { shares[$0] == shares[$1] ? $0 < $1 : shares[$0]! > shares[$1]! }
			return String(decoding: order, as: UTF16.self)
		default:
			return engine.suggest(context, strength, count: Int(f[7])).map(\.text).joined(separator: "|")
		}
	}

	/// The scores a walk through all the words gives to some of them; each word must be known and come once.
	private func visited(_ vocabulary: Vocabulary, _ asked: [String]) -> String {
		var found: [String: Int] = [:]
		vocabulary.each { text, score in
			precondition(vocabulary.knows(Replay.units(text)), "not a known word: \(text)")
			precondition(found.updateValue(score, forKey: text) == nil, "twice: \(text)")
		}
		let count = found.count > manyWords ? "many" : String(found.count)
		return ([count] + asked.map { "\($0) \(found[$0].map(String.init) ?? "null")" }).joined(separator: "|")
	}

	func answer(_ f: [String]) throws -> String {
		switch f[0] {
		case "keyboard": keyboards[f[1]] = Replay.keyboard(f[2])
		case "rules":
			rules = try Rules(Replay.whole(f[1]))
			user = try UserWords(letters, rules)
		case "vocabulary": return few(f)
		case "accepts": return accepts(f[1])
		case "saved":
			return user.save().split(separator: "\n").joined(separator: "|").replacingOccurrences(of: "\t", with: "\u{1F}")
		case "forget-all":
			rules = shipped
			few = [:]
			user = try UserWords(letters, rules)
			grammar = true
			coarse = [:]
		case "coarse": coarse = Replay.coarse(f[1])
		case "grammar":
			precondition(["on", "off"].contains(f[1]), "on or off: \(f[1])")
			grammar = f[1] == "on"
		case "learn":
			user.learn(Context(before: f[2], signs: try rules.signs([f[1]]), letters: letters), Replay.units(f[3]))
		case "keep": user.keep(Replay.units(f[1]))
		case "forget": user.forget(Replay.units(f[1]))
		case "reload":
			let saved = user.save()
			user = try UserWords(letters, rules)
			try user.load(saved)
		case "words": return user.all().joined(separator: "|")
		case "context":
			let read = Context(before: f[2], signs: try rules.signs([f[1]]), letters: letters)
			return [read.first, read.second, read.typed].map { String(decoding: $0, as: UTF16.self) }.joined(separator: "|")
		case "each": return visited(language(f[1]), f[2].split(separator: ",").map(String.init))
		case "min-times": user.setMinTimes(Int(f[1])!)
		case "suggest", "correct", "mend", "join", "next-letters", "alternatives", "language-of": return try ask(f)
		default: fatalError("unknown operation \(f[0])")
		}
		return ""
	}
}

let arguments = CommandLine.arguments
let replay = try Replay(catalog: URL(fileURLWithPath: arguments[1]), sources: Array(arguments.dropFirst(2)))
while let line = readLine() {
	print(try replay.answer(line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)))
}
