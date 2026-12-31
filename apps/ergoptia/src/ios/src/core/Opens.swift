// apps/ergoptia/src/ios/src/core/Opens.swift

/// What stands in the place of the letters when the keyboard comes, by the choice of the user (opening.cases.json).
public enum Opens: String, Sendable {
	case letters, dictation, emojis, clips

	/// Why the letters come all the same. iOS never says whether a finger or the application called the keyboard.
	public struct Moment: Sendable {
		/// Whether the field takes no ordinary sentence, and whether the user only comes back to the one left just before.
		public var isOther = false, isAgain = false
		var isUntouched = false, hasKeys = false, isBusy = false, isRefused = false
		public init() {}
	}

	/// What to show for this choice.
	/// - Parameters:
	///   - chosen: The setting.
	///   - last: The panel used last, for whoever chose it.
	public static func panel(_ chosen: String, last: String, _ moment: Moment) -> Opens {
		let panel = Opens(rawValue: chosen) ?? Opens(rawValue: last) ?? .letters
		if moment.isOther || moment.isAgain || moment.isUntouched || moment.hasKeys { return .letters }
		return panel == .dictation && (moment.isBusy || moment.isRefused) ? .letters : panel
	}

	/// The panel of this button of the bar, or nil for none.
	public init?(_ kind: KeyKind) {
		switch kind {
		case .emoji: self = .emojis
		case .clips: self = .clips
		default: return nil
		}
	}

	public init?(_ page: Page) {
		switch page {
		case .emojis: self = .emojis
		case .clips: self = .clips
		default: return nil
		}
	}

	public var page: Page? {
		switch self {
		case .emojis: .emojis
		case .clips: .clips
		default: nil
		}
	}

	/// Whether the field that is entered is the one left so little before, in seconds, that the user only comes back to it.
	public static func isAgain(_ field: String, left: (field: String, time: Double)?, now: Double) -> Bool {
		guard let left else { return false }
		return left.field == field && now - left.time < Double(Tuning.Opening.againMs) / 1000
	}
}
