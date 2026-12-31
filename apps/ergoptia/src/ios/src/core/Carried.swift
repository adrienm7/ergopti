// apps/ergoptia/src/ios/src/core/Carried.swift

import ErgoptiDictionary
import Foundation

/// The files the app carries, as the keyboard reads them. iOS shows its own keyboard when ours is late: what an opening
/// reads is measured on Linux too, by OpeningTests.
public struct Carried: Sendable {
	/// The languages it has words of.
	public static let languages = ["fr", "en"]

	public let folder: URL

	public init(folder: URL) { self.folder = folder }

	public func data(_ path: String) throws -> Data { try Data(contentsOf: folder.appendingPathComponent(path)) }

	public func text(_ path: String) throws -> String {
		try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
	}

	public func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: data("settings.json")) }

	public func boards() throws -> [String: [Board.Column]] {
		try JSONDecoder().decode([String: [String]].self, from: data("boards.json")).mapValues {
			try $0.map(Board.Column.init)
		}
	}

	/// - Parameters:
	///   - settings: Those that hold the keys the user changed in it.
	///   - own: A layout the user imported, as its file has it; nil for one of the library.
	public func layout(_ id: String, _ settings: Settings, own: Layout? = nil) throws -> Layout {
		try (own ?? Layout(id: id, json: data("layouts/\(id).json"))).changed(settings.ownKeys(id))
			.braille(settings.text("brailleCode")) { try data("braille/\($0).json") }
	}

	/// The signs that go around a selection.
	public func wraps() throws -> Wraps { try Wraps(json: data("wraps.json")) }

	/// The characters that decide of the space after a hotstring or a word of the bar.
	public func spaces() throws -> AutomaticSpace { try AutomaticSpace(json: data("magic_key_space.json")) }

	/// The rules of typing that both phones share.
	public func rules() throws -> TypingRules { try TypingRules(json: data("typing.json")) }

	/// The families of hotstrings, in the order that decides between equals.
	public func families() throws -> [SettingsCatalog.Family] {
		try JSONDecoder().decode([SettingsCatalog.Family].self, from: data("families.json"))
	}

	/// What is counted, over which days, and how it is told.
	public func statisticsRules() throws -> StatisticsRules { try StatisticsRules(json: data("statistics.json")) }

	/// How well each layout of the library types.
	public func scores() throws -> LayoutScores { try LayoutScores(tsv: text("scores.tsv")) }

	/// The names of the groups of emojis and those offered first.
	public func emojiTexts() throws -> Emojis.Texts { try Emojis.Texts(json: data("emoji.json")) }

	/// Gives the user's own hotstrings, then those of the families that are on.
	public func fill(_ hotstrings: Hotstrings, _ settings: Settings) throws {
		for own in settings.hotstrings {
			let isImmediate = own.trigger.hasSuffix(Hotstrings.magic)
			hotstrings.add(
				own.trigger, own.output, isImmediate ? [.wordStart, .immediate] : .wordStart, priority: Hotstrings.ownPriority)
		}
		for family in try families() where settings.isOn(family) {
			if family.id == Dates.family { hotstrings.dates = try Dates(json: data("dates.json")) } else {
				try hotstrings.add(lines: text("hotstrings/\(family.id).tsv"))
			}
		}
	}

	/// The words as nobody taught them anything yet.
	/// - Parameter phone: The languages of the phone, as iOS lists them.
	public func words(_ settings: Settings, phone: [String]) throws -> WordService {
		func file(_ name: String) throws -> WordFile { try WordFile(path: folder.appendingPathComponent("words/\(name)").path) }
		let offered = Carried.languages.filter { settings.flag("word_\($0)") }
		let drawn = settings.flag("glideWords") ? offered : []
		return try WordService(
			charset: text("words/charset.txt"), rules: text("words/context.toml"),
			images: Carried.languages.map { try file("\($0).words") }, trees: drawn.map { try file("\($0).tree") },
			offered: Set(offered), strength: settings.choice("wordsBold"), grammar: settings.flag("grammar"),
			learnedAfter: settings.number("learnTimes"), learned: "",
			manners: WordService.Manners(settings, languages: Carried.languages, phone: phone, text: text))
	}
}

/// What an opening of the keyboard leaves to the next one, as iOS keeps its process: made again only for another key.
public final class Kept<Key: Equatable, Value> {
	private var last: (key: Key, value: Value)?

	public init() {}

	public func value(for key: Key, _ make: () throws -> Value) rethrows -> Value {
		if let last, last.key == key { return last.value }
		let value = try make()
		last = (key, value)
		return value
	}
}
