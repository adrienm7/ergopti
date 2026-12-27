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
	let layouts: [LayoutItem]
	let scores: LayoutScores
	let families: [SettingsCatalog.Family]
	@Published var settings: Settings {
		didSet {
			do { try Store.save(settings) } catch { problem = "Réglage non enregistré : \(error.localizedDescription)" }
		}
	}
	@Published var problem: String?

	init() {
		do {
			catalog = try Store.catalog()
			layouts = try Store.layouts()
			scores = try Store.scores()
			families = try Store.families()
			settings = try Store.settings(catalog)
		} catch {
			fatalError("the app cannot read its data: \(error)")
		}
	}

	var layoutName: String { layouts.first { $0.id == settings.layout }?.name ?? settings.layout }
}
