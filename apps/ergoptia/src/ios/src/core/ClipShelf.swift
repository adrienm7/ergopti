// apps/ergoptia/src/ios/src/core/ClipShelf.swift

import Foundation

/// The page of the copies without its views: what it lists, what each card says and offers, and what a tap does.
public struct ClipShelf {
	/// How the copies are shown, a setting both phones share.
	public enum Style: String {
		case cards, lines, days
	}

	/// Copies under one title, « » for none.
	public struct Section {
		public let title: String
		public fileprivate(set) var clips: [Clips.Clip]
	}

	/// What a card shows.
	public struct Face {
		public let text: String
		public var kind: String?
		public var symbol: String?
		/// Its picture, nil for a text and for one that is hidden.
		public var picture: Clips.Picture?
		/// Its rank among those chosen to be pasted together.
		public var rank: Int?
		public var hasMore: Bool

		/// What VoiceOver reads.
		public var spoken: String { [symbol == Face.pinned ? "Épinglé" : nil, kind, text].compactMap { $0 }.joined(separator: ", ") }

		fileprivate static let pinned = "pin.fill"
		fileprivate static let hidden = "lock.fill"
	}

	/// What can be done with a copy, behind the button at its end.
	public enum Act: Equatable {
		case pin, unpin, show, parts, name, rename, forget, back
	}

	/// What stands at the bottom of the page.
	public enum Foot: Equatable {
		case nothing, back, orderDone
		/// The two buttons of the copies pasted together: what is pasted, and what stands between them.
		case choice(paste: String, join: String)
	}

	/// What a tap on a copy gives.
	public enum Taken: Equatable {
		case text(String)
		case picture(Clips.Picture)
	}

	/// A pinned copy while the user puts them in order.
	public struct Line: Equatable {
		public let id, text: String
	}

	public private(set) var clips: Clips
	public let style: Style
	private let cleans, masks: Bool
	private var join: Int
	/// The copy whose actions are shown, and the private ones shown in clear.
	private var opened: String?
	private var unmasked = Set<String>()
	/// The text whose parts take the place of the list.
	private var whole: String?
	/// Those chosen to be pasted together, in their order; nil while none is being chosen.
	private var chosen: [String]?
	private var isOrdering = false
	/// The copy being named, which the list then shows alone.
	private var named: String?

	public init(clips: Clips, settings: Settings) {
		self.clips = clips
		// The settings refuse a choice that their catalogue does not have.
		style = Style(rawValue: settings.text("clipStyle"))!
		(cleans, masks) = (settings.flag("clipClean"), settings.flag("clipSensitiveMask"))
		join = clips.rules.joins.firstIndex { $0.id == settings.text("clipJoin") }!
	}

	// ======= List =======

	/// - Parameters:
	///   - asked: What is searched, « » for nothing.
	///   - day: How a moment is called where the copies stand under their day.
	public func sections(_ asked: String, day: (Double) -> String = { ClipShelf.day($0) }) -> [Section] {
		if let whole { return [Section(title: Texts.Clips.parts, clips: clips.rules.parts(of: whole).map { Clips.Clip(part: $0.text) })] }
		if let named { return [Section(title: Texts.Clips.named, clips: clips.all.filter { $0.id == named })] }
		let found = clips.found(asked)
		if style != .days { return [Section(title: "", clips: found)] }
		let pinned = found.filter(\.isPinned)
		var sections = pinned.isEmpty ? [] : [Section(title: "Épinglés", clips: pinned)]
		for clip in found where !clip.isPinned {
			let day = day(clip.at)
			if sections.last?.title == day {
				sections[sections.count - 1].clips.append(clip)
			} else {
				sections.append(Section(title: day, clips: [clip]))
			}
		}
		return sections
	}

	/// « Aujourd’hui », « Hier », « Avant-hier », then the date.
	public static func day(_ at: Double, now: Date = Date()) -> String {
		let (date, calendar) = (Date(timeIntervalSinceReferenceDate: at), Calendar.current)
		let ago = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day!
		// A clock put back leaves copies of tomorrow: they have their date.
		if near.indices.contains(ago) { return near[ago] }
		let format = DateFormatter()
		format.locale = Locale(identifier: "fr_FR")
		(format.dateStyle, format.timeStyle) = (.full, .none)
		let day = format.string(from: date)
		return day.prefix(1).uppercased() + day.dropFirst()
	}

	private static let near = ["Aujourd’hui", "Hier", "Avant-hier"]

	/// What takes the place of the list when it is empty, or nil.
	/// - Parameter empty: What to say while there is no copy at all.
	public func notice(_ asked: String, empty: String) -> String? {
		guard whole == nil, clips.found(asked).isEmpty else { return nil }
		return asked.isEmpty ? empty : Texts.Clips.noneWith.with("asked", asked)
	}

	public var isEmpty: Bool { clips.all.isEmpty }
	/// One alone has no order.
	public var hasOrder: Bool { clips.pinned.count > 1 }

	// ======= Cards =======

	private func isMasked(_ clip: Clips.Clip) -> Bool { masks && clip.isSensitive == true && !unmasked.contains(clip.id) }

