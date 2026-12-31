// apps/ergoptia/src/ios/src/core/KeyboardFiles.swift

import ErgoptiDictionary
import Foundation

/// The files of the user. The app writes the settings, the keyboard reads them; what the keyboard learns stays in its own
/// folder, since iOS lets it write nowhere else without full access.
public struct KeyboardFiles: Sendable {
	/// Told what could not be read, and why. The reason may quote what the user typed: it is no text for everyone.
	public typealias Said = @Sendable (_ what: String, _ why: String?) -> Void

	public let carried: Carried
	/// The folder both the app and the keyboard read.
	private let shared: URL
	/// The one only this program reads.
	public let own: URL
	/// What no backup takes.
	public let apart: URL
	/// Whether this is the keyboard: without full access it only reads the files of the app.
	private let isKeyboard: Bool
	private let backups: SystemBackup.Phone
	private let log: Said

	/// - Parameter shared: The same as `own` when iOS gives none.
	public init(carried: Carried, shared: URL, own: URL, isKeyboard: Bool, backups: SystemBackup.Phone, said: @escaping Said) {
		(self.carried, self.shared, self.own, self.isKeyboard, self.backups, self.log) = (carried, shared, own, isKeyboard, backups, said)
		apart = own.appendingPathComponent("apart")
	}

	private var settingsFile: URL { shared.appendingPathComponent("settings.json") }
	private var previousFile: URL { shared.appendingPathComponent("settings-before.json") }
	/// The picture behind the keys, which the app writes.
	public var pictureFile: URL { shared.appendingPathComponent("picture.jpg") }
	private var learnedFile: URL { own.appendingPathComponent("learned.tsv") }
	private var addressesFile: URL { own.appendingPathComponent("addresses.json") }
	/// What the keyboard knows of the user, for the app to list: it writes it only with full access.
	private var knownFile: URL { shared.appendingPathComponent("known.json") }
	private var wishesFile: URL { shared.appendingPathComponent("wishes.json") }
	private var touchesFile: URL { own.appendingPathComponent("touches.json") }
	private static let statisticsName = "statistics.json"
	private var statisticsFile: URL { own.appendingPathComponent(KeyboardFiles.statisticsName) }
	/// The same numbers for the app to show: the keyboard writes them there only with full access.
	private var sharedStatisticsFile: URL { shared.appendingPathComponent(KeyboardFiles.statisticsName) }
	private var choicesFile: URL { own.appendingPathComponent("choices.json") }
	private var thumbsFile: URL { own.appendingPathComponent("thumbs.json") }
	private var emojiUsesFile: URL { own.appendingPathComponent("emojis.json") }
	private var heldUsesFile: URL { own.appendingPathComponent("held.json") }
	private var emojiTonesFile: URL { own.appendingPathComponent("tones.json") }

	// ======= Reading and writing =======

	/// A file of the user, or nil without it. A damaged one is set aside, and never stops the keyboard nor the app.
	@discardableResult
	public func kept<Content>(_ file: URL, movesAside: Bool = true, _ parse: (Data) throws -> Content) -> Content? {
		UserFile.read(file, movesAside: movesAside, failed: { error, place in
			log("\(file.lastPathComponent) cannot be read, now \(place?.lastPathComponent ?? "where it was")", "\(error)")
		}, parse)
	}

	private func json<Content: Decodable>(_ file: URL, _ type: Content.Type, movesAside: Bool = true) -> Content? {
		kept(file, movesAside: movesAside) { try JSONDecoder().decode(type, from: $0) }
	}

	private func write(_ content: some Encodable, _ file: URL) throws { try JSONEncoder().encode(content).write(to: file, options: .atomic) }

	private func date(_ file: URL) -> Date? {
		try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
	}

	private func remove(_ file: URL) throws {
		if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
	}

	/// Forgets a file written before the user asked to, and its damaged versions.
	public func forget(_ file: URL, asked: Date?) {
		guard let asked else { return }
		do { try UserFile.forget(file, writtenBy: asked) } catch { log("\(file.lastPathComponent) is not forgotten", "\(error)") }
	}

	/// The same for its damaged versions alone.
	func forgetAside(_ file: URL, asked: Date?) {
		guard let asked else { return }
		do { try UserFile.forgetAside(file, writtenBy: asked) } catch { log("a damaged \(file.lastPathComponent) is not forgotten", "\(error)") }
	}

	/// Whether the words learned were damaged and set aside.
	public var hasDamagedWords: Bool { !UserFile.aside(learnedFile).isEmpty }
	/// Whether the app just found its settings damaged.
	public var hasDamagedSettings: Bool { !UserFile.aside(settingsFile).isEmpty }

	// ======= Settings =======

	public func settings(_ catalog: SettingsCatalog) throws -> Settings {
		// The keyboard leaves them to the app, which tells the user.
		try kept(settingsFile, movesAside: !isKeyboard) { try Settings(catalog, json: $0) }
			?? SystemBackup.first(catalog, noted: backups.noted())
	}

