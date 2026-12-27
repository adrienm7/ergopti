// apps/ergoptia/src/ios/src/core/Clips.swift

import Foundation

/// The copies the keyboard keeps: how many, for how long, and which ones a search finds. The limits are the settings both
/// phones share, and the rules theirs too (ClipRules).
public struct Clips: Sendable {
	public struct Clip: Codable, Equatable, Sendable {
		/// Empty for a picture.
		public let text: String
		/// When it was copied, in seconds since a fixed day.
		public let at: Double
		public var isPinned = false
		/// Whether its application marked it as private: it has a time of its own, and is only written encrypted.
		public var isSensitive: Bool?
		public var picture: Picture?

		/// A part of a longer text, shown as a copy of its own.
		public init(part: String) { self.init(text: part, at: 0) }

		init(text: String, at: Double, isPinned: Bool = false, isSensitive: Bool? = nil, picture: Picture? = nil) {
			(self.text, self.at, self.isPinned, self.isSensitive, self.picture) = (text, at, isPinned, isSensitive, picture)
		}

		/// What tells it from the others.
		public var id: String { picture?.file ?? text }
	}

	/// A picture copied elsewhere, in a file of its own.
	public struct Picture: Codable, Equatable, Sendable {
		public let file: String
		/// Its type as iOS names it, « public.png ».
		public let type: String
		public let bytes: Int

		public init(file: String, type: String, bytes: Int) { (self.file, self.type, self.bytes) = (file, type, bytes) }
	}

	/// What the user chose. A count of 0 is no limit, and -1 of days keeps nothing.
	public struct Limits: Sendable {
		/// As long as any other copy.
		private static let likeOthers = -1
		private static let mega = 1_000_000
		private static let (minute, day) = (60.0, 24.0 * 3600)
		/// No code with the spaces around it is longer.
		fileprivate static let longestCode = 64

		fileprivate let days, most, longest, heaviest, sensitive, codes: Int
		fileprivate let keepsPictures: Bool
		fileprivate let pictureDays, mostPictures, largestPicture, heaviestPictures: Int

		public init(_ settings: Settings) {
			(days, most) = (settings.number("clipDays"), settings.number("clipMost"))
			(longest, heaviest) = (settings.number("clipLongest"), settings.number("clipWeight"))
			(sensitive, codes) = (settings.number("clipSensitive"), settings.number("clipCodes"))
			keepsPictures = settings.flag("clipPictures")
			(pictureDays, mostPictures) = (settings.number("clipPicturesDays"), settings.number("clipPicturesMost"))
			largestPicture = settings.number("clipPicturesEach") * Limits.mega
			heaviestPictures = settings.number("clipPicturesTotal") * Limits.mega
		}

		public var isOn: Bool { days >= 0 }
		/// Whether what an application marks as private is kept at all.
		public var keepsSensitive: Bool { isOn && sensitive != 0 }

		/// Whether a picture of this weight is kept.
		public func takes(bytes: Int) -> Bool { isOn && keepsPictures && (largestPicture == 0 || bytes <= largestPicture) }

		/// How long a copy stays, in seconds, or nil for one that stays.
		fileprivate func life(_ clip: Clip, isCode: Bool) -> Double? {
			if clip.isPinned { return nil }
			if clip.isSensitive == true, sensitive != Limits.likeOthers { return Double(sensitive) * Limits.minute }
			var life = days > 0 ? Double(days) * Limits.day : Double.infinity
			if clip.picture != nil, pictureDays > 0 { life = min(life, Double(pictureDays) * Limits.day) }
			// A number received to prove who one is serves once: it leaves long before the others.
			if isCode, codes != Limits.likeOthers { life = min(life, Double(codes) * Limits.minute) }
			return life == .infinity ? nil : life
		}
	}

	/// The last one copied first.
	public private(set) var all: [Clip]
	private let limits: Limits
	public let rules: ClipRules
	/// The copy the bar offered and the user took: it is offered no more.
	private var used: String?

	/// - Parameter now: The time as `Clip.at` counts it: what is past its time is forgotten at once.
	public init(_ all: [Clip], limits: Limits, rules: ClipRules, now: Double) {
		(self.all, self.limits, self.rules) = (all, limits, rules)
		trim(now)
	}

	/// Whether copies are kept at all.
	public var isOn: Bool { limits.isOn }

	/// A code of four to eight digits, alone or in a message, spaced or not.
	private static let codeForm = #"(?<![\d.,/:+])(?<!\d[ -])\d(?:[  -]?\d){3,7}(?![  -]?\d|[/:]|[.,]\d)"#
	/// What a field of numbers takes as it is.
	private static let numberForm = #"^[\d+*#., /:()-]{1,30}$"#
	/// A longer text is no message with a code.
	private static let longestMessage = 1000

	/// The digits of the code a copied text holds, or nil when it holds none or several.
	public static func code(in text: String) -> String? {
		guard text.count <= longestMessage, let found = text.range(of: codeForm, options: .regularExpression),
			text.range(of: codeForm, options: .regularExpression, range: found.upperBound..<text.endIndex) == nil
		else { return nil }
		return text[found].filter(\.isNumber)
	}

	/// A copied text that is a number and nothing else, or nil.
	static func number(_ text: String) -> String? {
		let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
		return text.range(of: numberForm, options: .regularExpression) == nil ? nil : text
	}

	// ======= Offers =======