	private func given(_ clip: Clips.Clip) -> String { cleans && clip.isSensitive != true ? clips.rules.clean(clip.text) : clip.text }

	public func face(_ clip: Clips.Clip) -> Face {
		let kind = clips.kind(clip)
		let rank = chosen?.firstIndex(of: clip.id).map { $0 + 1 }
		let symbol = clip.isPinned ? Face.pinned : clip.isSensitive == true ? Face.hidden : nil
		if let picture = clip.picture {
			return Face(
				text: clip.name ?? clips.rules.name(.image), symbol: symbol, picture: isMasked(clip) ? nil : picture, rank: rank,
				hasMore: chosen == nil)
		}
		let line = given(clip).trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
		return Face(
			text: isMasked(clip) ? Clips.dots : (clip.name.map { "\($0) → " } ?? "") + line,
			kind: kind == .text ? nil : clips.rules.name(kind), symbol: symbol, rank: rank, hasMore: chosen == nil && whole == nil)
	}

	/// Whether the actions of a copy stand in its place.
	public func isOpen(_ clip: Clips.Clip) -> Bool { opened == clip.id && whole == nil && chosen == nil }

	public func acts(_ clip: Clips.Clip) -> [Act] {
		var acts: [Act] = [clip.isPinned ? .unpin : .pin]
		if isMasked(clip) {
			acts.append(.show)
		} else if clip.picture == nil, !clips.rules.parts(of: given(clip)).isEmpty {
			acts.append(.parts)
		}
		return acts + [clip.name == nil ? .name : .rename, .forget, .back]
	}

	/// Shows what can be done with a copy.
	public mutating func open(_ clip: Clips.Clip) { opened = clip.id }

	/// Does what a button of a copy says.
	/// - Returns: Whether the copies changed.
	public mutating func act(_ act: Act, on clip: Clips.Clip) -> Bool {
		opened = nil
		switch act {
		case .pin, .unpin: clips.pin(clip.id, act == .pin)
		case .forget: clips.remove(clip.id)
		case .show: unmasked.insert(clip.id)
		case .parts: whole = given(clip)
		case .name, .rename: named = clip.id
		case .back: break
		}
		return [.pin, .unpin, .forget].contains(act)
	}

	/// The user said how the copy is called.
	public mutating func name(_ clip: Clips.Clip, _ name: String) { clips.name(clip.id, name) }

	/// The name was given, or the user gave it up: the whole list comes back.
	public mutating func endName() { named = nil }

	/// The user touched a copy.
	/// - Returns: What is written or put back, or nil when the tap only changed the page or did nothing.
	public mutating func tap(_ clip: Clips.Clip) -> Taken? {
		guard var chosen else { return opened == clip.id ? nil : take(clip) }
		// A picture is pasted alone.
		if clip.picture != nil { return nil }
		if let place = chosen.firstIndex(of: clip.id) { chosen.remove(at: place) } else { chosen.append(clip.id) }
		self.chosen = chosen
		return nil
	}

	public func take(_ clip: Clips.Clip) -> Taken { clip.picture.map { .picture($0) } ?? .text(given(clip)) }

	// ======= Several together =======

	private var texts: [String] { (chosen ?? []).compactMap { id in clips.all.first { $0.id == id } }.map(given) }

	/// - Parameter isSearching: The keys then need the room.
	public func foot(isSearching: Bool) -> Foot {
		if isSearching { return .nothing }
		if whole != nil { return .back }
		if isOrdering { return .orderDone }
		if chosen == nil { return .nothing }
		let count = texts.count
		return .choice(paste: count == 0 ? Texts.Clips.pick : "Coller (\(count))", join: clips.rules.joins[join].name)
	}

	/// Starts to choose several copies, or gives it up.
	public mutating func choose() {
		isOrdering = false
		chosen = chosen == nil ? [] : nil
	}

	/// The chosen texts as they are pasted, or nil while none is.
	public var pasted: String? { texts.isEmpty ? nil : texts.joined(separator: clips.rules.joins[join].text) }

	/// Puts something else between the texts, and tells what it is as the settings write it.
	public mutating func changeJoin() -> String {
		join = (join + 1) % clips.rules.joins.count
		return clips.rules.joins[join].id
	}

	/// Leaves the parts of a text for the copies.
	public mutating func leaveParts() { whole = nil }

	// ======= Order =======

	/// Shows the pinned copies as lines to move, until the user is done.
	/// - Returns: The lines, or nil when they are already there.
	public mutating func order() -> [Line]? {
		if isOrdering { return nil }
		(whole, chosen, opened) = (nil, nil, nil)
		isOrdering = true
		return clips.pinned.map { Line(id: $0.id, text: face($0).text) }
	}

	public mutating func move(_ line: String, to place: Int) { clips.move(line, to: place) }

	public mutating func endOrder() { isOrdering = false }

	// ======= Emptying =======

	/// Whether pictures could go and leave the texts.
	public var hasPictures: Bool { clips.all.contains { $0.picture != nil && !$0.isPinned } }

	public mutating func forgetPictures() {
		for clip in clips.all where clip.picture != nil && !clip.isPinned { clips.remove(clip.id) }
	}

	/// Forgets everything but what is pinned.
	public mutating func clear() { clips.clear() }
}
