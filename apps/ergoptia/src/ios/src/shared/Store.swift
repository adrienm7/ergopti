// apps/ergoptia/src/ios/src/shared/Store.swift

import ErgoptiDictionary
import Foundation
import KeyboardCore
import os

extension Bundle {
	/// The name of the app and of its keyboard, as the phone shows it.
	static let appName = main.object(forInfoDictionaryKey: "CFBundleDisplayName") as! String

	/// The version and, in parentheses, which build of it this is.
	static let version: String = {
		let said = ["CFBundleShortVersionString", "CFBundleVersion"].map { main.object(forInfoDictionaryKey: $0) as! String }
		return "\(said[0]) (\(said[1]))"
	}()
}

/// The files of the app and of the keyboard. The app writes the settings, the
/// keyboard reads them; what the keyboard learns stays in its own folder,
/// since iOS lets it write nowhere else without full access.
enum Store {
	static let log = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "keyboard")

	/// The folder of the data, which only the keyboard carries: the app reads it there.
	static let resources: URL = {
		let folder = "carried"
		if let own = Bundle.main.url(forResource: folder, withExtension: nil) { return own }
		let plugIns = Bundle.main.builtInPlugInsURL!
		return plugIns.appendingPathComponent("Keyboard.appex").appendingPathComponent(folder)
	}()

	/// The folder of the group the app was signed with; nil when the signature gave it none.
	private static let group: URL? = {
		let declared = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as! String
		var others = Bundle.main.object(forInfoDictionaryKey: SharedGroup.toldKey) as? [String] ?? []
		// An app of the App Store carries no profile.
		if let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") {
			do { others += try SharedGroup.groups(profile: Data(contentsOf: profile)) } catch { log.error("no group read: \(error)") }
		}
		for name in SharedGroup.names(declared: declared, others: others) {
			if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) { return folder }
		}
		log.error("no group among \(others): the keyboard keeps its first settings")
		return nil
	}()

	/// Whether what the app writes reaches the keyboard.
	static var isShared: Bool { group != nil }

	/// Without a group each has a folder of its own: the keyboard, which finds no settings there, types with the first ones.
	private static let shared: URL = group ?? ownFolder

	private static var settingsFile: URL { shared.appendingPathComponent("settings.json") }
	private static var previousFile: URL { shared.appendingPathComponent("settings-before.json") }
	/// The picture behind the keys, which the app writes.
	static var pictureFile: URL { shared.appendingPathComponent("picture.jpg") }
	private static var learnedFile: URL { ownFolder.appendingPathComponent("learned.tsv") }
	private static var addressesFile: URL { ownFolder.appendingPathComponent("addresses.json") }
	/// What the keyboard knows of the user, for the app to list: it writes it only with full access.
	private static var knownFile: URL { shared.appendingPathComponent("known.json") }
	private static var wishesFile: URL { shared.appendingPathComponent("wishes.json") }
	private static var touchesFile: URL { ownFolder.appendingPathComponent("touches.json") }
	private static let statisticsName = "statistics.json"
	private static var statisticsFile: URL { ownFolder.appendingPathComponent(statisticsName) }
	/// The same numbers for the app to show: the keyboard writes them there only with full access.
	private static var sharedStatisticsFile: URL { shared.appendingPathComponent(statisticsName) }
	private static var choicesFile: URL { ownFolder.appendingPathComponent("choices.json") }
	private static var thumbsFile: URL { ownFolder.appendingPathComponent("thumbs.json") }
	private static var emojiUsesFile: URL { ownFolder.appendingPathComponent("emojis.json") }

	private static var heldUsesFile: URL { ownFolder.appendingPathComponent("held.json") }
	private static var emojiTonesFile: URL { ownFolder.appendingPathComponent("tones.json") }

	static let ownFolder: URL = {
		let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
		try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		return folder
	}()

	/// What no backup takes.
	static let apartFolder: URL = {
		let folder = ownFolder.appendingPathComponent("apart")
		try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		return folder
	}()

	static func text(_ path: String) throws -> String {
		try String(contentsOf: resources.appendingPathComponent(path), encoding: .utf8)
	}

	static func data(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path)) }

	/// Whether this is the keyboard: without full access it only reads the files of the app.
	private static let isKeyboard = Bundle.main.bundlePath.hasSuffix(".appex")

	/// A file of the user, or nil without it. A damaged one is set aside, and never stops the keyboard nor the app.
	@discardableResult
	static func kept<Content>(_ file: URL, movesAside: Bool = true, _ parse: (Data) throws -> Content) -> Content? {
		UserFile.read(file, movesAside: movesAside, failed: { error, place in
			// The error may quote what the user typed: iOS hides it in the log of a phone.
			let name = file.lastPathComponent
			log.error("\(name, privacy: .public) cannot be read, now \(place?.lastPathComponent ?? "where it was", privacy: .public): \(error)")
		}, parse)
	}

	private static func json<Content: Decodable>(_ file: URL, _ type: Content.Type, movesAside: Bool = true) -> Content? {
		kept(file, movesAside: movesAside) { try JSONDecoder().decode(type, from: $0) }
	}

	/// Whether the words learned were damaged and set aside.
	static var hasDamagedWords: Bool { !UserFile.aside(learnedFile).isEmpty }
	/// Whether the app just found its settings damaged.
	static var hasDamagedSettings: Bool { !UserFile.aside(settingsFile).isEmpty }

	// ======= Settings =======

	static func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: data("settings.json")) }

	static func settings(_ catalog: SettingsCatalog) throws -> Settings {
		// The keyboard leaves them to the app, which tells the user.
		try kept(settingsFile, movesAside: !isKeyboard) { try Settings(catalog, json: $0) }
			?? SystemBackup.first(catalog, noted: UserDefaults.standard.object(forKey: SystemBackup.row) as? Bool)
	}

	/// The settings as they were before all of them were last replaced at once.
	static func previous(_ catalog: SettingsCatalog) -> Settings? {
		kept(previousFile) { try Settings(catalog, json: $0) }
	}

	static func save(previous: Settings) throws { try previous.encoded().write(to: previousFile, options: .atomic) }

	static func save(_ settings: Settings) throws {
		try settings.encoded().write(to: settingsFile, options: .atomic)
		followBackups(settings)
	}

	/// Asks iOS to take in its backups what the user wants there, and nothing else. It is asked of the folders: a file loses
	/// such a value each time it is written.
	static func followBackups(_ settings: Settings) {
		let isWanted = settings.flag(SystemBackup.row)
		UserDefaults.standard.set(isWanted, forKey: SystemBackup.row)
		var folders: [(SystemBackup.Folder, URL)] = [(.own, ownFolder), (.apart, apartFolder)]
		// Without full access the keyboard may only read the folder of the app, which sees to it.
		if !isKeyboard, let group { folders += [(.group, group), (.again, madeLanguageFiles())] }
		for (folder, place) in folders {
			var (place, values) = (place, URLResourceValues())
			values.isExcludedFromBackup = !folder.isTaken(isWanted)
			do { try place.setResourceValues(values) } catch { log.error("iOS was not told what to back up: \(error)") }
			#if DEBUG
				let read = try? URL(fileURLWithPath: place.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
				let (taken, asked) = (read != true, folder.isTaken(isWanted))
				log.notice("backup.\(folder.rawValue, privacy: .public).\(taken, privacy: .public).\(asked, privacy: .public)")
			#endif
		}
	}

	/// Keeps the picture behind the keys, or removes it.
	static func save(picture: Data?) throws {
		if let picture { return try picture.write(to: pictureFile, options: .atomic) }
		if FileManager.default.fileExists(atPath: pictureFile.path) { try FileManager.default.removeItem(at: pictureFile) }
	}

	/// What the user chose over the keys.
	static func choices() -> Settings.Choices { json(choicesFile, Settings.Choices.self) ?? Settings.Choices() }

	static func save(_ choices: Settings.Choices) throws { try JSONEncoder().encode(choices).write(to: choicesFile, options: .atomic) }

	/// When the settings changed last, so that the keyboard reads them again only then.
	static var settingsDate: Date? { date(settingsFile) }

	static func date(_ file: URL) -> Date? {
		try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
	}

	/// Whether the user has settings of their own yet.
	static var hasSettings: Bool { FileManager.default.fileExists(atPath: settingsFile.path) }

	// ======= Files of the languages =======

	/// Where the app puts them. Without a folder both share, the keyboard sees only those of an offline application.
	static var languageFiles: URL { shared.appendingPathComponent(LanguageFiles.folder) }
	/// The same folder, made when nothing came yet: iOS is told of its backups before anything enters it.
	private static func madeLanguageFiles() -> URL {
		do { try FileManager.default.createDirectory(at: languageFiles, withIntermediateDirectories: true) } catch {
			log.error("no folder for the files of the languages: \(error)")
		}
		return languageFiles
	}

	/// Those an offline application carries, ready for the keyboard; the folder of a light one is empty.
	static let carriedFiles = resources.deletingLastPathComponent().appendingPathComponent(LanguageFiles.folder)
	/// When one of them last came or left, so that the keyboard reads them again only then.
	static var filesDate: Date? { date(languageFiles) }

	static func filePolicy() throws -> FilePolicy { try FilePolicy(json: data("language_files.json")) }

	static func freshWords() throws -> FreshWords { try FreshWords(json: data("fresh_words.json")) }

	/// The folder of what serves each need, by « words.fr ».
	static func served(_ policy: FilePolicy) -> [String: URL] { LanguageFiles.served([languageFiles, carriedFiles], policy) }

	static func served() throws -> [String: URL] { served(try filePolicy()) }

	/// Whether the application carries files of its own.
	static func isOffline(_ policy: FilePolicy) -> Bool { !LanguageFiles.served([carriedFiles], policy).isEmpty }

	/// A part of a file, mapped: the keyboard reads of it only what it needs.
	private static func part(_ folder: URL, _ name: String) throws -> Data {
		try Data(contentsOf: folder.appendingPathComponent(name), options: .alwaysMapped)
	}

	private static func part(_ folder: URL, text name: String) throws -> String { String(decoding: try part(folder, name), as: UTF8.self) }

	/// Reads what came apart from the application. Unreadable, it counts as still to come: the keyboard writes all the same.
	private static func came<Value>(_ what: String, _ read: () throws -> Value?) -> Value? {
		do { return try read() } catch {
			log.error("\(what, privacy: .public) that came: \(error, privacy: .public)")
			return nil
		}
	}

	private static let (allLayouts, emojiNames) = ("layouts.all", "emoji-names.all")

	// ======= Layouts =======

	/// The layouts the user imported, which the app writes and the keyboard reads.
	private static var ownLayouts: URL { shared.appendingPathComponent("layouts") }

	static func isOwn(_ id: String) -> Bool { id.hasPrefix(Backup.ownLayout) }

	/// - Parameter settings: Those that hold the keys the user changed in it.
	static func layout(_ id: String, _ settings: Settings) throws -> Layout {
		try layout(id).changed(settings.ownKeys(id)).braille(settings.text("brailleCode")) { try data("braille/\($0).json") }
	}

	/// The layout to type with: that of the settings, or the usual one when its file is damaged or gone.
	static func typed(_ settings: Settings) throws -> Layout {
		do { return try layout(settings.layout, settings) } catch {
			log.error("the layout \(settings.layout, privacy: .public) cannot be read: \(error)")
			return try layout(Settings.usualLayout)
		}
	}

	/// A layout as its file has it.
	static func layout(_ id: String) throws -> Layout {
		if isOwn(id) { return try Layout(id: id, json: Data(contentsOf: ownLayouts.appendingPathComponent("\(id).json"))) }
		if let usual = try usualLayout(id) { return usual }
		if let folder = try served()[allLayouts], let other = came("layouts", { try Layout(id: id, among: part(folder, "packs")) }) { return other }
		// Its file is still to come: the keys write with ours meanwhile.
		log.notice("layout \(id, privacy: .public) is still to come")
		guard let ours = try usualLayout(id, as: Settings.usualLayout) else { throw KeyboardDataError("no layout \(Settings.usualLayout)") }
		return ours
	}

	/// A layout the application carries, which has one file for each first letter; nil for another one.
	private static func usualLayout(_ id: String, as other: String? = nil) throws -> Layout? {
		let file = resources.appendingPathComponent("layouts/\((other ?? id).prefix(1)).txt")
		guard FileManager.default.fileExists(atPath: file.path) else { return nil }
		return try Layout(id: id, as: other, among: Data(contentsOf: file, options: .alwaysMapped))
	}

	static func remove(layout id: String) throws {
		precondition(isOwn(id), "\(id) is of the library")
		try FileManager.default.removeItem(at: ownLayouts.appendingPathComponent("\(id).json"))
	}

	/// The files of the imported layouts, by name.
	static func importedLayouts() throws -> [String: Data] {
		guard FileManager.default.fileExists(atPath: ownLayouts.path) else { return [:] }
		let files = try FileManager.default.contentsOfDirectory(at: ownLayouts, includingPropertiesForKeys: nil)
		return try Dictionary(
			uniqueKeysWithValues: files.filter { $0.pathExtension == "json" }.map { ($0.deletingPathExtension().lastPathComponent, try Data(contentsOf: $0)) })
	}

	static func save(layouts: [String: Data]) throws {
		try FileManager.default.createDirectory(at: ownLayouts, withIntermediateDirectories: true)
		for (id, file) in layouts { try file.write(to: ownLayouts.appendingPathComponent("\(id).json"), options: .atomic) }
	}

	/// The layouts of the library, then those the user imported, which count as French ones as on Android.
	static func layouts() throws -> [LayoutItem] {
		var known = Set<String>()
		// The application's own come first: it reads those in its place, whatever the file says of them.
		let library = try ([data("index.json")] + [served()[allLayouts]].compactMap { try $0.map { try part($0, "index") } })
			.flatMap { try JSONDecoder().decode([[String]].self, from: $0) }.filter { known.insert($0[0]).inserted }
			.map { LayoutItem(id: $0[0], name: $0[1], language: $0[2], source: $0[3]) }
		return try library + importedLayouts().keys.sorted().compactMap { id in
			let file = ownLayouts.appendingPathComponent("\(id).json")
			let layout = kept(file, movesAside: !isKeyboard) { try Layout(id: id, json: $0) }
			return layout.map { LayoutItem(id: id, name: $0.name, language: "fr", source: "Importée") }
		}
	}

	static func scores() throws -> LayoutScores {
		try LayoutScores(tsv: served()[allLayouts].map { try part($0, text: "scores") } ?? text("scores.tsv"))
	}

	static func boards() throws -> [String: [Board.Column]] {
		try JSONDecoder().decode([String: [String]].self, from: data("boards.json")).mapValues {
			try $0.map(Board.Column.init)
		}
	}

	// ======= Words and hotstrings =======

	/// The families the app carries, in the order that decides between equals.
	static func families() throws -> [SettingsCatalog.Family] {
		try JSONDecoder().decode([SettingsCatalog.Family].self, from: data("families.json"))
	}

	static func hotstrings(_ settings: Settings) throws -> Hotstrings {
		let hotstrings = Hotstrings()
		for own in settings.hotstrings {
			let isImmediate = own.trigger.hasSuffix(Hotstrings.magic)
			hotstrings.add(
				own.trigger, own.output, isImmediate ? [.wordStart, .immediate] : .wordStart, priority: Hotstrings.ownPriority)
		}
		let served = try served()
		var read: [String: [String: String]] = [:]
		for family in try families() where settings.isOn(family) {
			guard let language = family.language else {
				try hotstrings.add(lines: text("hotstrings/\(family.id).tsv"))
				continue
			}
			// Still to come, it brings none.
			guard let folder = served["hotstrings.\(language)"] else { continue }
			let all = read[language] ?? came("hotstrings", { try Hotstrings.families(part(folder, text: "families")) }) ?? [:]
			read[language] = all
			if let lines = all[family.id] { try hotstrings.add(lines: lines) }
		}
		return hotstrings
	}

	/// What the files of the languages have to follow: the words the user writes, and the hotstrings that are on.
	static func choice(_ settings: Settings, _ catalog: SettingsCatalog, _ families: [SettingsCatalog.Family]) -> LanguageFiles.Choice {
		var hotstrings: [String] = []
		for language in families.filter(settings.isOn).compactMap(\.language) where !hotstrings.contains(language) { hotstrings.append(language) }
		return .init(words: settings.written(catalog), hotstrings: hotstrings, isAutomatic: settings.flag("freshWords"))
	}

	/// The signs that go around a selection.
	static func wraps() throws -> Wraps { try Wraps(json: data("wraps.json")) }

	/// The characters that decide of the space after a hotstring or a word of the bar.
	static func spaces() throws -> AutomaticSpace { try AutomaticSpace(json: data("magic_key_space.json")) }

	/// The rules of typing that both phones share.
	static func rules() throws -> TypingRules { try TypingRules(json: data("typing.json")) }

	static func words(_ settings: Settings, _ catalog: SettingsCatalog) throws -> WordService {
		let served = try served()
		// Those whose words are still to come offer none.
		let written = settings.written(catalog).filter { served["words.\($0)"] != nil }
		let words = try came("words") { try Store.words(settings, written, served) } ?? Store.words(settings, [], served)
		// The words learned, but for those the user asked to forget since they were written.
		forget(learnedFile, asked: settings.forgotten)
		kept(learnedFile) { try words.remember(UserFile.text($0)) }
		words.fulfil(wishes(settings, since: learnedFile).filter { !Addresses.isAddress($0.key) })
		return words
	}

	/// - Parameter written: The languages the user writes whose words are here.
	private static func words(_ settings: Settings, _ written: [String], _ served: [String: URL]) throws -> WordService {
		func folder(_ language: String) -> URL { served["words.\(language)"]! }
		func files(_ languages: [String], _ name: String) throws -> [WordFile] {
			try languages.map { try WordFile(path: folder($0).appendingPathComponent(name).path) }
		}
		return try WordService(
			charset: text("words/charset.txt"), rules: text("words/context.toml"), images: files(written, LanguageFile.image),
			trees: files(settings.flag("glideWords") ? written : [], LanguageFile.tree),
			offered: Set(written), strength: settings.choice("wordsBold"), grammar: settings.flag("grammar"),
			learnedAfter: settings.number("learnTimes"),
			learned: "",
			manners: WordService.Manners(
				settings, languages: written, phone: Locale.preferredLanguages, typing: text("typing.json"),
				refused: { try part(folder($0), text: "refused") }))
	}

	/// Forgets a file written before the user asked to, and its damaged versions.
	static func forget(_ file: URL, asked: Date?) {
		guard let asked else { return }
		do { try UserFile.forget(file, writtenBy: asked) } catch { log.error("\(file.lastPathComponent, privacy: .public) is not forgotten: \(error)") }
	}

	static func save(learned: String) throws { try Data(learned.utf8).write(to: learnedFile, options: .atomic) }

	/// What the user asked in the app of the words and of the addresses, one by one.
	static func wishes() -> [String: Wish] { json(wishesFile, [String: Wish].self, movesAside: !isKeyboard) ?? [:] }

	static func save(_ wishes: [String: Wish]) throws { try JSONEncoder().encode(wishes).write(to: wishesFile, options: .atomic) }

	/// When something was last asked, so that the keyboard reads the words again only then.
	static var wishesDate: Date? { date(wishesFile) }

	/// Those asked since the keyboard wrote a file, which it has not done yet.
	private static func wishes(_ settings: Settings, since file: URL) -> [String: Wish] {
		Wish.left(wishes(), since: date(file), forgotten: file == learnedFile ? settings.forgotten : settings.forgottenAddresses)
	}

	/// Which words the user may add.
	static func learnedRules() throws -> LearnedRules { try LearnedRules(charset: text("words/charset.txt"), rules: text("words/context.toml")) }

	static func addresses(_ settings: Settings) throws -> Addresses {
		forget(addressesFile, asked: settings.forgottenAddresses)
		var addresses = try Addresses(json(addressesFile, [String].self) ?? [], rules: Addresses.Rules(json: data("mail.json")))
		// An address can only be forgotten one by one: it is learned by typing it.
		for address in wishes(settings, since: addressesFile).keys where Addresses.isAddress(address) { addresses.forget(address) }
		return addresses
	}

	static func save(_ addresses: Addresses) throws { try JSONEncoder().encode(addresses.all).write(to: addressesFile, options: .atomic) }

	/// Where the fingers fall, unless the user asked to forget it since it was written.
	static func touches(_ settings: Settings) -> Data? {
		forget(touchesFile, asked: settings.forgottenTouches)
		return kept(touchesFile, Aims.checked)
	}

	static func save(touches: Data) throws { try touches.write(to: touchesFile, options: .atomic) }

	/// Where each thumb goes on the big keys, forgotten with the words learned.
	static func thumbs(_ settings: Settings) -> Thumbs {
		forget(thumbsFile, asked: settings.forgotten)
		return json(thumbsFile, Thumbs.self) ?? Thumbs()
	}

	static func save(_ thumbs: Thumbs) throws { try JSONEncoder().encode(thumbs).write(to: thumbsFile, options: .atomic) }

	/// What the keyboard learned from the user.
	struct Known: Codable {
		var words: [LearnedWord] = []
		var banned: [String] = []
		var addresses: [String] = []
		/// Whether the words learned before were damaged and set aside; nil from an earlier version.
		var isDamaged: Bool?
	}

	static func save(_ known: Known) throws { try JSONEncoder().encode(known).write(to: knownFile, options: .atomic) }

	/// What the keyboard wrote last for the app, and when; nil when it never could, or when that was another version of it,
	/// which the next closing of the keyboard replaces.
	static func known() -> (known: Known, date: Date)? {
		guard let written = date(knownFile) else { return nil }
		return json(knownFile, Known.self, movesAside: false).map { ($0, written) }
	}

	// ======= Statistics =======

	static func statisticsRules() throws -> StatisticsRules { try StatisticsRules(json: data("statistics.json")) }

	/// What was typed each day, none of it when the user asked to erase it since it was written.
	static func statistics(_ settings: Settings) -> Statistics {
		forget(statisticsFile, asked: settings.forgottenStatistics)
		return json(statisticsFile, Statistics.self) ?? Statistics()
	}

	static func save(_ statistics: Statistics, isShared: Bool) throws {
		let json = try JSONEncoder().encode(statistics)
		try json.write(to: statisticsFile, options: .atomic)
		if isShared { try json.write(to: sharedStatisticsFile, options: .atomic) }
	}

	/// What the keyboard gave the app last, and when; nil when it never could. It is a copy: the keyboard writes it again.
	static func sharedStatistics() -> (statistics: Statistics, date: Date)? {
		guard let written = date(sharedStatisticsFile) else { return nil }
		return json(sharedStatisticsFile, Statistics.self, movesAside: false).map { ($0, written) }
	}

	static func forgetSharedStatistics() throws {
		if FileManager.default.fileExists(atPath: sharedStatisticsFile.path) {
			try FileManager.default.removeItem(at: sharedStatisticsFile)
		}
	}

	// ======= Pages =======

	/// Every emoji, its words left in their file.
	static func emojis() throws -> Emojis {
		// The names follow the order of their own list.
		let named = try served()[emojiNames].flatMap { folder in
			came("emojis") { try Emojis(list: part(folder, text: "list"), names: part(folder, "names")) }
		}
		return try named ?? Emojis(list: text("emoji-list.txt"), names: nil)
	}

	static func emojiTexts() throws -> Emojis.Texts { try Emojis.Texts(json: data("emoji.json")) }

	/// The skin tone last chosen for each emoji.
	static func emojiTones() -> [String: String] { json(emojiTonesFile, [String: String].self) ?? [:] }

	static func save(emojiTones: [String: String]) throws {
		try JSONEncoder().encode(emojiTones).write(to: emojiTonesFile, options: .atomic)
	}

	static func heldUses() -> HeldUses { json(heldUsesFile, HeldUses.self) ?? HeldUses() }

	static func save(_ uses: HeldUses) throws { try JSONEncoder().encode(uses).write(to: heldUsesFile, options: .atomic) }

	static func emojiUses() -> [String: Double] { json(emojiUsesFile, [String: Double].self) ?? [:] }

	static func save(emojiUses: [String: Double]) throws {
		try JSONEncoder().encode(emojiUses).write(to: emojiUsesFile, options: .atomic)
	}
}
