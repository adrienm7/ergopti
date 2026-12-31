// apps/ergoptia/src/ios/src/app/KeyboardApp.swift

import KeyboardCore
import SwiftUI

@main
struct KeyboardApp: App {
	@StateObject private var model = AppModel()
	@Environment(\.scenePhase) private var phase

	var body: some Scene {
		WindowGroup {
			HomeView().environmentObject(model)
				// iOS 16 gives an address, and iOS 17 runs what the button of the widget holds.
				.onOpenURL { if let link = WidgetLink(address: $0.absoluteString) { model.follow(link) } }
				// Once it is kept, and not while it is: it would come back after it was taken.
				.onReceive(WidgetTouches.shared.$last.receive(on: DispatchQueue.main)) { _ in
					guard let link = WidgetTouches.shared.last else { return }
					WidgetTouches.shared.last = nil
					model.follow(link)
				}
		}
		.onChange(of: phase) { phase in
			switch phase {
			// A widget may have changed the theme or the layout meanwhile.
			case .active: model.readSettings()
			case .background: model.tellWidgets()
			default: break
			}
		}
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
			if isReading { return }
			do {
				try Store.save(settings)
				settingsDate = Store.settingsDate
			} catch { problem = "Réglage non enregistré : \(error.localizedDescription)" }
		}
	}
	/// When they were read or written last: a widget may write them too.
	private var settingsDate: Date?
	private var isReading = false
	/// The page a widget opened.
	@Published var opened: Opened?
	/// What a touch of a widget did, to say it.
	@Published var said: String?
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
			#if DEBUG || MEASURED
				if let asked = try AppModel.asked(by: ProcessInfo.processInfo.arguments, catalog) { settings.replace(by: asked) }
				try Store.save(settings)
				// iOS reads « -slower 3 » as a setting of the app.
				let slower = UserDefaults.standard.double(forKey: "slower")
				try Store.save(slower: slower > 0 ? slower : 1)
				if !settings.text("back").isEmpty { try AppModel.paintPicture() }
			#endif
			Store.followBackups(settings)
			previous = Store.previous(catalog)
			self.settings = settings
			settingsDate = Store.settingsDate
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

	/// A page opened from a widget.
	struct Opened: Identifiable {
		let id: String
	}

	/// Reads the settings again when something else than the app wrote them.
	func readSettings() {
		guard let date = Store.settingsDate, date != settingsDate else { return }
		do {
			isReading = true
			defer { isReading = false }
			settings = try Store.settings(catalog)
			settingsDate = date
		} catch { problem = "Réglages illisibles : \(error.localizedDescription)" }
	}

	var layoutName: String { layouts.first { $0.id == settings.layout }?.name ?? settings.layout }

	// ======= Layouts of the user's own =======

	/// Brings a layout, and types with it.
	func add(layout file: Data) {
		do {
			let (id, json) = try LayoutFile.read(file)
			try Store.save(layouts: [id: json])
			layouts = try Store.layouts()
			settings.layout = id
		} catch {
			problem = "Fichier refusé : \((error as? KeyboardDataError)?.description ?? error.localizedDescription)"
		}
	}

	/// Removes a layout that was brought, with the keys changed in it.
	func remove(layout id: String) {
		do {
			if settings.layout == id { settings.layout = Settings.usualLayout }
			settings.forgetKeys(of: id)
			try Store.remove(layout: id)
			layouts = try Store.layouts()
		} catch { problem = "Disposition non retirée : \(error.localizedDescription)" }
	}

	// ======= Backup =======

	func backup() throws -> Data { try Backup.write(settings, layouts: Store.importedLayouts()) }
}
