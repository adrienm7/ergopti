// apps/ergoptia/src/ios/tests/unit/LanguageFolderTests.swift

import ErgoptiDictionary
import Foundation
import XCTest

@testable import KeyboardCore

/// The files of the languages from the site to what the keyboard opens, in a folder of the tests.
final class LanguageFolderTests: XCTestCase {
	/// A site that holds what a test publishes, and signs it: who may sign is held by the shared cases.
	private final class Site: FileSite, FileChecks, @unchecked Sendable {
		private let checks = TestChecks()
		private let lock = NSLock()
		private var _files: [String: Data] = [:]
		private var _trouble: FileTrouble?
		private var _network = (isSaving: false, isMetered: false)
		private var _asked: [String] = []
		private var _meanwhile: (@Sendable (String) async -> Void)?
		private(set) var catalog = Data()
		private var entries: [[String: Any]] = []

		private func held<Value>(_ body: () -> Value) -> Value {
			lock.lock()
			defer { lock.unlock() }
			return body()
		}

		var trouble: FileTrouble? { get { held { _trouble } } set { held { _trouble = newValue } } }
		var there: (isSaving: Bool, isMetered: Bool) { get { held { _network } } set { held { _network = newValue } } }
		/// What was asked since the last time, the end of each address.
		var asked: [String] { held { defer { _asked = [] }; return _asked } }
		/// What happens while something is on its way.
		var meanwhile: (@Sendable (String) async -> Void)? { get { held { _meanwhile } } set { held { _meanwhile = newValue } } }

		func change(_ name: String, _ data: Data?) { held { _files[name] = data } }
		func file(_ name: String) -> Data? { held { _files[name] } }

		func read(_ address: String, most: Int, progress: @escaping @Sendable (Int) -> Void) async throws -> Data {
			let name = String(address.split(separator: "/").last ?? "")
			let (found, trouble) = held { () -> (Data?, FileTrouble?) in
				_asked.append(name)
				return (_files[name], _trouble)
			}
			await meanwhile?(name)
			if let trouble { throw trouble }
			guard let found else { throw FileTrouble.missing }
			progress(found.count / 2)
			return found
		}

		func network() async -> (isSaving: Bool, isMetered: Bool) { there }

		func digest(_ bytes: Data) -> String { checks.digest(bytes) }
		func isSigned(_ record: Data, by signature: Data, key: String) -> Bool { signature.allSatisfy { $0 == 1 } }
		func inflated(_ stream: Data) throws -> Data { try checks.inflated(stream) }

		/// A packed file of these parts: what a deflate stream says without shortening it.
		static func packed(_ parts: [String]) -> Data {
			let content = Data(parts.map { String($0.utf8.count) }.joined(separator: " ").utf8) + [10] + Data(parts.joined().utf8)
			func small(_ number: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(truncatingIfNeeded: number >> (8 * $0)) }) }
			let block = Data([1]) + small(content.count, 2) + small(~content.count, 2) + content
			return Data([0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 3]) + block + small(0, 4) + small(content.count, 4)
		}

		/// Publishes files in the place of those of the same needs.
		@discardableResult
		func publish(_ sequence: Int, _ files: [(slot: String, day: String, parts: [String])]) throws -> [String] {
			var names: [String] = []
			for file in files {
				let packed = Site.packed(file.parts)
				let digest = checks.digest(packed)
				let slot = file.slot.split(separator: ".").map(String.init)
				let name = "\(file.slot).1.\(digest.prefix(16)).gz"
				entries.removeAll { ($0["kind"] as? String, $0["language"] as? String) == (slot[0], slot[1]) }
				entries.append([
					"kind": slot[0], "language": slot[1], "format": 1, "date": file.day, "release": "language-files-\(sequence)", "file": name,
					"bytes": packed.count, "unpacked": packed.count - 23, "sha256": digest, "content": digest
				])
				change(name, packed)
				names.append(name)
			}
			let list: [String: Any] = ["format": 1, "sequence": sequence, "published": "2026-12-29T20:00:00Z", "files": entries]
			catalog = Data(Data(repeating: 1, count: 64).base64EncodedString().utf8) + [10] + (try JSONSerialization.data(withJSONObject: list))
			change("language-files.txt", catalog)
			return names
		}
	}

	/// The changes a page would have seen.
	private final class Pages: @unchecked Sendable {
		private let lock = NSLock()
		private var seen: [LanguageFiles.Said] = []

		func add(_ said: LanguageFiles.Said) {
			lock.lock()
			seen.append(said)
			lock.unlock()
		}

		var all: [LanguageFiles.Said] {
			lock.lock()
			defer { lock.unlock() }
			return seen
		}
		var last: LanguageFiles.Said { all.last ?? .init() }
	}

	private var root = URL(fileURLWithPath: "/")
	private var folder: URL { root.appendingPathComponent("shared/language-files") }
	private let site = Site()
	private let pages = Pages()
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

	/// A language of four words, the way the dictionaries are written.
	private func words(_ language: String, _ likely: String, refused: String = "darn\n") -> [String] {
		[
			"# words\n@format 1\n@language \(language)\n@frequent\n70\tworld\n@lexicon\nwo\tworlds\n@accents\n@completions\n@end\n",
			"# context\n@format 2\n@language \(language)\n@words\n75:hello \(likely)\n@pairs\nhello\t80:1\n@triples\n@classes\n000000\n@grammar\n00000000\n@end\n",
			refused
		]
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
			("words.en", "2026-12-29", words("en", "there")), ("words.fr", "2026-12-28", words("fr", "ami")),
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
		let newer = try site.publish(2, [("words.en", "2027-01-05", words("en", "everyone"))])[0]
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
		let newer = try site.publish(2, [("words.en", "2027-01-05", words("en", "everyone"))])[0]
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

	/// What an offline application carries serves without a network, and never takes the place of newer words.
	func testAnOfflineApplication() async throws {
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
		// The light one over it keeps them, and takes newer ones.
		await (try files()).follow(choice(["en"]), .needed)
		XCTAssertEqual(try offered("en", after: "the"), ["there"])
		XCTAssertEqual(site.asked, [])
		site.trouble = nil
		try site.publish(2, [("words.en", "2027-01-05", words("en", "everyone"))])
		await (try files()).follow(choice(["en"]), .asked)
		XCTAssertEqual(try offered("en", after: "ever"), ["everyone"])
		let newest = try opened()
		await (try files(carried: carried)).follow(choice(["en"]), .needed)
		XCTAssertEqual(try opened(), newest, "the offline one over it brings back nothing older")
		// A keyboard without a shared folder reads what its application carries.
		XCTAssertEqual(LanguageFiles.served([folder, carried], try policy())["words.en"], newest["words.en"])
		XCTAssertTrue(LanguageFiles.served([carried], try policy()).keys.contains("words.en"))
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
		let newer = try site.publish(2, [("words.en", "2027-01-05", words("en", "everyone"))])[0]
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
