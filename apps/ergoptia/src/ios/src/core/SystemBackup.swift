// apps/ergoptia/src/ios/src/core/SystemBackup.swift

/// What the backups of iOS take, in iCloud and on a computer, so that a new device knows what this one learned.
public enum SystemBackup {
	/// The setting, and where each program notes it outside of the folders it governs.
	public static let row = "systemBackup"

	/// The folders the keyboard and the app write in.
	public enum Folder: String, CaseIterable, Sendable {
		/// What each keeps for itself: for the keyboard, what it learned and the texts copied.
		case own
		/// The settings, which the app writes for the keyboard.
		case group
		/// The copies marked as private and the phrases noticed: their key never leaves this device, so that no other one could
		/// read them.
		case apart

		/// Whether a backup takes it.
		/// - Parameter isWanted: What the user chose.
		public func isTaken(_ isWanted: Bool) -> Bool { isWanted && self != .apart }
	}

	/// The files whose content only this device can read, by their name; Store.swift puts each in the folder that this gives.
	public enum Sealed: String, CaseIterable, Sendable {
		case copies = "private.bin"
		case phrases = "phrases.json"

		public var folder: Folder { .apart }
	}

	/// The settings of a device that has none yet. Someone who wanted nothing in the backups finds that choice again on a new
	/// device, where nothing else came back.
	/// - Parameter noted: What was noted last, which every backup takes; nil when nothing was.
	public static func first(_ catalog: SettingsCatalog, noted: Bool?) throws -> Settings {
		var settings = try Settings(catalog)
		if noted == false { settings[row] = .flag(false) }
		return settings
	}
}
