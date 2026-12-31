// apps/ergoptia/src/ios/src/app/KeyboardApp.swift

import KeyboardCore
import SwiftUI

@main
struct KeyboardApp: App {
	@StateObject private var model = AppModel()

	var body: some Scene {
		WindowGroup { HomeView().environmentObject(model) }
	}
}

/// The settings as the pages change them: each change is saved at once, and the keyboard reads it when it opens.
@MainActor
final class AppModel: ObservableObject {
	let catalog: SettingsCatalog
	@Published var layouts: [LayoutItem]
	let scores: LayoutScores
	let families: [SettingsCatalog.Family]
	let finder: SettingsFinder
	/// What the keyboard learned from the user, and when it said so.
	private(set) var known: (known: Store.Known, date: Date)?
	/// What the keyboard counted, and when it said so.
	@Published var counted: (statistics: Statistics, date: Date)?
	let statisticsRules: StatisticsRules
	@Published var settings: Settings {
		didSet {
			do { try Store.save(settings) } catch { problem = "Réglage non enregistré : \(error.localizedDescription)" }
		}
	}
	/// What was asked of the words and of the addresses learned, which the keyboard does when it opens.
	@Published var wishes: [String: Wish] {
		didSet {
			do { try Store.save(wishes) } catch { problem = "Demande non enregistrée : \(error.localizedDescription)" }
		}
	}
	/// Which words may be added by hand.
	let learnedRules: LearnedRules
	@Published var problem: String?
	/// The settings the user is asked about before they take the place of those in force.
	@Published var replacement: Replacement?
	/// Those before the last replacement, nil before the first one.
	@Published var previous: Settings?
	/// What was last asked of the learned words, to take it back.
	@Published var done: Done?
	/// The page of the Lab to show, or nil.
	@Published var layoutPage: LayoutPage.Opening?
	/// The layout removed last, to bring it back.
	@Published var removed: Removed?
	/// What went well and is worth a word.
	@Published var notice: String?
	/// The way to show the keyboard whose sizes the pages change and the preview draws: that of the screen at first.
	@Published var mode: Mode
	/// The screen the app is on, which folding or turning the phone changes under it.
	@Published private(set) var screen: Screen

	init() {
		KeyboardWatch.begin()
		do {
			catalog = try Store.catalog()
			layouts = try Store.layouts()
			scores = try Store.scores()
			families = try Store.families()
			finder = AppModel.finder(catalog, families)
			known = Store.known()
			let wasDamaged = Store.hasDamagedSettings
			learnedRules = try Store.learnedRules()
			// Those the keyboard has done are of no more use.
			wishes = Wish.left(Store.wishes(), since: known?.date, forgotten: nil)
			(counted, statisticsRules) = (Store.sharedStatistics(), try Store.statisticsRules())
			var settings = try Store.settings(catalog)
			// A page that was closed with the app tries nothing any more.
			try Store.save(nil as Trial?)
			#if DEBUG || MEASURED
				if let asked = try AppModel.asked(by: ProcessInfo.processInfo.arguments, catalog) { settings.replace(by: asked) }
				try Store.save(settings)
				// iOS reads « -slower 3 » as a setting of the app.
				let slower = UserDefaults.standard.double(forKey: "slower")
				try Store.save(slower: slower > 0 ? slower : 1)
				if !settings.text("back").isEmpty { try AppModel.paintPicture() }
			#endif
			settings = AppModel.moved(settings)
			layouts = try Store.layouts()
			Store.followBackups(settings)
			previous = Store.previous(catalog)
			self.settings = settings
			let size = UIScreen.main.bounds.size
			let screen = Screen(width: size.width, height: size.height)
			self.screen = screen
			mode = screen.mode(isSplit: settings.flag("split"))
			if Store.hasDamagedSettings, !wasDamaged {
				problem = Texts.Settings.damaged
			}
		} catch {
			fatalError("the app cannot read its data: \(error)")
		}
	}

