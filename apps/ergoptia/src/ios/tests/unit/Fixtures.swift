// apps/ergoptia/src/ios/tests/unit/Fixtures.swift

import ErgoptiDictionary
import Foundation
import XCTest

@testable import KeyboardCore

/// What the build wrote in out/ (make-resources.mjs), which the tests read as the keyboard does.
enum Fixtures {
	static let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
		.deletingLastPathComponent().appendingPathComponent("out")
	static let resources = out.appendingPathComponent("carried")
	/// What the build of Android prepared before this one, with the cases of the engines it shares.
	static let prepared = out.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("android/out")
	/// The cases every system replays (the Android suites and the shared core read them too).
	static let corpus = out.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("common/tests/corpus")

	static func text(_ path: String) throws -> String {
		try String(contentsOf: resources.appendingPathComponent(path), encoding: .utf8)
	}

	/// - Parameter braille: The code of the board of braille.
	static func layout(_ id: String, braille: String = "fr") throws -> Layout {
		try Layout(id: id, json: Data(contentsOf: resources.appendingPathComponent("layouts/\(id).json"))).braille(braille, file: brailleFile)
	}

	private static func brailleFile(_ name: String) throws -> Data {
		try Data(contentsOf: resources.appendingPathComponent("braille/\(name).json"))
	}

	static func braille(_ id: String) throws -> BrailleCode { try BrailleCode(id, file: brailleFile) }

	static func hotstrings(_ families: [String]) throws -> Hotstrings {
		let hotstrings = Hotstrings()
		for family in families { try hotstrings.add(lines: text("hotstrings/\(family).tsv")) }
		return hotstrings
	}

	static func spaces() throws -> AutomaticSpace { try AutomaticSpace(json: Data(text("magic_key_space.json").utf8)) }

	static func rules() throws -> TypingRules { try TypingRules(json: Data(text("typing.json").utf8)) }

	/// A keyboard with its own settings, a few of them changed.
	static func model(
		_ field: TextTarget, _ words: WordService?, families: [String] = ["french_magickey"], hotstrings own: Hotstrings? = nil, pause: Pause = NoPause(),
		touches: Data? = nil, _ change: (inout Settings) -> Void = { _ in }
	) throws -> KeyboardModel {
		var settings = try Settings(SettingsCatalog(json: Data(text("settings.json").utf8)))
		change(&settings)
		let typist = Typist(
			layout: try layout(settings.layout, braille: settings.text("brailleCode")), hotstrings: try own ?? hotstrings(families),
			spaces: try spaces(), rules: try rules(),
			words: words, target: field)
		let boards = try JSONDecoder().decode([String: [String]].self, from: Data(text("boards.json").utf8))
		return try KeyboardModel(
			settings: settings, typist: typist, boards: try boards.mapValues { try $0.map(Board.Column.init) }, target: field, pause: pause, touches: touches)
	}

	static func families() throws -> [SettingsCatalog.Family] {
		try JSONDecoder().decode([SettingsCatalog.Family].self, from: Data(text("families.json").utf8))
	}

	static func usualFamilies() throws -> [String] {
		try families().filter(\.on).map(\.id)
	}

	/// A file of the public traces that both phones are measured on (futo-license.txt).
	static func traces(_ name: String) throws -> [[String]] {
		let folder = out.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("android/tests/data")
		return try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8).split(separator: "\n")
			.filter { !$0.hasPrefix("#") }.map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
	}

	/// Cases that every system replays.
	static func sharedCases(_ name: String) throws -> Data {
		let shared = out.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("common/tests/corpus/hotstrings")
		return try Data(contentsOf: shared.appendingPathComponent(name))
	}

	/// The file of macOS of a layout of the library.
	static func keylayout(_ id: String) throws -> Data { try Data(contentsOf: out.appendingPathComponent("cases/\(id).keylayout")) }

	/// The stories of learned words and addresses, which every system replays.
	static func learnedCases() throws -> Data { try Data(contentsOf: out.appendingPathComponent("cases/learned_vectors.json")) }

	static func settings() throws -> Settings { try Settings(SettingsCatalog(json: Data(text("settings.json").utf8))) }

	/// - Parameters:
	///   - drawn: The languages whose words may be drawn.
	///   - phone: The languages of the phone.
	///   - change: What the user changed in the settings of the words.
	static func words(
		learned: String = "", offered: Set<String> = ["fr"], drawn: [String] = [], phone: [String] = [],
		_ change: (inout Settings) -> Void = { _ in }
	) throws -> WordService {
		var settings = try settings()
		change(&settings)
		let manners = try WordService.Manners(settings, languages: ["fr", "en"], phone: phone, text: text)
		return try words(learned: learned, offered: offered, drawn: drawn, manners)
	}

	static func words(learned: String = "", offered: Set<String>, drawn: [String] = [], _ manners: WordService.Manners) throws -> WordService {
		try WordService(
			charset: text("words/charset.txt"), rules: text("words/context.toml"),
			images: ["fr", "en"].map { try WordFile(path: resources.appendingPathComponent("words/\($0).words").path) },
			trees: drawn.map { try WordFile(path: resources.appendingPathComponent("words/\($0).tree").path) },
			offered: offered, strength: .normal, grammar: true, learnedAfter: 2, learned: learned, manners: manners)
	}
}

/// A field as an app holds it: it removes whole characters, as UIKit does.
final class Field: TextTarget {
	var before = ""
	var after = ""
	var selected: String?

	func insert(_ text: String) {
		selected = nil
		before += text
	}
	func deleteBackward() {
		if selected == nil { before.removeLast(before.isEmpty ? 0 : 1) }
		selected = nil
	}

	func move(_ characters: Int) {
		let text = before + after
		let at = text.index(text.startIndex, offsetBy: before.count + characters)
		(before, after) = (String(text[..<at]), String(text[at...]))
	}
}

/// The text of an application, which may show none of it.
final class Hidden: TextTarget {
	var text = ""
	let isShown: Bool
	init(isShown: Bool) { self.isShown = isShown }

	var before: String { isShown ? text : "" }
	let after = ""
	let selected: String? = nil
	func insert(_ new: String) { text += new }
	func deleteBackward() { _ = text.popLast() }
	func move(_ characters: Int) {}
}
