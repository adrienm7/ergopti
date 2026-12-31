// apps/ergoptia/src/ios/src/shared/Folders.swift

import Foundation
#if !WIDGETS
	import KeyboardCore
#endif
import os

/// Where the app, its keyboard and its widgets find what they share. The widgets take this file and leave Store out, which
/// would bring them the words, the layouts and the hotstrings.
enum Folders {
	static let log = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "keyboard")

	/// The settings the app writes, and the figures the keyboard gives it with full access.
	static let settingsName = "settings.json"
	static let statisticsName = "statistics.json"
	/// What the widgets show of the settings, what they ask of the keyboard, what it gives them, and the note of the user.
	static let wornName = "worn.json"
	static let wantedName = "wanted.json"
	static let givenName = "given.json"
	static let noteName = "note.txt"

	/// Whether this is the keyboard or the widgets, which only read the files of the app.
	static let isExtension = Bundle.main.bundlePath.hasSuffix(".appex")

	/// The folder of the data, which only the keyboard carries: the app and its widgets read it there.
	static let resources: URL = {
		let folder = "carried"
		if let own = Bundle.main.url(forResource: folder, withExtension: nil) { return own }
		let plugIns = isExtension ? Bundle.main.bundleURL.deletingLastPathComponent() : Bundle.main.builtInPlugInsURL!
		return plugIns.appendingPathComponent("Keyboard.appex").appendingPathComponent(folder)
	}()

	/// The folder of the group the app was signed with; nil when the signature gave it none.
	static let group: URL? = {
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
}
