// packages/features/hotstrings/src/ios/engine/Outputs.swift

/// The keys and characters a computer reads between braces in a text (output_tokens.js, output_token.cases.json).
public struct Outputs: Sendable {
	/// What each key writes, by each of its names; empty for one that writes nothing.
	private let keys: [String: String]
	private let mostTimes, codeDigits: Int

	/// - Parameter keys: What each key of send_keys.json writes, by each of its names, or an empty text.
	public init(keys: [String: String], mostTimes: Int, codeDigits: Int) {
		self.keys = keys
		self.mostTimes = mostTimes
		self.codeDigits = codeDigits
	}

	/// The text a computer writes for this output; nil when it also presses a key that writes nothing.
	func typed(_ output: String) -> String? {
		let all = Scalars(output)
		var text: Scalars = []
		var i = 0
		while i < all.count {
			if all.holds("{{}", at: i) || all.holds("{}}", at: i) {
				text.append(all[i + 1])
				i += 3
			} else if all[i] == "{", let end = all[i...].firstIndex(of: "}"), let group = group(Array(all[(i + 1)..<end])) {
				if group.isEmpty { return nil }
				text += Scalars(group)
				i = end + 1
			} else if all[i] == "\r" {
				if !all.holds("\r\n", at: i) { text.append("\n") }
				i += 1
			} else {
				text.append(all[i])
				i += 1
			}
		}
		return text.text
	}

	/// What stands between braces writes: nil when it is only text, empty for a key that writes nothing.
	private func group(_ inside: Scalars) -> String? {
		if inside.holds("U+", at: 0) || inside.holds("u+", at: 0) {
			let digits = inside.dropFirst(2)
			guard !digits.isEmpty, digits.count <= codeDigits, let scalar = Cursor.hex(digits).flatMap(Unicode.Scalar.init),
				scalar.properties.generalCategory != .control
			else { return nil }
			return String(scalar)
		}
		var cursor = Cursor(inside)
		guard let text = keys[cursor.name(dash: false).lowercased()] else { return nil }
		if cursor.now == nil { return text }
		let count = inside.dropFirst(cursor.at + 1)
		guard cursor.now == " ", count.first != "0", count.allSatisfy({ ("0"..."9").contains($0) }),
			let times = Int(Array(count).text), times <= mostTimes
		else { return nil }
		return String(repeating: text, count: times)
	}

	/// The text as a computer must read it: a brace it could take for a key is written as one.
	static func written(_ text: String) -> String { text.replacing("{", with: "{{}") }
}
