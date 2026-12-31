// apps/ergoptia/src/ios/src/core/OwnDraft.swift

import ErgoptiHotstrings

/// How the form that adds a hotstring stands on a screen so high, with keys so wide, in points.
public struct OwnShape {
	/// Whether the text to write stands beside the abbreviation: the screen is too low for a row of its own.
	public let isBeside: Bool
	/// Whether what the form says takes the place of the proposals once something is typed.
	public let takesTurns: Bool
	/// The rows of buttons.
	public let rows: Int

	public init(high: Double, wide: Double) {
		isBeside = high < Double(Tuning.Own.low)
		takesTurns = wide < Double(Tuning.Own.narrow)
		rows = isBeside && wide >= Double(Tuning.Own.wide) ? 2 : 3
	}
}

/// A hotstring being written over the keys: what the form says of it.
public struct OwnDraft {
	private static let advice = Triggers(
		ends: Hotstrings.endings, shortest: Tuning.Proposals.shortest, longest: Tuning.Proposals.longest, most: Tuning.Proposals.most,
		words: Tuning.Proposals.words)

	/// Those the user has already.
	private let all: [Exchange.Entry]
	public var trigger = ""
	public var output: String

	public init(_ all: [Exchange.Entry], output: String) { (self.all, self.output) = (all, output) }

	/// The hotstring as it is now, or nil while one of its two texts is missing.
	public var entry: Exchange.Entry? {
		Exchange.Entry(trigger: "", output: "").changed(trigger: trigger, output: output, isFinal: false)
	}

	private var typed: String { trigger.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

	private var met: Triggers.Met { OwnDraft.advice.met(Exchange.Entry(trigger: typed, output: output), among: all) }

	/// Those whose abbreviation this one takes.
	public var replaced: [Exchange.Entry] { typed.isEmpty ? [] : met.taken }

	/// What the abbreviation meets among the others, nothing before it is typed.
	public var verdict: String {
		if typed.isEmpty { return "" }
		let met = met
		if let other = met.taken.first { return Texts.Own.taken.with("text", Clips.brief(other.output, Tuning.Clips.shortest)) }
		if let other = met.shorter.first { return Texts.Own.shorter.with("trigger", other.trigger) }
		if let other = met.longer.first { return Texts.Own.longer.with("trigger", other.trigger) }
		return Texts.Own.free
	}

	/// The short abbreviations nobody uses yet.
	public var proposals: [String] {
		OwnDraft.advice.proposals(for: output, suffix: Hotstrings.magic, among: all).filter(\.free).map(\.trigger)
	}

	/// What the form starts with: what is selected, else the last word before the cursor, else what was copied.
	public static func first(selected: String, before: String, copied: String) -> String {
		let selected = trimmed(selected)
		if !selected.isEmpty { return selected }
		let word = word(before)
		return word.isEmpty ? trimmed(copied) : word
	}

	private static func trimmed(_ text: String) -> String {
		let scalars = text.unicodeScalars
		guard let start = scalars.firstIndex(where: { !$0.isWhitespace }), let end = scalars.lastIndex(where: { !$0.isWhitespace }) else {
			return ""
		}
		return String(scalars[start...end])
	}

	/// The last word of a text, without the signs around it.
	private static func word(_ text: String) -> String {
		let scalars = text.unicodeScalars
		guard let end = scalars.lastIndex(where: \.isLetterOrDigit) else { return "" }
		let start = scalars[...end].lastIndex(where: \.isWhitespace) ?? scalars.startIndex
		return String(scalars[start...end].drop { !$0.isLetterOrDigit })
	}
}
