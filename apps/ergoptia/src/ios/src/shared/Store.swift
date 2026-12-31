// apps/ergoptia/src/ios/src/shared/Store.swift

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

/// Where iOS keeps the files of the app and of the keyboard, which KeyboardFiles reads and writes.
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

	static let carried = Carried(folder: resources)

	/// Whether what the app writes reaches the keyboard.
	static var isShared: Bool { group != nil }

	/// Without a group each has a folder of its own: the keyboard, which finds no settings there, types with the first ones.
	static let files: KeyboardFiles = {
		let own = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
		try! FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
		let files = KeyboardFiles(
			carried: carried, shared: group ?? own, own: own, isKeyboard: Bundle.main.bundlePath.hasSuffix(".appex"), backups: backups
		) { what, why in
			// The reason may quote what the user typed: iOS hides it in the log of a phone.
			log.error("\(what, privacy: .public): \(why ?? "")")
		}
		try! FileManager.default.createDirectory(at: files.apart, withIntermediateDirectories: true)
		return files
	}()

	/// It is asked of the folders: a file loses such a value each time it is written.
	private static let backups = SystemBackup.Phone(
		noted: { UserDefaults.standard.object(forKey: SystemBackup.row) as? Bool },
		note: { UserDefaults.standard.set($0, forKey: SystemBackup.row) },
		take: { folder, place, isTaken in
			var (place, values) = (place, URLResourceValues())
			values.isExcludedFromBackup = !isTaken
			do { try place.setResourceValues(values) } catch { log.error("iOS was not told what to back up: \(error)") }
			#if DEBUG
				let read = try? URL(fileURLWithPath: place.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
				let (taken, asked) = (read != true, isTaken)
				log.notice("backup.\(folder.rawValue, privacy: .public).\(taken, privacy: .public).\(asked, privacy: .public)")
			#endif
		})

	/// Neither changes while the program runs, and the keyboard asks for them at each opening and at each closing.
	private static let readCatalog = Result { try carried.catalog() }
	private static let readBoards = Result { try carried.boards() }

	static func catalog() throws -> SettingsCatalog { try readCatalog.get() }

	static func boards() throws -> [String: [Board.Column]] { try readBoards.get() }

	/// Read after the keyboard is drawn.
	static func hotstrings(_ settings: Settings) -> Hotstrings {
		Hotstrings(later: { hotstrings in
			do { try carried.fill(hotstrings, settings) } catch { fatalError("the hotstrings cannot be read: \(error)") }
		})
	}

	#if DEBUG || MEASURED
		private static var slowerFile: URL { (group ?? files.own).appendingPathComponent("slower.json") }

		/// How many times longer the silences last, as the tests of a slow Mac ask it (KeyboardUITests.swift).
		static var slower: Double { files.kept(slowerFile, movesAside: false) { try JSONDecoder().decode(Double.self, from: $0) } ?? 1 }

		static func save(slower: Double) throws { try JSONEncoder().encode(slower).write(to: slowerFile, options: .atomic) }
	#endif
}
