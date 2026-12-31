// apps/ergoptia/src/ios/src/drawing/WidgetFiles.swift

import Foundation
#if !WIDGETS
	import KeyboardCore
#endif
import WidgetKit

/// What a widget is drawn from, read at each drawing: the files of the group, and the data the keyboard carries.
enum WidgetFiles {
	/// The file where something is written, or an error when iOS gave no folder in common with the app.
	private static func place(_ name: String) throws -> URL {
		guard let file = file(name) else { throw KeyboardDataError("no folder in common with the app") }
		return file
	}

	private static func file(_ name: String) -> URL? { Folders.group?.appendingPathComponent(name) }

	private static func kept<Content>(_ file: URL, _ parse: (Data) throws -> Content) -> Content? {
		UserFile.read(file, movesAside: false, failed: { error, _ in
			// The error may quote the note or a copy: iOS hides it in the log of a phone.
			Folders.log.error("a widget cannot read \(file.lastPathComponent, privacy: .public): \(error)")
		}, parse)
	}

	private static func json<Content: Decodable>(_ name: String, _ type: Content.Type) -> Content? {
		file(name).flatMap { kept($0) { try JSONDecoder().decode(type, from: $0) } }
	}

	private static func write(_ content: some Encodable, _ name: String) throws {
		let file = try place(name)
		try JSONEncoder().encode(content).write(to: file, options: .atomic)
	}

	// ======= Data =======

	private static func carried(_ name: String) throws -> Data { try Data(contentsOf: Folders.resources.appendingPathComponent(name)) }

	/// They never change while the program runs.
	private static let readCatalog = Result { try WidgetCatalog(json: carried("widgets.json")) }

	static func catalog() throws -> WidgetCatalog { try readCatalog.get() }

	/// The bundle of the widgets, which carries their texts: the app finds it in its own.
	private static let bundle: Bundle = {
		if Folders.isExtension { return .main }
		let place = Bundle.main.builtInPlugInsURL!.appendingPathComponent("Widgets.appex")
		guard let bundle = Bundle(url: place) else { preconditionFailure("the app carries no widgets") }
		return bundle
	}()

	private static let readTexts = Result { () throws -> WidgetSay in
		// The language the program speaks, which iOS chose for its menus too.
		let language = WidgetSay.language(Bundle.main.preferredLocalizations)
		guard let file = bundle.url(forResource: "Widgets", withExtension: "strings", subdirectory: nil, localization: language) else {
			throw KeyboardDataError("no texts of the widgets in \(language)")
		}
		let country = Locale.current.region.map { "_\($0.identifier)" } ?? ""
		return try WidgetSay(strings: Data(contentsOf: file), locale: Locale(identifier: language + country))
	}

	static func say() throws -> WidgetSay { try readTexts.get() }

	// ======= What is known =======

	private static func copy() -> Told.Copy? {
		guard let file = file(Folders.statisticsName) else { return nil }
		guard FileManager.default.fileExists(atPath: file.path) else { return .missing }
		let written = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
		guard let written, let statistics = kept(file, { try JSONDecoder().decode(Statistics.self, from: $0) }) else { return .damaged }
		return .read(statistics, written: written)
	}

	private static func told(_ now: Date) throws -> Told {
		// Damaged settings are for the app to repair: the keyboard goes on with those it carries, and so do the widgets.
		let catalog = { try carried(Folders.settingsName) }
		let saved = file(Folders.settingsName).flatMap { kept($0) { try Counting(saved: $0, catalog: catalog) } }
		let counting = try saved ?? Counting(saved: nil, catalog: catalog)
		return Told(copy(), counts: counting.isOn, erased: counting.erased, now: now)
	}

	static func worn() -> Worn? { json(Folders.wornName, Worn.self) }

	static func note() -> String? { file(Folders.noteName).flatMap { kept($0) { try UserFile.text($0) } } }

	static func save(note: String) throws {
		let file = try place(Folders.noteName)
		try Data(note.utf8).write(to: file, options: .atomic)
	}

	static func world(_ now: Date) throws -> WidgetWorld {
		WidgetWorld(told: try told(now), worn: worn(), given: json(Folders.givenName, Given.self), note: note(), now: now)
	}

	/// The made-up numbers of the gallery, in the colors and with the keys of the user.
	static func example(_ now: Date) throws -> WidgetWorld {
		let say = try say()
		return .example(
			worn(), note: say("example.note"), clips: [say("example.clip_1"), say("example.clip_2"), say("example.clip_3")], now: now,
			catalog: try catalog())
	}

	// ======= What a touch changes =======

	/// Asks the keyboard for what the widgets of the phone show, and for nothing once they are gone.
	static func ask(_ widgets: Set<String>) {
		do {
			let wanted = Wanted(widgets, catalog: try catalog(), now: Date())
			if !wanted.isKnown(by: json(Folders.wantedName, Wanted.self)) { try write(wanted, Folders.wantedName) }
		} catch { Folders.log.error("the keyboard is not asked for what the widgets show: \(error)") }
	}

	/// Changes the theme or the layout, and shows it on every widget.
	static func change(_ link: WidgetLink) throws {
		let file = try place(Folders.settingsName)
		let saved = FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
		guard let changed = try Touched.settings(saved, after: link) else { return }
		try changed.write(to: file, options: .atomic)
		if let worn = worn()?.after(link) { try write(worn, Folders.wornName) }
		WidgetCenter.shared.reloadAllTimelines()
	}

	/// Goes to the theme after the one worn.
	static func wearNext() throws {
		guard let worn = worn() else { throw KeyboardDataError("the app never gave the themes") }
		try change(worn.next)
	}
}