	public func save(_ settings: Settings) throws {
		try settings.encoded().write(to: settingsFile, options: .atomic)
		followBackups(settings)
	}

	/// Asks iOS to take in its backups what the user wants there, and nothing else.
	public func followBackups(_ settings: Settings) {
		let isWanted = settings.flag(SystemBackup.row)
		backups.note(isWanted)
		var folders: [(SystemBackup.Folder, URL)] = [(.own, own), (.apart, apart)]
		// Without full access the keyboard may only read the folder of the app, which sees to it.
		if !isKeyboard, shared != own { folders.append((.group, shared)) }
		for (folder, place) in folders { backups.take(folder, place, folder.isTaken(isWanted)) }
	}

	/// When the settings changed last, so that the keyboard reads them again only then.
	public var settingsDate: Date? { date(settingsFile) }

	/// The settings as they were before all of them were last replaced at once.
	public func previous(_ catalog: SettingsCatalog) -> Settings? { kept(previousFile) { try Settings(catalog, json: $0) } }

	public func save(previous: Settings) throws { try previous.encoded().write(to: previousFile, options: .atomic) }

	/// Keeps the picture behind the keys, or removes it.
	public func save(picture: Data?) throws {
		if let picture { try picture.write(to: pictureFile, options: .atomic) } else { try remove(pictureFile) }
	}

	/// When the picture changed last.
	public var pictureDate: Date? { date(pictureFile) }

	/// What the user chose over the keys.
	public func choices() -> Settings.Choices { json(choicesFile, Settings.Choices.self) ?? Settings.Choices() }

	public func save(_ choices: Settings.Choices) throws { try write(choices, choicesFile) }

	// ======= Layouts =======

	/// The layouts the user imported, which the app writes and the keyboard reads.
	private var ownLayouts: URL { shared.appendingPathComponent("layouts") }

	private func ownLayout(_ id: String) -> URL { ownLayouts.appendingPathComponent("\(id).json") }

	public static func isOwn(_ id: String) -> Bool { id.hasPrefix(Backup.ownLayout) }

	/// - Parameter settings: Those that hold the keys the user changed in it.
	public func layout(_ id: String, _ settings: Settings) throws -> Layout {
		try carried.layout(id, settings, own: KeyboardFiles.isOwn(id) ? layout(id) : nil)
	}

	/// The layout to type with: that of the settings, or the usual one when its file is damaged or gone.
	public func typed(_ settings: Settings) throws -> Layout {
		do { return try layout(settings.layout, settings) } catch {
			log("the layout \(settings.layout) cannot be read", "\(error)")
			return try layout(Settings.usualLayout)
		}
	}

	/// A layout as its file has it; the usual one in place of an imported one whose file is gone or damaged.
	public func layout(_ id: String) throws -> Layout {
		guard KeyboardFiles.isOwn(id) else { return try Layout(id: id, json: carried.data("layouts/\(id).json")) }
		if let own = kept(ownLayout(id), movesAside: !isKeyboard, { try Layout(id: id, json: $0) }) { return own }
		log("the imported layout cannot be read, the usual one stands in for it", nil)
		return try layout(Settings.usualLayout)
	}

	public func remove(layout id: String) throws {
		try FileManager.default.removeItem(at: ownLayout(id))
	}

	/// The files of the imported layouts, by name.
	public func importedLayouts() throws -> [String: Data] {
		guard FileManager.default.fileExists(atPath: ownLayouts.path) else { return [:] }
		let files = try FileManager.default.contentsOfDirectory(at: ownLayouts, includingPropertiesForKeys: nil)
		return try Dictionary(
			uniqueKeysWithValues: files.filter { $0.pathExtension == "json" }.map { ($0.deletingPathExtension().lastPathComponent, try Data(contentsOf: $0)) })
	}

	public func save(layouts: [String: Data]) throws {
		try FileManager.default.createDirectory(at: ownLayouts, withIntermediateDirectories: true)
		for (id, file) in layouts { try file.write(to: ownLayout(id), options: .atomic) }
	}

	/// The layouts of the library, then those the user imported, which count as French ones as on Android.
	public func layouts() throws -> [LayoutItem] {
		let library = try JSONDecoder().decode([[String]].self, from: carried.data("index.json")).map {
			LayoutItem(id: $0[0], name: $0[1], language: $0[2], source: $0[3])
		}
		return try library + importedLayouts().keys.sorted().compactMap { id in
			let layout = kept(ownLayout(id), movesAside: !isKeyboard) { try Layout(id: id, json: $0) }
			return layout.map { LayoutItem(id: id, name: $0.name, language: "fr", source: "Importée") }
		}
	}

	// ======= Words and addresses =======

