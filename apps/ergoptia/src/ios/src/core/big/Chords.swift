// apps/ergoptia/src/ios/src/core/big/Chords.swift

/// Eight fingers on an open screen: one of them, or a few together, make a letter (Chords.java).
final class Chords: Way {
	private struct Sign: Decodable, Sendable {
		let text, fingers: String
	}

	/// What the fingers write, as both phones read it.
	struct Table: Decodable, Sendable {
		private let signs: [Sign]

		/// What some fingers write together, their numbers in order.
		func text(_ fingers: String) -> String? { signs.first { $0.fingers == fingers }?.text }

		/// How each text is written, for who learns.
		var guide: [(text: String, how: String)] {
			signs.map { ($0.text, $0.fingers.map(Chords.name).joined(separator: " + ")) }
		}
	}

	private static let names = [
		"auriculaire gauche", "annulaire gauche", "majeur gauche", "index gauche", "index droit", "majeur droit", "annulaire droit",
		"auriculaire droit"
	]

	private let table: Table
	private weak var host: WayHost?

	init(_ table: Table, host: WayHost) { (self.table, self.host) = (table, host) }

	/// The name of a finger, from its number.
	static func name(_ finger: Character) -> String {
		guard let number = finger.wholeNumberValue, names.indices.contains(number - 1) else { preconditionFailure("no finger \(finger)") }
		return names[number - 1]
	}

	func takes(_ signal: String) {
		if let text = table.text(String(signal.sorted())) { host?.wrote(text) } else { host?.refused() }
	}

	func back() -> Bool { false }
	func end() {}
	func clear() {}
	var offers: [String] { [] }
}