	#if DEBUG || MEASURED
		/// The settings a test asks for, « -settings » and what a file of settings holds; nil without it.
		/// They replace those of before as an import does, so that what a test chose over the keys ends with it.
		private static func asked(by arguments: [String], _ catalog: SettingsCatalog) throws -> Settings? {
			guard let at = arguments.firstIndex(of: "-settings"), at + 1 < arguments.count else { return nil }
			return try Settings(catalog, json: Data(arguments[at + 1].utf8))
		}

		/// A picture behind the keys for the tests, as large as a photo, light at one side and dark at the other.
		private static func paintPicture() throws {
			let size = CGSize(width: 3000, height: 2000)
			let format = UIGraphicsImageRendererFormat()
			format.scale = 1
			let photo = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { context in
				let colors = [UIColor.white.cgColor, UIColor.orange.cgColor, UIColor.purple.cgColor, UIColor.black.cgColor] as CFArray
				guard let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: nil) else { return }
				context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
			}
			try Store.save(picture: GroundView.prepared(photo))
		}
	#endif

	/// Follows the screen. A phone that was folded or opened shows another keyboard, so the pages change the sizes of that
	/// one; a phone that was only turned leaves the way the user picked.
	func stand(on screen: Screen) {
		guard screen != self.screen else { return }
		let isOther = screen.isUnfolded != self.screen.isUnfolded
		self.screen = screen
		if isOther { mode = screen.mode(isSplit: settings.flag("split")) }
	}

	var layoutName: String { name(ofLayout: settings.layout) }

	// ======= Layouts of the user's own =======

	/// What a layout that was removed takes to come back.
	struct Removed {
		fileprivate let id: String
		let name: String
		fileprivate let file: Data
		fileprivate let settings: Settings
	}

	/// The settings once the keys the versions before changed over a layout are in one of the user's.
	static func moved(_ settings: Settings) -> Settings {
		do {
			let files = try Store.importedLayouts()
			let names = try files.map { try Layout(id: $0.key, json: $0.value).name }
			let known = Set(try Store.layouts().map(\.id))
			let moved = try Personal.moved(settings, own: files, names: names, least: Store.appPages().leastKeys) { id in
				known.contains(id) ? try Store.layout(id) : nil
			}
			guard let moved else { return settings }
			try Store.save(layouts: moved.layouts)
			try Store.save(moved.settings)
			return moved.settings
		} catch {
			// A phone without room keeps them as they are, and tries again the next time.
			Store.log.error("the changed keys stay over their layout: \(error)")
			return settings
		}
	}

	/// The layout a layout of the user was made from, or nil: none, or one this version no longer has.
	func origin(of id: String) -> LayoutItem? {
		guard Store.isOwn(id), let from = try? Store.layout(id).from else { return nil }
		return layouts.first { $0.id == from }
	}

	/// The layout to change in the place of the one in use: itself when it is of the user, or a new one, used from now on.
	private func personal() throws -> String {
		let id = settings.layout
		let layout = try Store.layout(id, settings)
		// The big keys and the boards of signals have no key to change.
		if Store.isOwn(id) || layout.big != nil { return id }
		let own = try OwnLayout(
			copy: layout, named: Personal.name(layout.name) { isTaken($0) }, from: id, held: settings.held(id), least: Store.appPages().leastKeys)
		_ = try keep(own)
		guard let made = ownLayouts.first(where: { $0.name == own.name }) else { throw KeyboardDataError(Texts.OwnLayouts.gone) }
		settings.layout = made.id
		notice = Texts.OwnLayouts.made.with("name", made.name)
		return made.id
	}

	/// Changes a key of the layout in use, or of the one made from it.
	/// - Parameter values: What it writes, level by level; nil gives back what the original writes.
	func change(key code: String, to values: [String?]?) {
		changing {
			let id = try personal()
			guard let file = try Store.importedLayouts()[id] else { throw KeyboardDataError(Texts.OwnLayouts.gone) }
			let first = try origin(of: id).map { try Store.layout($0.id) }
			try Store.save(layouts: [id: Personal.file(file, changing: code, to: values ?? first?.rows[code])])
		}
	}

	/// Gives every key of a layout of the user what its original writes.
	func resetKeys(of id: String) {
		changing {
			guard let file = try Store.importedLayouts()[id], let first = origin(of: id) else { throw KeyboardDataError(Texts.OwnLayouts.gone) }
			try Store.save(layouts: [id: Personal.file(file, asIn: Store.layout(first.id))])
		}
	}

	/// Gives signs to the long press of a key of the layout in use, or of the one made from it.
	func hold(key code: String, _ signs: String) {
		changing { settings.hold(code, of: try personal(), signs) }
	}

	/// Those of the user, by their names.
	var ownLayouts: [LayoutItem] {
		layouts.filter { Store.isOwn($0.id) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
	}

	/// Whether another layout of the user has this name.
	func isTaken(_ name: String, except id: String? = nil) -> Bool {
		let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
		return ownLayouts.contains { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }
	}

	/// Keeps a layout of the page of the Lab.
	/// - Returns: What to say of it.
	func keep(_ own: OwnLayout) throws -> String {
		if let id = own.id, !ownLayouts.contains(where: { $0.id == id }) { throw KeyboardDataError(Texts.OwnLayouts.gone) }
		let id = own.id ?? OwnLayout.free(own.name) { id in layouts.contains { $0.id == id } }
		try Store.save(layouts: [id: own.json])
		layouts = try Store.layouts()
		var settings = settings
		// The keys changed one by one in the settings are in the file from now on.
		settings.forgetKeys(of: id)
		settings.hold(own.held, of: id)
		if own.isUsed { settings.layout = id }
		self.settings = settings
		return (own.isUsed ? Texts.OwnLayouts.used : Texts.OwnLayouts.added).with("name", own.name)
	}

	/// Does something to the files of the layouts, and says what a phone without room refuses.
	private func changing(_ what: () throws -> Void) {
		do {
			try what()
			layouts = try Store.layouts()
			// The keyboard reads its layout again when the settings are written.
			let same = settings
			settings = same
		} catch { problem = Texts.AppPages.failed.with("why", error.localizedDescription) }
	}

	func rename(layout id: String, _ name: String) {
		changing {
			guard let file = try Store.importedLayouts()[id] else { throw KeyboardDataError(Texts.OwnLayouts.gone) }
			try Store.save(layouts: [id: OwnLayout.renamed(file, to: name)])
		}
	}

	/// Any layout as a new one of the user's, with the keys and the long presses they changed in it.
	func copy(layout id: String) {
		changing {
			let layout = try Store.layout(id, settings)
			let name = OwnLayout.copied(layout.name) { isTaken($0) }
			_ = try keep(OwnLayout(copy: layout, named: name, from: Store.isOwn(id) ? layout.from : id, held: settings.held(id), least: Store.appPages().leastKeys))
		}
	}

	/// Takes a layout away at once: first what names it, then its file, so that a keyboard drawn meanwhile finds it still.
	func remove(layout id: String) {
		changing {
			guard let file = try Store.importedLayouts()[id] else { throw KeyboardDataError(Texts.OwnLayouts.gone) }
			let gone = Removed(id: id, name: name(ofLayout: id), file: file, settings: settings)
			let back = Personal.back(from: try Store.layout(id).from) { from in from != id && layouts.contains { $0.id == from } }
			// The keyboards that had it keep their languages.
			for var keyboard in settings.keyboards.all where settings.hasKeyboards && keyboard.layout == id {
				keyboard.layout = back
				change { $0.change(keyboard) }
			}
			settings.forget(layout: id, for: back)
			try Store.remove(layout: id)
			removed = gone
		}
	}

	/// Brings back the last layout that was removed, with all that named it.
	func bringBack() {
		guard let gone = removed else { return }
		changing {
			try Store.save(layouts: [gone.id: gone.file])
			settings = gone.settings
			removed = nil
		}
	}

	// ======= Backup =======

	func backup() throws -> Data { try Backup.write(settings, layouts: Store.importedLayouts()) }
}
