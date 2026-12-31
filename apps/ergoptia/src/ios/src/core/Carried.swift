// apps/ergoptia/src/ios/src/core/Carried.swift

import ErgoptiDictionary
import Foundation

/// The files the app carries, as the keyboard reads them. iOS shows its own keyboard when ours is late: what an opening
/// reads is measured on Linux too, by OpeningTests.
public struct Carried: Sendable {
	public let folder: URL
	/// Told of a file of the languages that could not be read, by what it is: the keyboard writes all the same.
	private let failed: @Sendable (String, Error) -> Void

	public init(folder: URL, failed: @escaping @Sendable (String, Error) -> Void = { _, _ in }) {
		(self.folder, self.failed) = (folder, failed)
	}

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
	///   - own: The file of a layout the user imported; nil for one of the library.
	///   - served: The folder of what came for each need, by « words.fr » (LanguageFiles.served).
	public func layout(_ id: String, _ settings: Settings, own: Data? = nil, served: [String: URL] = [:]) throws -> Layout {
		try (own.map { try Layout(id: id, json: $0) } ?? layout(id, served: served)).changed(settings.ownKeys(id))
			.braille(settings.text("brailleCode")) { try data("braille/\($0).json") }
	}

	/// A layout of the library as its file has it; the keys write with the usual one while that file is still to come.
	public func layout(_ id: String, served: [String: URL]) throws -> Layout {
		if let usual = try usualLayout(id) { return usual }
		if let folder = served[Carried.allLayouts],
			let other = came("layouts", { try Layout(id: id, among: Carried.part(folder, "packs")) })
		{
			return other
		}
		guard let ours = try usualLayout(id, as: Settings.usualLayout) else { throw KeyboardDataError("no layout \(Settings.usualLayout)") }
		return ours
	}

	/// A layout the application carries, which has one file for each first letter; nil for another one.
	private func usualLayout(_ id: String, as other: String? = nil) throws -> Layout? {
		let file = folder.appendingPathComponent("layouts/\((other ?? id).prefix(1)).txt")
		guard FileManager.default.fileExists(atPath: file.path) else { return nil }
		return try Layout(id: id, as: other, among: Data(contentsOf: file, options: .alwaysMapped))
	}

	/// What serves every layout, and the names of the emojis, among the files that come apart.
	public static let (allLayouts, emojiNames) = ("layouts.all", "emoji-names.all")

	/// A part of a file of the languages, mapped: the keyboard reads of it only what it needs.
	public static func part(_ folder: URL, _ name: String) throws -> Data {
		try Data(contentsOf: folder.appendingPathComponent(name), options: .alwaysMapped)
	}

	public static func part(_ folder: URL, text name: String) throws -> String { String(decoding: try part(folder, name), as: UTF8.self) }

	/// Reads what came apart from the application. Unreadable, it counts as still to come: the keyboard writes all the same.
	public func came<Value>(_ what: String, _ read: () throws -> Value?) -> Value? {
		do { return try read() } catch {
			failed(what, error)
			return nil
		}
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

	/// Gives the user's own hotstrings, then those of the families that are on; a language still to come brings none.
	public func fill(_ hotstrings: Hotstrings, _ settings: Settings, served: [String: URL]) throws {
		for own in settings.hotstrings {
			let isImmediate = own.trigger.hasSuffix(Hotstrings.magic)
			hotstrings.add(
				own.trigger, own.output, isImmediate ? [.wordStart, .immediate] : .wordStart, priority: Hotstrings.ownPriority)
		}
		var read: [String: [String: String]] = [:]
		for family in try families() where settings.isOn(family) {
			guard let language = family.language else {
				try hotstrings.add(lines: text("hotstrings/\(family.id).tsv"))
				continue
			}
			guard let folder = served["hotstrings.\(language)"] else { continue }
			let all = read[language] ?? came("hotstrings") { try Hotstrings.families(Carried.part(folder, text: "families")) } ?? [:]
			read[language] = all
			if let lines = all[family.id] { try hotstrings.add(lines: lines) }
		}
	}

	/// The words as nobody taught them anything yet. Those still to come, or that cannot be read, offer none.
	/// - Parameters:
	///   - catalog: What names the languages the user may write.
	///   - phone: The languages of the phone, as iOS lists them.
	///   - served: The folder of what came for each need, by « words.fr » (LanguageFiles.served).
	public func words(_ settings: Settings, _ catalog: SettingsCatalog, phone: [String], served: [String: URL]) throws -> WordService {
		let written = settings.written(catalog).filter { served["words.\($0)"] != nil }
		return try came("words") { try words(settings, written, phone, served) } ?? words(settings, [], phone, served)
	}

	/// - Parameter written: The languages the user writes whose words are here.
	private func words(_ settings: Settings, _ written: [String], _ phone: [String], _ served: [String: URL]) throws -> WordService {
		func folder(_ language: String) -> URL { served["words.\(language)"]! }
		func files(_ languages: [String], _ name: String) throws -> [WordFile] {
			try languages.map { try WordFile(path: folder($0).appendingPathComponent(name).path) }
		}
		return try WordService(
			charset: text("words/charset.txt"), rules: text("words/context.toml"), images: files(written, LanguageFile.image),
			trees: files(settings.flag("glideWords") ? written : [], LanguageFile.tree),
			offered: Set(written), strength: settings.choice("wordsBold"), grammar: settings.flag("grammar"),
			learnedAfter: settings.number("learnTimes"), learned: "",
			manners: WordService.Manners(
				settings, languages: written, phone: phone, typing: text("typing.json"),
				refused: { try Carried.part(folder($0), text: "refused") }))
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
