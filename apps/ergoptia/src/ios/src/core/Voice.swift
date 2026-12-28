// apps/ergoptia/src/ios/src/core/Voice.swift

/// What a text read aloud is, and how fast.
public enum Voice {
	/// How much of the scale of iOS each more speed takes: its values above the usual one rise much faster than the voice.
	private static let above = 0.2

	/// The rate of iOS for a speed, as a share of its usual one.
	public static func rate(_ speed: Double) -> Double { speed <= 1 ? speed : 1 + (speed - 1) * above }

	/// What to read: the selection, or all that iOS shows of the text around the cursor.
	public static func text(selected: String?, before: String, after: String) -> String? {
		let text = selected.flatMap { $0.isEmpty ? nil : $0 } ?? before + after
		return text.contains { !$0.isWhitespace } ? text : nil
	}
}
