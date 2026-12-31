// apps/ergoptia/src/ios/src/app/ReplaceView.swift

import KeyboardCore
import SwiftUI

/// Settings that would take the place of those in force, once the user has seen the keyboard they give.
struct Replacement: Identifiable {
	let id = UUID()
	let title: String
	/// What is said once it is done.
	let done: String
	let settings: Settings
	/// The layouts that come with them, each as its file.
	var layouts: [String: Data] = [:]
	/// The settings file they come with, whose comments stay.
	var config: String?
	/// The settings of the file that this version does not have, and its lines that say nothing.
	var left: [String] = []
	var broken: [Int] = []

	/// What the file holds and this version leaves out, by name; empty when it takes all.
	var leftOut: String {
		let names = left.isEmpty ? nil : (left.count == 1 ? Texts.Backup.leftOne : Texts.Backup.left.with("count", left.count))
			.with("names", left.joined(separator: ", "))
		let lines = broken.isEmpty ? nil : (broken.count == 1 ? Texts.Backup.brokenOne : Texts.Backup.broken)
			.with("lines", broken.map(String.init).joined(separator: ", "))
		return [names, lines].compactMap { $0 }.joined(separator: "\n")
	}
}

/// Shows the keyboard as it would be and what changes, then asks.
struct ReplaceView: View {
	/// The changes named before « … et n autres ».
	private static let shown = Tuning.Backup.shown

	let replacement: Replacement
	@EnvironmentObject private var model: AppModel
	@Environment(\.dismiss) private var dismiss

	/// A layout the file brings is not on this phone yet.
	private var drawn: Settings {
		var settings = replacement.settings
		if !model.layouts.contains(where: { $0.id == settings.layout }) { settings.layout = model.settings.layout }
		return settings
	}

	var body: some View {
		let changes = model.settings.changes(to: replacement.settings, model.catalog)
		let rest = changes.count - ReplaceView.shown
		NavigationStack {
			List {
				Section { PreviewView(settings: drawn, mode: model.mode, screen: model.screen).listRowInsets(EdgeInsets()) }
				Section {
					if changes.isEmpty { Text(Texts.Backup.same) }
					ForEach(changes.prefix(ReplaceView.shown), id: \.self) { Text($0) }
					if rest > 0 { Text(rest == 1 ? Texts.Backup.oneMore : Texts.Backup.more.with("count", rest)) }
				} footer: {
					if !replacement.leftOut.isEmpty { Text(replacement.leftOut).aroundRows() }
				}
			}
			.navigationTitle(replacement.title)
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
				ToolbarItem(placement: .confirmationAction) {
					Button("Appliquer") {
						model.replace(replacement)
						dismiss()
					}
					.accessibilityIdentifier("replace")
				}
			}
		}
	}
}

extension AppModel {
	/// The settings once this profile took the place of any other.
	func ask(_ profile: Profile) {
		let name = Texts.Backup.profile.with("name", profile.name)
		replacement = Replacement(title: name, done: "\(name) appliqué", settings: settings.wearing(profile, of: catalog.profiles))
	}

	/// Everything as it was at first.
	func askReset() {
		var usual = settings
		usual.reset()
		replacement = Replacement(title: Texts.Backup.reset, done: Texts.Backup.resetDone, settings: usual, config: "")
	}

	/// The settings of a file, read whole before anything is changed.
	func ask(_ file: Data) {
		do {
			let backup = try Backup(file, usual: settings, families: families) { id in layouts.contains { $0.id == id } }
			replacement = Replacement(
				title: Texts.Backup.readTitle, done: "Réglages importés", settings: backup.settings, layouts: backup.layouts,
				config: backup.config, left: backup.left, broken: backup.broken)
		} catch {
			problem = "Sauvegarde non lue : \((error as? KeyboardDataError)?.description ?? error.localizedDescription)"
		}
	}

	/// Puts back the settings kept before the last replacement; those of now take their place, so it can be undone too.
	func goBack() {
		guard var before = previous else { return }
		if !layouts.contains(where: { $0.id == before.layout }) { before.layout = Settings.usualLayout }
		replace(Replacement(title: "", done: Texts.Backup.backDone, settings: before))
	}

	/// Keeps the settings of now, then takes the others.
	func replace(_ replacement: Replacement) {
		do {
			try Store.save(layouts: replacement.layouts)
			layouts = try Store.layouts()
			try Store.save(previous: settings)
			previous = settings
			config = replacement.config
			settings.replace(by: replacement.settings)
			notice = replacement.done
		} catch { problem = "Rien n’a changé : \(error.localizedDescription)" }
	}
}
