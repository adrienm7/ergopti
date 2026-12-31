// apps/ergoptia/src/ios/src/core/CapsWord.swift

/// CapsWord, as on the computers: the letters of one word come in capitals, then it ends by itself on a delimiter or after
/// a pause. The other signs of the word, a hyphen or a digit, pass as they are and keep it on.
struct CapsWord {
	/// The delimiters and the pause of the computers (caps_word.json).
	struct Rules: Decodable, Sendable {
		let ends: [String]
		/// In seconds.
		let idle: Double

		private enum CodingKeys: String, CodingKey {
			case ends
			case idle = "idle_seconds"
		}
	}

	private let rules: Rules
	/// When it began or last wrote, in seconds; nil while it is off.
	private var last: Double?

	init(_ rules: Rules) { self.rules = rules }

	/// Whether it holds, which a pause ends.
	func isOn(at time: Double) -> Bool { last.map { time - $0 < rules.idle } ?? false }

	mutating func toggle(at time: Double) { last = isOn(at: time) ? nil : time }

	mutating func stop() { last = nil }

	/// What a key writes: in capitals while it holds; a delimiter ends it and passes as it is.
	mutating func apply(_ text: String, at time: Double) -> String {
		guard isOn(at: time), !rules.ends.contains(where: { text.unicodeScalars.contains($0.unicodeScalars.first!) }) else {
			last = nil
			return text
		}
		last = time
		return Casing.upper(text)
	}
}
