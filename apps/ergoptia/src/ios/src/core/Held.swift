// apps/ergoptia/src/ios/src/core/Held.swift

/// What a long press on a key offers, as on Android: its own signs on the other layers and the accents of its letter, or
/// the signs the user chose for this key of this layout.
public enum Held {
	/// As many as a phone shows on one line.
	public static let most = Tuning.Held.most
	/// The layers in the order they are offered: Shift, AltGr, both, none.
	private static let levels: [Layout.Level] = [.shift, .altgr, [.shift, .altgr], []]

	/// The signs of a text, each once.
	public static func parted(_ signs: String) -> [String] {
		var parted: [String] = []
		for sign in signs.split(whereSeparator: \.isWhitespace).map(String.init) where !parted.contains(sign) && parted.count < most {
			parted.append(sign)
		}
		return parted
	}

	/// What a key offers before the user changes it.
	/// - Parameters:
	///   - now: What it writes on the layer in use.
	///   - accents: Each letter, then its accents.
	public static func usual(_ layout: Layout, code: String, now: String, accents: [String]) -> [String] {
		var signs = levels.compactMap { layout.value(code, $0) }
		if let letters = accents.first(where: { String($0.prefix(1)) == now.lowercased() }) {
			let isSmall = now == now.lowercased()
			signs += letters.dropFirst().map { isSmall ? String($0) : String($0).uppercased() }
		}
		var once: [String] = []
		for sign in signs where sign != now && !once.contains(sign) { once.append(sign) }
		return once
	}

	/// What to show over a held key: what it writes now, then its signs.
	/// - Parameter own: Those the user chose, or nil.
	static func signs(_ layout: Layout, code: String, now: String, own: String?, accents: [String]) -> [String] {
		guard let own else { return [now] + usual(layout, code: code, now: now, accents: accents) }
		let isLarge = now != now.lowercased()
		return [now] + parted(own).map { isLarge && isLetter($0) ? $0.uppercased() : $0 }.filter { $0 != now }
	}

	static func isLetter(_ sign: String) -> Bool { sign.count == 1 && sign.first!.isLetter }

	/// The keys of a layout whose long press offers signs, the letters first, then the digits and the signs. A dead key and
	/// Space do something else when they are held.
	public static func codes(_ layout: Layout) -> [String] {
		layout.rows.keys.compactMap { code -> (code: String, place: String)? in
			guard let now = layout.value(code, []), Layout.deadKey(now) == nil, !now.allSatisfy(\.isWhitespace) else { return nil }
			return (code, (isLetter(now) ? "0" : "1") + SettingsFinder.plain(now) + now)
		}.sorted { $0.place < $1.place }.map(\.code)
	}

	/// The signs as a field holds them: a dead key has none to write there, nor has a space.
	public static func written(_ signs: [String]) -> String {
		signs.filter { Layout.deadKey($0) == nil && !$0.allSatisfy(\.isWhitespace) }.joined(separator: " ")
	}
}

/// How often each sign of a long press is taken, so that the usual ones may come first. The counts stay in the keyboard.
public struct HeldUses: Codable, Equatable, Sendable {
	/// At this count all are halved: what was usual once gives way to what is now.
	private static let full = Tuning.Held.full

	private var counts: [String: Int] = [:]

	public init() {}

	/// A sign was taken from a long press.
	public mutating func use(_ sign: String) {
		counts[sign, default: 0] += 1
		if counts[sign]! >= HeldUses.full { counts = counts.mapValues { $0 / 2 }.filter { $0.value > 0 } }
	}

	/// These signs, the most used first after the one of the key itself; those used as much keep their order.
	public func sorted(_ signs: [String]) -> [String] {
		let others = signs.dropFirst().enumerated().map { (at: $0.offset, sign: $0.element, score: score($0.element)) }
		return signs.prefix(1) + others.sorted { $0.score == $1.score ? $0.at < $1.at : $0.score > $1.score }.map(\.sign)
	}

	/// How often a sign was taken; its other case counts for less, so that « É » follows « é » but never passes it.
	private func score(_ sign: String) -> Int {
		2 * (counts[sign] ?? 0) + (counts[sign.lowercased()] ?? 0) + (counts[sign.uppercased()] ?? 0)
	}
}
