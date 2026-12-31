// apps/ergoptia/src/ios/src/core/Clips.swift

import Foundation

/// The copies the keyboard keeps: how many, for how long, and which ones a search finds. The limits are the settings both
/// phones share, and the rules theirs too (ClipRules).
public struct Clips: Sendable {
	public struct Clip: Codable, Equatable, Sendable {
		/// Empty for a picture.
		public let text: String
		/// When it was copied, in seconds since a fixed day.
		public fileprivate(set) var at: Double
		public var isPinned = false
		/// Whether its application marked it as private: it has a time of its own, and is only written encrypted.
		public var isSensitive: Bool?
		public var picture: Picture?
		/// What the user calls it: typing its beginning offers the text. Nil for one without a name.
		public internal(set) var name: String?
		/// Its place among the pinned ones, or nil until the user orders them: it then stands before the others.
		var rank: Int?

		/// A part of a longer text, shown as a copy of its own.
		public init(part: String) { self.init(text: part, at: 0) }

		init(text: String, at: Double, isPinned: Bool = false, isSensitive: Bool? = nil, picture: Picture? = nil) {
			(self.text, self.at, self.isPinned, self.isSensitive, self.picture) = (text, at, isPinned, isSensitive, picture)
		}

		/// The same place, name and rank as the copy it takes the place of.
		fileprivate func kept(as before: Clip?) -> Clip {
			var clip = self
			(clip.isPinned, clip.name, clip.rank) = (before?.isPinned ?? false, before?.name, before?.rank)
			return clip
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
		fileprivate static let (minute, day) = (60.0, 24.0 * 3600)
		/// No code with the spaces around it is longer.
		fileprivate static let longestCode = Tuning.Clips.longestCode

		fileprivate let days, most, longest, heaviest, sensitive, codes, offered: Int
		fileprivate let keepsPictures: Bool
		fileprivate let pictureDays, mostPictures, largestPicture, heaviestPictures: Int

		public init(_ settings: Settings) {
			(days, most) = (settings.number("clipDays"), settings.number("clipMost"))
			(longest, heaviest) = (settings.number("clipLongest"), settings.number("clipWeight"))
			(sensitive, codes) = (settings.number("clipSensitive"), settings.number("clipCodes"))
			offered = settings.number("offerMinutes")
			keepsPictures = settings.flag("clipPictures")
			(pictureDays, mostPictures) = (settings.number("clipPicturesDays"), settings.number("clipPicturesMost"))
			largestPicture = settings.number("clipPicturesEach") * Limits.mega
			heaviestPictures = settings.number("clipPicturesTotal") * Limits.mega
		}

		public var isOn: Bool { days >= 0 }

		/// What was written before this date is kept no more, not even in a damaged list; nil when copies stay for ever.
		public func end(_ now: Date) -> Date? { days == 0 ? nil : days < 0 ? now : now - Double(days) * Limits.day }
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
	/// The moment of the last copy used or refused: neither it nor any before it is offered again. Kept beside the copies,
	/// since iOS ends a keyboard whenever it likes.
	public var offeredUntil = -Double.greatestFiniteMagnitude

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
	private static let longestMessage = Tuning.Clips.longestMessage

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

	/// How the bar offers what was copied last (offered.cases.json).
	public enum Form: String, Sendable {
		case none, full
		/// A drawing alone, after the words.
		case small
	}

	/// - Parameters:
	///   - isBegun: Whether a key wrote in this field since it was entered.
	///   - isEmpty: Whether the field holds nothing.
	public func form(_ now: Double, isBegun: Bool, isEmpty: Bool) -> Form {
		guard let clip = all.first, clip.at > offeredUntil, now - clip.at < offerSeconds(clip) else { return .none }
		return isBegun && !isEmpty ? .small : .full
	}

	private func offerSeconds(_ clip: Clip) -> Double {
		clip.isSensitive == true ? Double(rules.freshMs) / 1000 : Double(limits.offered) * Limits.minute
	}

	/// The text the bar offers for being copied last: until it is used, refused, replaced or too old, whatever closes the
	/// keyboard. A picture is in the clipboard of iOS already, where the keyboard can write none.
	public func fresh(_ now: Double) -> Clip? {
		form(now, isBegun: false, isEmpty: true) == .none ? nil : all.first.flatMap { $0.picture == nil ? $0 : nil }
	}

	/// What was copied last was used, refused or removed: it is offered no more.
	public mutating func use() { if let last = all.first { offeredUntil = max(offeredUntil, last.at) } }

	/// What the bar offers of the copy just made: the whole of it, then what it holds.
	/// - Parameters:
	///   - hasParts: Whether its parts are offered, `cleans` whether its links lose their trackers.
	///   - hasSensitive: Whether a private one is offered, `masks` whether dots hide it.
	///   - form: Whole, with a cross to refuse it, or small, for the end of the bar.
	public func offers(_ now: Double, hasParts: Bool, cleans: Bool, hasSensitive: Bool, masks: Bool, form: Form = .full) -> [Tip] {
		var tips = form == .none ? [] : texts(now, hasParts: hasParts, cleans: cleans, hasSensitive: hasSensitive, masks: masks)
		guard !tips.isEmpty else { return [] }
		if form == .small { tips = [tips[0]] } else { tips.append(Tip(label: Texts.Clips.refuse, kind: .refuse, removed: "")) }
		tips[tips.count - 1].isSmall = true
		return tips
	}

	private func texts(_ now: Double, hasParts: Bool, cleans: Bool, hasSensitive: Bool, masks: Bool) -> [Tip] {
		guard let clip = fresh(now) else { return [] }
		if clip.isSensitive == true {
			guard hasSensitive else { return [] }
			var tip = Tip(label: masks ? Clips.dots : Clips.brief(clip.text), kind: .copied(clip.text), removed: "")
			tip.isPrivate = true
			return [tip]
		}
		let whole = cleans ? rules.clean(clip.text) : clip.text
		let parts = hasParts ? rules.parts(of: whole).prefix(Clips.mostParts).map { Tip(label: $0.text, kind: .copied($0.text), removed: "") } : []
		return [Tip(label: Clips.brief(whole), kind: .copied(whole), removed: "")] + parts
	}

	/// What the bar offers of the texts whose name begins like the word before the cursor. A private one is never offered so.
	public func named(_ before: String) -> [Tip] {
		let word = String(before.reversed().prefix { $0.isLetter || $0.isNumber }.reversed())
		guard word.count >= Clips.leastOfName else { return [] }
		let start = Emojis.fold(word)
		return all.lazy.filter { $0.isSensitive != true && $0.picture == nil }.compactMap { clip in
			guard let name = clip.name, Emojis.fold(name).hasPrefix(start) else { return nil }
			return Tip(label: "\(name) → \(Clips.brief(clip.text, Clips.shortest))", kind: .saved(clip.text), removed: word)
		}.prefix(Clips.mostParts).map { $0 }
	}

	/// The least letters of a name typed before its text is offered.
	private static let leastOfName = Tuning.Clips.leastOfName
	private static let mostParts = Tuning.Clips.mostParts
	private static let longest = Tuning.Clips.longest
	/// Beside its name, a text is only recalled.
	private static let shortest = Tuning.Clips.shortest
	/// What hides a private copy: always as long, so that it tells nothing.
	public static let dots = "••••••••"

	/// A text on one line, no longer than what a button shows.
	static func brief(_ text: String, _ most: Int = longest) -> String {
		let line = text.prefix(most * 2).split(whereSeparator: \.isWhitespace).joined(separator: " ")
		return line.count > most ? line.prefix(most) + "…" : line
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
		put(Clip(text: text, at: now, isSensitive: isPrivate ? true : nil).kept(as: before), now)
	}

	/// Keeps a picture just copied.
	public mutating func add(_ picture: Picture, isSensitive: Bool = false, now: Double) {
		guard limits.takes(bytes: picture.bytes), !isSensitive || limits.keepsSensitive else { return }
		put(Clip(text: "", at: now, isSensitive: isSensitive ? true : nil, picture: picture), now)
	}

	private mutating func put(_ clip: Clip, _ now: Double) {
		all.removeAll { $0.id == clip.id }
		all.insert(clip, at: 0)
		trim(now)
	}

	public mutating func pin(_ id: String, _ isPinned: Bool) {
		for i in all.indices where all[i].id == id { all[i].isPinned = isPinned }
	}

	/// Names a copy, which is then one to keep. An empty name takes it away, and leaves the copy pinned.
	public mutating func name(_ id: String, _ name: String) {
		let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
		for i in all.indices where all[i].id == id {
			all[i].name = name.isEmpty ? nil : name
			if !name.isEmpty { all[i].isPinned = true }
		}
	}

	/// The pinned copies, in the order the user gave them.
	public var pinned: [Clip] { Clips.ranked(all) }

	/// Moves a pinned copy to a place among the pinned ones.
	public mutating func move(_ id: String, to place: Int) {
		var ids = pinned.map(\.id)
		guard let from = ids.firstIndex(of: id), ids.indices.contains(place) else { preconditionFailure("no pinned copy to move there") }
		ids.insert(ids.remove(at: from), at: place)
		for i in all.indices { all[i].rank = ids.firstIndex(of: all[i].id) ?? all[i].rank }
	}

	/// The pinned ones among some copies, in their order: those of the same rank stay as they are.
	private static func ranked(_ clips: [Clip]) -> [Clip] {
		clips.filter(\.isPinned).enumerated().sorted { ($0.element.rank ?? -1, $0.offset) < ($1.element.rank ?? -1, $1.offset) }.map(\.element)
	}

	public mutating func remove(_ id: String) {
		use()
		all.removeAll { $0.id == id }
	}

	/// What went last and may still come back: the files of its pictures stay until then.
	private var gone: [Clip] = []

	/// Forgets everything but what is pinned, or that too.
	public mutating func clear(withPinned: Bool = false) { take { withPinned || !$0.isPinned } }

	/// Forgets the pictures, but those that are pinned.
	public mutating func clearPictures() { take { $0.picture != nil && !$0.isPinned } }

	private mutating func take(_ goes: (Clip) -> Bool) {
		use()
		gone = all.filter(goes)
		all.removeAll(where: goes)
	}

	/// Puts back what went last, at its place in time. Copied again meanwhile, a text is one copy: what the user had made
	/// of it, at its new place.
	public mutating func restore() {
		for var clip in gone {
			if let i = all.firstIndex(where: { $0.id == clip.id }) { clip.at = all.remove(at: i).at }
			all.insert(clip, at: all.firstIndex { $0.at < clip.at } ?? all.endIndex)
		}
		gone = []
	}

	/// What went comes back no more.
	public mutating func settle() { gone = [] }

	/// Forgets every private copy.
	public mutating func clearSensitive() { all.removeAll { $0.isSensitive == true } }

	/// The files of the pictures kept: any other one is of no use.
	public var files: Set<String> { Set((all + gone).compactMap { $0.picture?.file }) }

	/// What a copy is.
	public func kind(_ clip: Clip) -> ClipRules.Kind { clip.picture == nil ? rules.kind(clip.text) : .image }

	/// The copies that have every word typed, or words that begin so, the pinned ones first. One is also found by its kind.
	/// A private one is found by that alone: a search must not tell what the dots hide.
	public func found(_ search: String) -> [Clip] {
		let asked = Emojis.split(search)
		let kept = asked.isEmpty ? all : all.filter { clip in
			let text = clip.isSensitive == true ? Clips.sensitive : clip.text
			let words = Emojis.split([clip.name ?? "", text, rules.name(kind(clip))].joined(separator: " "))
			return asked.allSatisfy { start in words.contains { $0.hasPrefix(start) } }
		}
		return Clips.ranked(kept) + kept.filter { !$0.isPinned }
	}

	private static let sensitive = "sensible"
}
