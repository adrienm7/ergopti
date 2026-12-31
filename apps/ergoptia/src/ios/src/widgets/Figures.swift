// apps/ergoptia/src/ios/src/widgets/Figures.swift

import Foundation

/// What the widgets read, at each drawing: the copy of the figures, and what the settings say of them.
enum Figures {
	private static func kept<Content>(_ file: URL, _ parse: (Data) throws -> Content) -> Content? {
		UserFile.read(file, movesAside: false, failed: { error, _ in
			Folders.log.error("a widget cannot read \(file.lastPathComponent, privacy: .public): \(error)")
		}, parse)
	}

	private static func catalog() throws -> Data {
		try Data(contentsOf: Folders.resources.appendingPathComponent(Folders.settingsName))
	}

	private static func copy(_ file: URL) -> Told.Copy {
		guard FileManager.default.fileExists(atPath: file.path) else { return .missing }
		let written = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
		guard let written, let statistics = kept(file, { try JSONDecoder().decode(Statistics.self, from: $0) }) else { return .damaged }
		return .read(statistics, written: written)
	}

	static func told(now: Date) throws -> Told {
		guard let group = Folders.group else { return Told(nil, counts: true, erased: nil, now: now) }
		// Damaged settings are for the app to repair: the keyboard goes on with those it carries, and so do the widgets.
		let saved = kept(group.appendingPathComponent(Folders.settingsName)) { try Counting(saved: $0, catalog: catalog) }
		let counting = try saved ?? Counting(saved: nil, catalog: catalog)
		return Told(copy(group.appendingPathComponent(Folders.statisticsName)), counts: counting.isOn, erased: counting.erased, now: now)
	}
}
