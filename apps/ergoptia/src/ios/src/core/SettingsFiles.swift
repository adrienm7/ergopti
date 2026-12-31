// apps/ergoptia/src/ios/src/core/SettingsFiles.swift

import Foundation

/// The two files of the settings. The app writes both; the keyboard, which iOS lets write nowhere near them, reads the
/// copy alone. So neither ever overwrites the other.
public struct SettingsFiles {
	/// config.toml, and what the keyboard reads when it opens.
	let truth, copy: URL
	let families: [SettingsCatalog.Family]
	/// What `truth` holds; nil without it, or when it is damaged and was set aside.
	public let config: () -> String?

	public init(truth: URL, copy: URL, families: [SettingsCatalog.Family], config: @escaping () -> String?) {
		(self.truth, self.copy, self.families, self.config) = (truth, copy, families, config)
	}

	/// The settings as the app starts. A config.toml that is not the one they came from is read first: it is the truth. The
	/// versions before wrote none and note none: what one of them left goes there, and only the first time.
	/// - Parameter settings: Those of the copy, or the first ones without it.
	/// - Returns: The settings, and the lines of the file that say nothing.
	public func opened(_ settings: Settings) throws -> (settings: Settings, broken: [Int]) {
		let isKept = FileManager.default.fileExists(atPath: copy.path)
		let isOfBefore = isKept && settings.config == nil
		guard let text = config(), !isOfBefore else {
			if isKept { try save(settings) }
			return (settings, [])
		}
		guard settings.config != stamp() else { return (settings, []) }
		var settings = settings
		let said = ConfigFile(text, settings, families)
		try settings.read(said)
		try save(settings)
		return (settings, said.broken)
	}

	/// The settings file with these settings in it.
	/// - Parameter before: The file to write them in, or nil for the one of this phone.
	public func text(_ settings: Settings, over before: String? = nil) throws -> String {
		try ConfigFile.written(before ?? config() ?? "", settings, families)
	}

	/// Writes the file, then its copy: stopped between the two, the app finds another file than its copy tells of, and reads it.
	/// - Parameter before: The file to write them in, or nil for the one of this phone.
	public func save(_ settings: Settings, over before: String? = nil) throws {
		let now = try text(settings, over: before)
		if now != config() { try Data(now.utf8).write(to: truth, options: .atomic) }
		var settings = settings
		settings.config = stamp()
		try settings.encoded().write(to: copy, options: .atomic)
	}

	/// Which file is there: its size and its date change with it.
	private func stamp() -> String? {
		let told = try? FileManager.default.attributesOfItem(atPath: truth.path)
		return told.map { told in
			let date = told[.modificationDate] as? Date
			return [told[.size], date?.timeIntervalSince1970].compactMap { $0.map { "\($0)" } }.joined(separator: ":")
		}
	}
}
