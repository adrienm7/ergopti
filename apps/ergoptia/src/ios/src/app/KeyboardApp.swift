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

extension Bundle {
	/// The name of the app, as the phone shows it.
	static let appName = main.object(forInfoDictionaryKey: "CFBundleDisplayName") as! String
}

/// The settings as the pages change them: each change is saved at once, and the keyboard reads it when it opens.
@MainActor
final class AppModel: ObservableObject {
	let catalog: SettingsCatalog
	let layouts: [Store.LayoutItem]
	let families: [SettingsCatalog.Family]
	@Published var settings: Settings {
		didSet {
			do { try Store.save(settings) } catch { problem = "Réglage non enregistré : \(error.localizedDescription)" }
		}
	}
	@Published var problem: String?
	/// The way to show the keyboard whose sizes the pages change and the preview draws: that of the screen at first.
	@Published var mode: Mode

	init() {
		do {
			catalog = try Store.catalog()
			layouts = try Store.layouts()
			families = try Store.families()
			var settings = try Store.settings(catalog)
			#if DEBUG
				settings = try AppModel.asked(by: ProcessInfo.processInfo.arguments, catalog) ?? settings
				try Store.save(settings)
			#endif
			self.settings = settings
			let isWide = UIScreen.main.bounds.width >= KeyboardModel.wide
			mode = isWide ? settings.flag("split") ? .split : .whole : .narrow
		} catch {
			fatalError("the app cannot read its data: \(error)")
		}
	}

	#if DEBUG
		/// The settings a test asks for, « -settings » and what a file of settings holds; nil without it.
		private static func asked(by arguments: [String], _ catalog: SettingsCatalog) throws -> Settings? {
			guard let at = arguments.firstIndex(of: "-settings"), at + 1 < arguments.count else { return nil }
			return try Settings(catalog, json: Data(arguments[at + 1].utf8))
		}
	#endif

	var layoutName: String { layouts.first { $0.id == settings.layout }?.name ?? settings.layout }
}