	/// - Parameter phone: The languages of the phone, as iOS lists them.
	public func words(_ settings: Settings, phone: [String]) throws -> WordService {
		let words = try carried.words(settings, phone: phone)
		// The words learned, but for those the user asked to forget since they were written.
		forget(learnedFile, asked: settings.forgotten)
		kept(learnedFile) { try words.remember(UserFile.text($0)) }
		words.fulfil(wishes(since: learnedFile, forgotten: settings.forgotten).filter { !Addresses.isAddress($0.key) })
		return words
	}

	public func save(learned: String) throws { try Data(learned.utf8).write(to: learnedFile, options: .atomic) }

	/// What the user asked in the app of the words and of the addresses, one by one.
	public func wishes() -> [String: Wish] { json(wishesFile, [String: Wish].self, movesAside: !isKeyboard) ?? [:] }

	public func save(_ wishes: [String: Wish]) throws { try write(wishes, wishesFile) }

	/// When something was last asked, so that the keyboard reads the words again only then.
	public var wishesDate: Date? { date(wishesFile) }

	/// Those asked since the keyboard wrote a file, which it has not done yet.
	private func wishes(since file: URL, forgotten: Date?) -> [String: Wish] { Wish.left(wishes(), since: date(file), forgotten: forgotten) }

	/// Which words the user may add.
	public func learnedRules() throws -> LearnedRules {
		try LearnedRules(charset: carried.text("words/charset.txt"), rules: carried.text("words/context.toml"))
	}

	public func addresses(_ settings: Settings) throws -> Addresses {
		forget(addressesFile, asked: settings.forgottenAddresses)
		var addresses = try Addresses(json(addressesFile, [String].self) ?? [], rules: Addresses.Rules(json: carried.data("mail.json")))
		// An address can only be forgotten one by one: it is learned by typing it.
		for address in wishes(since: addressesFile, forgotten: settings.forgottenAddresses).keys where Addresses.isAddress(address) {
			addresses.forget(address)
		}
		return addresses
	}

	public func save(_ addresses: Addresses) throws { try write(addresses.all, addressesFile) }

	public func save(_ known: LearnedBook.Known) throws { try write(known, knownFile) }

	/// What the keyboard wrote last for the app, and when; nil when it never could, or when that was another version of it,
	/// which the next closing of the keyboard replaces.
	public func known() -> (known: LearnedBook.Known, date: Date)? {
		guard let written = date(knownFile) else { return nil }
		return json(knownFile, LearnedBook.Known.self, movesAside: false).map { ($0, written) }
	}

	// ======= Fingers =======

	/// Where the fingers fall, unless the user asked to forget it since it was written.
	public func touches(_ settings: Settings) -> Data? {
		forget(touchesFile, asked: settings.forgottenTouches)
		return kept(touchesFile, Aims.checked)
	}

	public func save(touches: Data) throws { try touches.write(to: touchesFile, options: .atomic) }

	/// Where each thumb goes on the big keys, forgotten with the words learned.
	public func thumbs(_ settings: Settings) -> Thumbs {
		forget(thumbsFile, asked: settings.forgotten)
		return json(thumbsFile, Thumbs.self) ?? Thumbs()
	}

	public func save(_ thumbs: Thumbs) throws { try write(thumbs, thumbsFile) }

	// ======= Statistics =======

	/// What was typed each day, none of it when the user asked to erase it since it was written.
	public func statistics(_ settings: Settings) -> Statistics {
		forget(statisticsFile, asked: settings.forgottenStatistics)
		return json(statisticsFile, Statistics.self) ?? Statistics()
	}

	public func save(_ statistics: Statistics, isShared: Bool) throws {
		try write(statistics, statisticsFile)
		if isShared { try write(statistics, sharedStatisticsFile) }
	}

	/// What the keyboard gave the app last, and when; nil when it never could. It is a copy: the keyboard writes it again.
	public func sharedStatistics() -> (statistics: Statistics, date: Date)? {
		guard let written = date(sharedStatisticsFile) else { return nil }
		return json(sharedStatisticsFile, Statistics.self, movesAside: false).map { ($0, written) }
	}

	public func forgetSharedStatistics() throws { try remove(sharedStatisticsFile) }

	// ======= Pages =======

	/// Every emoji, its words left in their file.
	public func emojis() throws -> Emojis {
		try Emojis(
			list: carried.text("emoji-list.txt"),
			words: Data(contentsOf: carried.folder.appendingPathComponent("emoji-words.txt"), options: .alwaysMapped))
	}

	/// The skin tone last chosen for each emoji.
	public func emojiTones() -> [String: String] { json(emojiTonesFile, [String: String].self) ?? [:] }

	public func save(emojiTones: [String: String]) throws { try write(emojiTones, emojiTonesFile) }

	public func emojiUses() -> [String: Double] { json(emojiUsesFile, [String: Double].self) ?? [:] }

	public func save(emojiUses: [String: Double]) throws { try write(emojiUses, emojiUsesFile) }

	public func heldUses() -> HeldUses { json(heldUsesFile, HeldUses.self) ?? HeldUses() }

	public func save(_ uses: HeldUses) throws { try write(uses, heldUsesFile) }
}