	/// The copy the bar offers for being just made: it is read when the keyboard opens, since iOS tells no time.
	public func fresh(_ now: Double) -> Clip? {
		all.first.flatMap { now - $0.at < Double(rules.freshMs) / 1000 && $0.id != used && $0.picture == nil ? $0 : nil }
	}

	/// The copy just made was written: it is offered no more.
	public mutating func use() { used = all.first?.id }

	/// What the bar offers of the copy just made: the whole of it, then what it holds.
	/// - Parameters:
	///   - hasParts: Whether its parts are offered, `cleans` whether its links lose their trackers.
	///   - hasSensitive: Whether a private one is offered, `masks` whether dots hide it.
	public func offers(_ now: Double, hasParts: Bool, cleans: Bool, hasSensitive: Bool, masks: Bool) -> [Tip] {
		guard let clip = fresh(now) else { return [] }
		if clip.isSensitive == true {
			return hasSensitive ? [Tip(label: masks ? Clips.dots : Clips.brief(clip.text), kind: .copied(clip.text), removed: "")] : []
		}
		let whole = cleans ? rules.clean(clip.text) : clip.text
		let parts = hasParts ? rules.parts(of: whole).prefix(Clips.mostParts).map { Tip(label: $0.text, kind: .copied($0.text), removed: "") } : []
		return [Tip(label: Clips.brief(whole), kind: .copied(whole), removed: "")] + parts
	}

	private static let mostParts = 3
	private static let brief = 60
	/// What hides a private copy: always as long, so that it tells nothing.
	public static let dots = "••••••••"

	/// A text on one line, no longer than what a button shows.
	static func brief(_ text: String) -> String {
		let line = text.prefix(brief * 2).split(whereSeparator: \.isWhitespace).joined(separator: " ")
		return line.count > brief ? line.prefix(brief) + "…" : line
	}

	// ======= Keeping =======

	private mutating func trim(_ now: Double) {
		if !isOn { return all = [] }
		all.removeAll { clip in
			let isCode = clip.picture == nil && clip.text.count <= Limits.longestCode && rules.kind(clip.text) == .code
			return limits.life(clip, isCode: isCode).map { now - clip.at >= $0 } ?? false
		}
		var (texts, weight, pictures, bytes) = (0, 0, 0, 0)
		all = all.filter { clip in
			if clip.isPinned { return true }
			if let picture = clip.picture {
				(pictures, bytes) = (pictures + 1, bytes + picture.bytes)
				return limits.keepsPictures && (limits.mostPictures == 0 || pictures <= limits.mostPictures)
					&& (limits.heaviestPictures == 0 || bytes <= limits.heaviestPictures)
			}
			(texts, weight) = (texts + 1, weight + clip.text.count)
			return (limits.most == 0 || texts <= limits.most) && weight <= limits.heaviest
		}
	}

	/// Forgets what is past its time.
	public mutating func tidy(_ now: Double) { trim(now) }

	/// Keeps a text just copied, once and first; one that was pinned stays so.
	public mutating func add(_ text: String, isSensitive: Bool = false, now: Double) {
		guard isOn, !isSensitive || limits.keepsSensitive, text.count <= limits.longest, text.contains(where: { !$0.isWhitespace }) else { return }
		let before = all.first { $0.id == text }
		let isPrivate = isSensitive || before?.isSensitive == true
		put(Clip(text: text, at: now, isPinned: before?.isPinned ?? false, isSensitive: isPrivate ? true : nil), now)
	}

	/// Keeps a picture just copied.
	public mutating func add(_ picture: Picture, isSensitive: Bool = false, now: Double) {
		guard limits.takes(bytes: picture.bytes), !isSensitive || limits.keepsSensitive else { return }
		put(Clip(text: "", at: now, isSensitive: isSensitive ? true : nil, picture: picture), now)
	}

	private mutating func put(_ clip: Clip, _ now: Double) {
		all.removeAll { $0.id == clip.id }
		all.insert(clip, at: 0)
		used = nil
		trim(now)
	}

	public mutating func pin(_ id: String, _ isPinned: Bool) {
		for i in all.indices where all[i].id == id { all[i].isPinned = isPinned }
	}

	public mutating func remove(_ id: String) { all.removeAll { $0.id == id } }

	/// Forgets everything but what is pinned.
	public mutating func clear() { all.removeAll { !$0.isPinned } }

	/// Forgets every private copy.
	public mutating func clearSensitive() { all.removeAll { $0.isSensitive == true } }

	/// The files of the pictures kept: any other one is of no use.
	public var files: Set<String> { Set(all.compactMap { $0.picture?.file }) }

	/// What a copy is.
	public func kind(_ clip: Clip) -> ClipRules.Kind { clip.picture == nil ? rules.kind(clip.text) : .image }

	/// The copies that have every word typed, or words that begin so, the pinned ones first. One is also found by its kind.
	/// A private one is found by that alone: a search must not tell what the dots hide.
	public func found(_ search: String) -> [Clip] {
		let asked = Emojis.split(search)
		let kept = asked.isEmpty ? all : all.filter { clip in
			let text = clip.isSensitive == true ? Clips.sensitive : clip.text
			let words = Emojis.split(text + " " + rules.name(kind(clip)))
			return asked.allSatisfy { start in words.contains { $0.hasPrefix(start) } }
		}
		return kept.filter(\.isPinned) + kept.filter { !$0.isPinned }
	}

	private static let sensitive = "sensible"
}
