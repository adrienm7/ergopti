// apps/ergoptia/src/ios/tests/unit/LanguagesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the keyboard reads of the files of the languages, and what it does while one is still to come.
final class LanguagesTests: XCTestCase {
	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	/// Each language with a switch has its words, and each file of words a switch: else nobody could choose it.
	func testEachLanguageHasASwitchAndItsWords() throws {
		let policy = try FilePolicy(json: Data(Fixtures.text("language_files.json").utf8))
		let words = LanguageFiles.served([Fixtures.ready], policy).keys.filter { $0.hasPrefix("words.") }.map { String($0.dropFirst(6)) }
		let catalog = try catalog()
		XCTAssertEqual(Set(catalog.languages), Set(words))
		XCTAssertEqual(try Settings(catalog).written(catalog), ["fr", "en"])
	}

	/// The words of each language, made ready by the build, are offered and corrected.
	func testEachLanguageOffersItsWords() throws {
		for (language, before, expected) in [
			("fr", "je voudr", "voudrais"), ("en", "they belie", "believe"), ("de", "ich möch", "möchte"), ("es", "yo quier", "quiero"),
			("it", "io vorr", "vorrei"), ("pt", "eu gost", "gosto"), ("nl", "ik begri", "begrijp")
		] {
			let words = try Fixtures.words(offered: [language], drawn: [language], among: [language])
			XCTAssertTrue(words.suggest(before, max: 8).contains(expected), "\(language): \(words.suggest(before, max: 8))")
		}
	}

	/// The first start needs no choice: English, and what the phone speaks among the languages we have.
	func testTheFirstLanguagesAreThoseOfThePhone() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		settings.start(catalog, phone: ["de-CH", "ja-JP", "fr-CA"])
		XCTAssertEqual(Set(settings.written(catalog)), ["en", "de", "fr"])
		settings.start(catalog, phone: [])
		XCTAssertEqual(settings.written(catalog), ["en"])
	}

	/// Until the rarer layouts come, one of them writes as ours; the usual ones and every board of big keys are there.
	func testARarerLayoutWritesAsOursUntilItComes() throws {
		let usual = Set(try JSONDecoder().decode([[String]].self, from: Data(Fixtures.text("index.json").utf8)).map { $0[0] })
		let all = try Fixtures.layouts()
		XCTAssertTrue(usual.isSubset(of: all))
		let rare = try XCTUnwrap(all.first { !usual.contains($0) })
		func carried(_ id: String, as other: String? = nil) throws -> Layout? {
			let file = Fixtures.resources.appendingPathComponent("layouts/\((other ?? id).prefix(1)).txt")
			guard FileManager.default.fileExists(atPath: file.path) else { return nil }
			return try Layout(id: id, as: other, among: Data(contentsOf: file))
		}
		XCTAssertNil(try carried(rare))
		let stand = try XCTUnwrap(carried(rare, as: Settings.usualLayout))
		XCTAssertEqual(stand.id, rare, "chosen, it stays chosen")
		XCTAssertEqual(stand.rows, try Fixtures.layout(Settings.usualLayout).rows)
		for id in usual { XCTAssertNotNil(try carried(id), id) }
		for id in all where try !usual.contains(id) && Fixtures.layout(id).big != nil { XCTFail("\(id): its keys would mean nothing") }
	}

	/// The emojis are shown before their names came, and found after.
	func testTheEmojisWaitForTheirNames() throws {
		let bare = try Emojis(list: Fixtures.text("emoji-list.txt"), names: nil)
		XCTAssertFalse(bare.hasNames)
		XCTAssertEqual(bare.groups.map(\.emojis.count), try Fixtures.emojis().groups.map(\.emojis.count))
		XCTAssertTrue(bare.search("chat").isEmpty)
		XCTAssertFalse(try Fixtures.emojis().search("chat").isEmpty)
	}

	/// A family of a language is in its file and nowhere else, so that it is never on twice.
	func testEachFamilyIsInOnePlace() throws {
		for family in try Fixtures.families() {
			let file = Fixtures.resources.appendingPathComponent("hotstrings/\(family.id).tsv")
			XCTAssertEqual(FileManager.default.fileExists(atPath: file.path), family.language == nil, family.id)
			XCTAssertFalse(try Fixtures.hotstrings([family.id]).count == 0, family.id)
		}
		XCTAssertThrowsError(try Hotstrings.families("no tab"))
		XCTAssertThrowsError(try Hotstrings.families("\tno name"))
		XCTAssertEqual(try Hotstrings.families("a\t1\na\t2\nb\té\n\na\t3\t\n"), ["a": "1\n2\n3\t\n", "b": "é\n"], "in the order of the file")
	}

	/// The keyboard splits them each time it opens. Read by characters, two languages delayed it by 16 ms: a tenth of an opening.
	func testSplittingTheFamiliesCostsLessThanReadingThemByCharacters() throws {
		let file = try String(decoding: Data(contentsOf: Fixtures.part("hotstrings.fr", "families")), as: UTF8.self)
		func fastest(_ work: () throws -> Int) rethrows -> TimeInterval {
			try (0..<20).map { _ in
				let start = ProcessInfo.processInfo.systemUptime
				XCTAssertGreaterThan(try work(), 0)
				return ProcessInfo.processInfo.systemUptime - start
			}.min()!
		}
		let (split, walked) = (try fastest { try Hotstrings.families(file).count }, fastest { file.split(separator: "\n").count })
		print("families split in \(split * 1000) ms, lines found by characters in \(walked * 1000) ms")
		XCTAssertLessThan(split, walked)
	}

	func testWhatThePagesSay() throws {
		let texts = try FreshWords(json: Data(Fixtures.text("fresh_words.json").utf8))
		let light = texts.whatLeaves(isComplete: false)
		XCTAssertTrue(light.contains("GitHub") && light.contains("ne se connecte jamais."))
		XCTAssertTrue(texts.whatLeaves(isComplete: true).contains("rien n’est téléchargé."))
		for isComplete in [true, false] { XCTAssertTrue(texts.whatLeaves(isComplete: isComplete).hasSuffix("les voix d’iOS.")) }
		XCTAssertTrue(texts.emojisWait("Clavier").contains("l’application Clavier"))
		XCTAssertFalse(texts.emojisWait("Clavier").contains("{"))
		XCTAssertFalse(texts.noFolder.isEmpty)
		XCTAssertTrue(texts.text(.notCarried).hasPrefix("Cette version"))
		let policy = try FilePolicy(json: Data(Fixtures.text("language_files.json").utf8))
		XCTAssertEqual(policy.look.openRetrySeconds, policy.look.openRetrySeconds.sorted(), "each try waits longer")
		XCTAssertLessThan(policy.transfer.silenceSeconds, policy.transfer.longestSeconds)
	}
}
