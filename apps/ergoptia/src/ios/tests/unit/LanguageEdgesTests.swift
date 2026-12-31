// apps/ergoptia/src/ios/tests/unit/LanguageEdgesTests.swift

import ErgoptiDictionary
import Foundation
import XCTest

@testable import KeyboardCore

/// What seldom happens to the files of the languages: one that is cut or of another version, a phone that is full, a list
/// that is not ours. The keyboard writes all the same, and the pages say why (LanguageEdgesTest.java).
final class LanguageEdgesTests: XCTestCase {
	private var root = URL(fileURLWithPath: "/")
	private var folder: URL { root.appendingPathComponent("language-files") }
	private let pages = LanguagePages()

	override func setUpWithError() throws {
		root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

	private func policy() throws -> FilePolicy { try FilePolicy(json: Data(Fixtures.text("language_files.json").utf8)) }

	private func english(_ site: LanguageSite, carried: URL? = nil) async throws {
		let pages = pages
		let files = LanguageFiles(
			folder: folder, carried: carried, policy: try policy(), checks: site, site: site, charset: try Fixtures.text("words/charset.txt"),
			changed: { pages.add($0) })
		await files.follow(.init(words: ["en"], hotstrings: [], isAutomatic: true), .needed)
	}

	private let words = [("words.en", "2026-12-29", LanguageSite.words("en", "there"))]

	// ======= One file =======

	/// Checks that unpack what a test says, whatever came.
	private struct Unpacked: FileChecks {
		let content: String

		func digest(_ bytes: Data) -> String { String(repeating: "0", count: 64) }
		func isSigned(_ record: Data, by signature: Data, key: String) -> Bool { true }
		func inflated(_ stream: Data) throws -> Data { Data(content.utf8) }
	}

	func testAFileThatIsNotWhole() throws {
		let policy = try policy()
		let name = try XCTUnwrap(FileName("hotstrings.fr.1.0123456789abcdef.gz"))
		let sound = LanguageSite.packed(["bjr"])
		func prepared(_ file: Data, _ content: String, _ name: FileName) throws -> [String: Data] {
			try LanguageFile.prepared(file, name, policy, Unpacked(content: content), charset: "")
		}
		XCTAssertEqual(try prepared(sound, "3\nbjr", name), ["families": Data("bjr".utf8)])
		for bad in ["3\nbj", "bonjr", "x\nbjr", "4\nbjr", "1 2\nb"] { XCTAssertThrowsError(try prepared(sound, bad, name), bad) }
		XCTAssertThrowsError(try prepared(sound.dropLast(4) + Data(repeating: 0xFF, count: 4), "3\nbjr", name), "too large to be unpacked")
		XCTAssertThrowsError(try prepared(sound, "3\nbjr", FileName(kind: "songs", language: "fr", format: 1)))
	}

	func testAFolderOfAnotherName() {
		XCTAssertNil(LanguageFile.file(of: LanguageFile.folder(of: "holidays")))
		XCTAssertNil(LanguageFile.file(of: "words.fr.1.0123456789abcdef.gz.99"))
	}

	// ======= The list =======

	func testAListWithoutSense() throws {
		let (policy, site) = (try policy(), LanguageSite())
		func verdict(_ list: String) -> FileCatalog.Verdict {
			let text = Data(Data(repeating: 1, count: policy.signatureBytes).base64EncodedString().utf8) + Data("\n\(list)".utf8)
			return FileCatalog.open(text, policy: policy, checks: site, known: 0).verdict
		}
		func list(_ format: Int, _ kind: String) -> String {
			#"{"format":\#(format),"sequence":1,"published":"2026-12-29T20:00:00Z","files":[{"kind":"\#(kind)","language":"fr","format":7}]}"#
		}
		XCTAssertEqual(verdict(list(1, "songs")), .newer, "what this version does not know is stepped over")
		XCTAssertEqual(verdict(list(1, "")), .malformed)
		XCTAssertEqual(verdict(list(0, "songs")), .malformed)
	}

	func testNothingIsAskedTwiceAtOnce() throws {
		let (policy, site) = (try policy(), LanguageSite())
		try site.publish(1, words)
		let none = FileKeeper.wanted(policy, [:])
		XCTAssertEqual(none.sorted(), [Carried.emojiNames, Carried.allLayouts].sorted(), "what no choice asks for")
		var keeper = FileKeeper(policy: policy, checks: site, wanted: ["words.en"])
		_ = keeper.look()
		_ = keeper.looked(site.catalog)
		let free = FileKeeper.Network(isAsked: false, isSaving: false, isMetered: false)
		XCTAssertNotNil(keeper.fetch(free))
		XCTAssertNil(keeper.fetch(free))
	}

	/// A list, or words, of a version to come: the page asks for a newer application.
	func testWhatIsForALaterApplication() async throws {
		let site = LanguageSite()
		try site.publish(1, words, formatOfFiles: 2)
		try await english(site)
		XCTAssertEqual(pages.last.missing["words.en"], .needsApp)
		XCTAssertNil(pages.last.wrong)
		XCTAssertTrue(pages.last.isMissing)
		try site.publish(2, format: 2, words)
		try FileManager.default.removeItem(at: folder)
		try await english(site)
		XCTAssertEqual(pages.last.wrong, .needsApp)
		XCTAssertTrue(pages.last.isMissing)
	}

	/// A public network answers with its own page in the place of the site.
	func testAnotherPageAnswers() async throws {
		let site = LanguageSite()
		site.change("language-files.txt", Data("<html>\nWelcome".utf8))
		try await english(site)
		XCTAssertEqual(pages.last.wrong, .blocked)
	}

	// ======= The folder =======

	/// The site published a file whose parts are not those of its kind: its digest is right, and it serves nothing.
	func testAFileWithOtherParts() async throws {
		let site = LanguageSite()
		try site.publish(1, [("words.en", "2026-12-29", ["alone"])])
		try await english(site)
		XCTAssertEqual(pages.last.missing["words.en"], .damaged)
		XCTAssertEqual(LanguageFiles.served([folder], try policy()), [:])
	}

	/// The folder can no longer be written once the file is there.
	func testNoRoomForWhatCame() async throws {
		let (site, folder) = (LanguageSite(), folder)
		try site.publish(1, words)
		site.meanwhile = { name in
			guard name.hasPrefix("words") else { return }
			try? FileManager.default.removeItem(at: folder)
			try? Data().write(to: folder)
		}
		try await english(site)
		XCTAssertEqual(pages.last.missing["words.en"], .full)
	}

	/// The application says it carries the words, and does not hold what was made of them.
	func testWhatIsCarriedCannotBeCopied() async throws {
		let site = LanguageSite()
		let name = try site.publish(1, words)[0]
		let carried = root.appendingPathComponent("carried")
		try FileManager.default.createDirectory(at: carried, withIntermediateDirectories: true)
		try site.catalog.write(to: carried.appendingPathComponent("language-files.txt"))
		try Data().write(to: carried.appendingPathComponent(name))
		site.there = (isSaving: true, isMetered: false)
		try await english(site, carried: carried)
		XCTAssertTrue(pages.all.contains { $0.wrong == .full })
	}

	/// The words of a later application are left as they are, and those of this one come.
	func testWordsALaterApplicationLeft() async throws {
		let site = LanguageSite()
		try site.publish(1, words)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		try Data("later".utf8).write(to: folder.appendingPathComponent("words.en.9.0123456789abcdef.gz"))
		try await english(site)
		XCTAssertNotNil(LanguageFiles.served([folder], try policy())["words.en"])
	}

	/// The figure of a transfer moves only when it grows.
	func testHowFarATransferIs() async throws {
		let site = LanguageSite(isSlow: true)
		try site.publish(1, words)
		try await english(site)
		XCTAssertEqual(pages.all.compactMap(\.running?.percent).reduce(into: []) { if $0.last != $1 { $0.append($1) } }, [0, 50])
	}

	// ======= What reads them =======

	/// Without anyone to tell, a file that cannot be read still counts as one to come; and a mild correction reads its words.
	func testWhatTheKeyboardReads() throws {
		struct Broken: Error {}
		let carried = Carried(folder: Fixtures.resources)
		XCTAssertNil(carried.came("words") { () throws -> Int? in throw Broken() })
		var settings = try Settings(carried.catalog())
		settings["wordsMild"] = .flag(true)
		XCTAssertTrue(try carried.words(settings, carried.catalog(), phone: [], served: Fixtures.served).knows("bonjour"))
	}

	/// The names of one emoji, which one word finds: « a ».
	private func names(shared: UInt8 = 0, low: UInt8 = 0) -> [UInt8] {
		[1, 1, 1, 1, 1].flatMap { [0, 0, 0, $0] } + [0, shared, 1, 1, low, UInt8(ascii: "a")]
	}

	func testTheNamesOfEmojisThatAreCut() throws {
		XCTAssertEqual(try EmojiNames(Data(names()), count: 1).found("a", isWhole: true), [0: 1])
		let bad = [names(shared: 5), names(low: 200), Array(names().prefix(3)), Array(names().prefix(21))]
		for file in bad { XCTAssertThrowsError(try EmojiNames(Data(file), count: 1), "\(file)") }
	}

	func testALayoutThatIsDamaged() throws {
		func layout(_ parts: String...) throws -> Layout? {
			try Layout(id: "x", among: Data(("x\t" + parts.joined(separator: "\u{1D}") + "\n").utf8))
		}
		let row = "KeyA\u{1F}a"
		let sound = try XCTUnwrap(layout("Name", "", row, "acute\u{1F}e\u{1F}é\u{1F}e\u{1F}è"))
		XCTAssertEqual(sound.rows["KeyA"]?.first, "a")
		XCTAssertNotNil(try layout("Name", "", row, "", "ansi"))
		for bad in [["Name", ""], ["Name", "", row, "", "iso"], ["Name", "", "\u{1C}\u{1F}a", ""], ["Name", "", row, "acute\u{1F}e"]] {
			let line = Data(("x\t" + bad.joined(separator: "\u{1D}") + "\n").utf8)
			XCTAssertThrowsError(try Layout(id: "x", among: line), "\(bad)")
		}
	}

	func testWhatThePagesAreCalled() throws {
		let texts = try FreshWords(json: Data(Fixtures.text("fresh_words.json").utf8))
		XCTAssertEqual(texts.button, "Vérifier maintenant")
		XCTAssertEqual(texts.languages, "Langues que j’écris")
	}

	// ======= The words of a file =======

	func testTheWordsOfAFileAMemoryCannotKeep() throws {
		let limits = LearnedFile.Limits(header: "# v", version: 1, bytes: 100, shortest: 1, longest: 9, mostTimes: 9, usualTimes: 1, mostNever: 9)
		let file = try LearnedFile(Data("bon\nbal\n!sot\n!pis\n".utf8), limits)
		let kept = try file.kept { ["bon", "sot"].contains($0) ? $0 : nil }
		XCTAssertEqual([kept.words.count, kept.never.count, kept.refused], [1, 1, 2])
		let change = file.change(.init(times: [:], never: [], room: 9, neverRoom: 1, least: 2))
		XCTAssertEqual([change.added, change.never.count, change.full], [2, 1, 1])
		XCTAssertEqual(LearnedFile.text(times: ["b": 2, "a": 2, "c": 3], never: [], limits), "# v1\nc\t3\na\t2\nb\t2\n")
	}
}
