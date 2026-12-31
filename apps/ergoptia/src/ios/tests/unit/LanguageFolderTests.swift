// apps/ergoptia/src/ios/tests/unit/LanguageFolderTests.swift

import ErgoptiDictionary
import Foundation
import XCTest

@testable import KeyboardCore

/// The files of the languages from the site to what the keyboard opens, in a folder of the tests.
final class LanguageFolderTests: XCTestCase {
	private var root = URL(fileURLWithPath: "/")
	private var folder: URL { root.appendingPathComponent("shared/language-files") }
	private let site = LanguageSite()
	private let pages = LanguagePages()
	private var clock = 1_000_000

	override func setUpWithError() throws {
		root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

	private func policy() throws -> FilePolicy { try FilePolicy(json: Data(Fixtures.text("language_files.json").utf8)) }

	private func files(carried: URL? = nil) throws -> LanguageFiles {
		let clock = clock
		let pages = pages
		return LanguageFiles(
			folder: folder, carried: carried, policy: try policy(), checks: site, site: site, charset: try Fixtures.text("words/charset.txt"),
			now: { clock }, changed: { pages.add($0) })
	}

	private func choice(_ words: [String], hotstrings: [String] = [], isAutomatic: Bool = true) -> LanguageFiles.Choice {
		.init(words: words, hotstrings: hotstrings, isAutomatic: isAutomatic)
	}

	private func opened() throws -> [String: URL] { LanguageFiles.served([folder], try policy()) }

	private func text(_ slot: String, _ part: String) throws -> String {
		try String(contentsOf: XCTUnwrap(opened()[slot], slot).appendingPathComponent(part), encoding: .utf8)
	}

	/// What the keyboard offers after a text, from what is in the folder.
	private func offered(_ language: String, after text: String) throws -> [String] {
		let here = try XCTUnwrap(opened()["words.\(language)"])
		let service = try WordService(
			charset: Fixtures.text("words/charset.txt"), rules: Fixtures.text("words/context.toml"),
			images: [WordFile(path: here.appendingPathComponent(LanguageFile.image).path)],
			trees: [WordFile(path: here.appendingPathComponent(LanguageFile.tree).path)],
			offered: [language], strength: .normal, grammar: false, learnedAfter: 2, learned: "")
		return service.suggest(text, max: 3)
	}

	private func publishFirst() throws {
		try site.publish(1, [
			("words.en", "2026-12-29", LanguageSite.words("en", "there")), ("words.fr", "2026-12-28", LanguageSite.words("fr", "ami")),
			("hotstrings.fr", "2026-12-29", ["polite\tbjr\tbonjour\tw\n"]), ("layouts.all", "2026-12-29", ["[]", "scores", "one\tlayout\n"])
		])
	}

	func testChoosingALanguageIsAll() async throws {
		try publishFirst()
		let files = try files()
		let hasChanged = await files.follow(choice(["en"], hotstrings: ["fr"]), .needed)
		XCTAssertTrue(hasChanged)
		XCTAssertEqual(try opened().keys.sorted(), ["hotstrings.fr", "layouts.all", "words.en"])
		XCTAssertEqual(try offered("en", after: "hel"), ["hello"])
		XCTAssertEqual(try text("words.en", "refused"), "darn\n")
		XCTAssertEqual(try text("hotstrings.fr", "families"), "polite\tbjr\tbonjour\tw\n")
		XCTAssertEqual(try text("layouts.all", "packs"), "one\tlayout\n")
		XCTAssertEqual(site.asked.count, 4, "the catalog, then three files")
		let said = pages.last
		XCTAssertFalse(said.isBusy)
		XCTAssertNil(said.running)
		XCTAssertEqual(said.missing, ["emoji-names.all": .unpublished])
		XCTAssertEqual(said.dates["words.en"], "2026-12-29")
		XCTAssertTrue(pages.all.contains { $0.running?.slot == "words.en" })
		// Nothing left to do: nothing is asked again.
		let again = await files.follow(choice(["en"], hotstrings: ["fr"]), .idle)
		XCTAssertFalse(again)
		XCTAssertEqual(site.asked, [])
		// Another language, then none.
		await files.follow(choice(["fr"]), .needed)
		XCTAssertEqual(try opened().keys.sorted(), ["layouts.all", "words.fr"])
		await files.follow(choice([]), .needed)
		XCTAssertEqual(try opened().keys.sorted(), ["layouts.all"])
	}

	/// Whatever goes wrong, what served still serves; what the user taught the keyboard is out of reach.
	func testABadTransferChangesNothing() async throws {
		try publishFirst()
		let files = try files()
		await files.follow(choice(["en"]), .needed)
		let mine = folder.appendingPathComponent("learned.tsv")
		try Data("mine".utf8).write(to: mine)
		let before = try opened()
		let newer = try site.publish(2, [("words.en", "2027-01-05", LanguageSite.words("en", "everyone"))])[0]
		let sound = try XCTUnwrap(site.file(newer))
		var altered = sound
		altered[altered.count / 2] ^= 1
		for (bad, says) in [(sound.dropLast(9), FreshWords.Wait.damaged), (altered, .damaged), (sound + [0], .damaged), (nil, .unpublished)] {
			site.change(newer, bad.map { Data($0) })
			await files.follow(choice(["en"]), .asked)
			XCTAssertEqual(try opened(), before)
			XCTAssertEqual(pages.last.wrong, says)
		}
		for (trouble, says) in [(FileTrouble.network, FreshWords.Wait.network), (.blocked, .blocked), (.full, .full)] {
			site.trouble = trouble
			await files.follow(choice(["en"]), .asked)
			XCTAssertEqual(try opened(), before)
			XCTAssertEqual(pages.last.wrong, says)
		}
		(site.trouble, _) = (nil, site.change(newer, sound))
		await files.follow(choice(["en"]), .asked)
		XCTAssertNil(pages.last.wrong)
		XCTAssertNotEqual(try opened(), before)
		XCTAssertEqual(try offered("en", after: "ever"), ["everyone"])
		XCTAssertEqual(try String(contentsOf: mine, encoding: .utf8), "mine")
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("words") }.count, 2, "the older ones left")
	}

	func testAPhoneWithoutRoomSaysSo() async throws {
		try publishFirst()
		// A file where the folder should be: nothing can be written there, whoever runs the test.
		try FileManager.default.createDirectory(at: root.appendingPathComponent("shared"), withIntermediateDirectories: true)
		try Data().write(to: folder)
		await (try files()).follow(choice(["en"]), .needed)
		XCTAssertEqual(pages.last.wrong, .full)
		XCTAssertEqual(try opened(), [:])
	}

	/// Two updates asked at once are one, and a language chosen meanwhile comes too.
	func testWhatIsAskedMeanwhileWaitsItsTurn() async throws {
		try publishFirst()
		let files = try files()
		let french = choice(["fr"])
		site.meanwhile = { [site] name in
			guard name.hasPrefix("words.en") else { return }
			site.meanwhile = nil
			await files.follow(french, .needed)
			await files.follow(french, .needed)
		}
		await files.follow(choice(["en"]), .needed)
		XCTAssertEqual(try opened().keys.sorted(), ["layouts.all", "words.fr"])
		XCTAssertEqual(site.asked.filter { $0 == "language-files.txt" }.count, 1)
	}

	/// A week goes by between two looks; the switch, the data saver and a paid network each stop what they should.
	func testWhenItLooks() async throws {
		try publishFirst()
		await (try files()).follow(choice(["en"]), .needed)
		_ = site.asked
		clock += 604_799
		await (try files()).follow(choice(["en"]), .idle)
		XCTAssertEqual(site.asked, [], "a second early")
		clock += 1
		await (try files()).follow(choice(["en"], isAutomatic: false), .idle)
		XCTAssertEqual(site.asked, [], "switched off")
		site.there = (isSaving: true, isMetered: false)
		await (try files()).follow(choice(["en"]), .idle)
		XCTAssertEqual(site.asked, [], "the data saver")
		XCTAssertEqual(pages.last.wrong, .saver(nil))
		let newer = try site.publish(2, [("words.en", "2027-01-05", LanguageSite.words("en", "everyone"))])[0]
		site.there = (isSaving: false, isMetered: true)
		await (try files()).follow(choice(["en"]), .idle)
		XCTAssertEqual(site.asked, ["language-files.txt"], "newer words wait for a free network")
		XCTAssertTrue(pages.last.isNewerWaiting)
		site.there = (isSaving: false, isMetered: false)
		await (try files()).follow(choice(["en"]), .needed)
		XCTAssertEqual(site.asked, [newer])
		XCTAssertEqual(pages.last.dates["words.en"], "2027-01-05")
		// The button passes all of it.
		site.there = (isSaving: true, isMetered: true)
		await (try files()).follow(choice(["en"], isAutomatic: false), .asked)
		XCTAssertEqual(site.asked, ["language-files.txt"])
	}

	/// What a complete application carries serves without a network, and never takes the place of newer words.
	func testACompleteApplication() async throws {
		let carried = root.appendingPathComponent("carried")
		try FileManager.default.createDirectory(at: carried, withIntermediateDirectories: true)
		try publishFirst()
		// The build leaves in the package the signed list and what it made of each file, never the file as it comes.
		let catalog = try XCTUnwrap(site.file("language-files.txt"))
		try catalog.write(to: carried.appendingPathComponent("language-files.txt"))
		for file in try publishedNames() {
			let made = carried.appendingPathComponent(LanguageFile.folder(of: file))
			try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
			let parts = try LanguageFile.prepared(
				XCTUnwrap(site.file(file)), XCTUnwrap(FileName(file)), policy(), site, charset: Fixtures.text("words/charset.txt"))
			for (name, content) in parts { try content.write(to: made.appendingPathComponent(name)) }
		}
		site.trouble = .network
		await (try files(carried: carried)).follow(choice(["en"]), .needed)
		XCTAssertEqual(try offered("en", after: "the"), ["there"])
		XCTAssertEqual(site.asked, [])
		// It asks for nothing, even when somebody insists on a network that costs nothing.
		site.trouble = nil
		try site.publish(2, [("words.en", "2027-01-05", LanguageSite.words("en", "everyone"))])
		let complete = try files(carried: carried)
		for why in [LanguageFiles.Why.needed, .idle, .asked] { await complete.follow(choice(["en"]), why) }
		XCTAssertEqual(site.asked, [])
		let said = await complete.state
		XCTAssertFalse(said.isMissing || said.isNewerWaiting)
		XCTAssertTrue(LanguageFiles.isComplete(carried, try policy()))
		XCTAssertFalse(LanguageFiles.isComplete(folder.appendingPathComponent("none"), try policy()))
		// A language it was made without is said to be missing, and nobody is asked for it.
		await complete.follow(choice(["en", "de"]), .asked)
		let without = await complete.state
		XCTAssertEqual(without.missing["words.de"], .notCarried)
		XCTAssertEqual(site.asked, [])
		// The light one over it keeps them, and takes newer ones.
		await (try files()).follow(choice(["en"]), .needed)
		XCTAssertEqual(try offered("en", after: "the"), ["there"])
		XCTAssertEqual(site.asked, [])
		await (try files()).follow(choice(["en"]), .asked)
		XCTAssertEqual(try offered("en", after: "ever"), ["everyone"])
		let newest = try opened()
		await (try files(carried: carried)).follow(choice(["en"]), .needed)
		XCTAssertEqual(try opened(), newest, "the complete one over it brings back nothing older")
		// A keyboard without a shared folder reads what its application carries.
		XCTAssertEqual(LanguageFiles.served([folder, carried], try policy())["words.en"], newest["words.en"])
		XCTAssertTrue(LanguageFiles.served([carried], try policy()).keys.contains("words.en"))
	}

	/// A complete application whose list names a file it lost says so: it asks nobody for it.
	func testACompleteApplicationWithoutOneOfItsFiles() async throws {
		let carried = root.appendingPathComponent("carried")
		try FileManager.default.createDirectory(at: carried, withIntermediateDirectories: true)
		try publishFirst()
		try XCTUnwrap(site.file("language-files.txt")).write(to: carried.appendingPathComponent("language-files.txt"))
		let complete = try files(carried: carried)
		await complete.follow(choice(["en"]), .asked)
		let said = await complete.state
		XCTAssertEqual(said.missing["words.en"], .notCarried)
		XCTAssertFalse(said.isMissing, "nothing is still to come")
		XCTAssertEqual(site.asked, [])
	}

	/// A stable application over a prerelease, or the reverse: the list of the other is signed for it alone, so it is
	/// forgotten whatever its number. The words serve meanwhile, and only what differs comes.
	func testAnotherChannel() async throws {
		try publishFirst()
		await (try files()).follow(choice(["en"]), .needed)
		_ = site.asked
		let before = try opened()
		let ours = site.catalog
		try site.publish(99, [])
		let text = Data(try XCTUnwrap(site.file("language-files.txt")).drop { $0 != 10 })
		// Signed, but not for this application: here a signature of ones is the only good one.
		let theirs = Data(Data(repeating: 2, count: 64).base64EncodedString().utf8) + text
		let list = folder.appendingPathComponent("language-files.txt")
		try theirs.write(to: list)
		site.change("language-files.txt", ours)
		site.meanwhile = { name in XCTAssertEqual(name, "language-files.txt", "the words are there already") }
		await (try files()).follow(choice(["en"]), .needed)
		XCTAssertEqual(site.asked, ["language-files.txt"])
		XCTAssertEqual(try opened(), before)
		XCTAssertEqual(try Data(contentsOf: list), ours, "the list of this application, though its number is lower")
		site.meanwhile = nil
		let newer = try site.publish(2, [("words.en", "2027-01-05", LanguageSite.words("en", "everyone"))])[0]
		await (try files()).follow(choice(["en"]), .asked)
		XCTAssertEqual(site.asked, ["language-files.txt", newer])
		XCTAssertEqual(try offered("en", after: "ever"), ["everyone"])
	}

	private func publishedNames() throws -> [String] {
		let json = site.catalog.drop { $0 != 10 }.dropFirst()
		let list = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
		return try XCTUnwrap(list["files"] as? [[String: Any]]).compactMap { $0["file"] as? String }
	}

	/// What another version of the application made is made again, without a download; a file that is none comes again.
	func testWhatIsMadeIsMadeAgain() async throws {
		try publishFirst()
		await (try files()).follow(choice(["en"]), .needed)
		_ = site.asked
		let here = try XCTUnwrap(opened()["words.en"])
		let other = folder.appendingPathComponent(here.lastPathComponent.replacingOccurrences(of: ".gz.1", with: ".gz.9"))
		try FileManager.default.moveItem(at: here, to: other)
		XCTAssertNil(try opened()["words.en"])
		await (try files()).follow(choice(["en"]), .needed)
		XCTAssertEqual(try offered("en", after: "hel"), ["hello"])
		XCTAssertEqual(site.asked, [])
		XCTAssertFalse(FileManager.default.fileExists(atPath: other.path))
		try FileManager.default.removeItem(at: here)
		try Data("none".utf8).write(to: folder.appendingPathComponent(String(here.lastPathComponent.dropLast(2))))
		await (try files()).follow(choice(["en"]), .needed)
		XCTAssertEqual(site.asked.count, 1)
		XCTAssertEqual(try offered("en", after: "hel"), ["hello"])
	}

	func testWhatThePagesSay() throws {
		let texts = try FreshWords(json: Data(Fixtures.text("fresh_words.json").utf8))
		var said = LanguageFiles.Said()
		XCTAssertEqual(texts.looked(said), "Pas encore vérifié")
		XCTAssertEqual(texts.status("words.fr", said, serves: false), "En attente")
		XCTAssertNil(texts.status("words.fr", said, serves: true))
		XCTAssertNil(texts.day(of: ["fr", "en"], said))
		said.dates = ["words.fr": "2026-12-29", "words.en": "2026-12-05", "words.de": "2026-01-01"]
		XCTAssertEqual(texts.day(of: ["fr", "en"], said), "Mots du 5 décembre 2026")
		said.looked = 1_798_632_000
		XCTAssertEqual(texts.looked(said), "À jour, vérifié le 30 décembre 2026")
		said.isNewerWaiting = true
		XCTAssertEqual(texts.looked(said), "Des mots plus récents attendent le Wi-Fi")
		said.missing = ["words.fr": .saver(1_664_722), "words.en": .needsApp]
		XCTAssertEqual(texts.status("words.fr", said, serves: false), "1,7 Mo : attend le Wi-Fi, car l’économiseur de données est activé")
		XCTAssertEqual(texts.status("words.en", said, serves: false), "Demande une version plus récente de l’application")
		said.running = .init(slot: "words.fr", bytes: 167_000, percent: 42)
		XCTAssertEqual(texts.status("words.fr", said, serves: true), "167 Ko, 42 %")
		said.wrong = .network
		XCTAssertEqual(texts.looked(said), texts.text(.network))
		said.isBusy = true
		XCTAssertEqual(texts.looked(said), "Vérification…")
		let every: [FreshWords.Wait] = [.network, .damaged, .full, .blocked, .unpublished, .needsApp, .soon, .saver(nil), .saver(1)]
		XCTAssertEqual(Set(every.map(texts.text)).count, every.count, "each says its own")
		XCTAssertTrue(texts.layoutsCome("A").hasSuffix("A") && texts.emojisWait("B").contains(" B "))
	}
}
