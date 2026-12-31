// apps/ergoptia/src/ios/src/core/FeedbackLists.swift

import Foundation

/// The vibrations and the sounds as the pages of settings list them.
extension FeedbackCatalog {
	/// A family of sounds with those of it that are shown.
	public struct Shelf: Identifiable, Sendable {
		public let family: Group
		public let sounds: [Group]

		public var id: String { family.id }
	}

	/// What finds a sound among many.
	public struct Asked: Equatable, Sendable {
		/// Letters of its name or of its family, whatever their capitals and accents.
		public var text = ""
		/// Whether only the sounds the user marked are wanted.
		public var isFavorite = false
		/// Whether only what is made for a key is wanted.
		public var isForKeys: Bool

		public init(isForKeys: Bool) { self.isForKeys = isForKeys }
	}

	private static let favorites = "sound_favorites"
	private static let between = ","

	/// The sounds that are asked for, by family; a family without any is left out.
	public func shelves(_ asked: Asked, _ settings: Settings) -> [Shelf] {
		let text = Emojis.fold(asked.text.trimmingCharacters(in: .whitespaces))
		let liked = Self.liked(settings)
		return families.compactMap { family in
			let isWhole = Emojis.fold(family.name).contains(text)
			let sounds = voices.filter { voice in
				voice.family == family.id && !(asked.isForKeys && voice.signal == true) && !(asked.isFavorite && !liked.contains(voice.id))
					&& (text.isEmpty || isWhole || Emojis.fold(voice.name).contains(text))
			}
			return sounds.isEmpty ? nil : Shelf(family: family, sounds: sounds.map { Group(id: $0.id, name: $0.name) })
		}
	}

	/// The sounds the user marked.
	public static func liked(_ settings: Settings) -> Set<String> { Set(settings.text(favorites).split(separator: between).map(String.init)) }

	/// Marks a sound, or no longer.
	public static func like(_ id: String, _ settings: inout Settings) {
		let liked = liked(settings).symmetricDifference([id])
		settings[favorites] = .text(liked.sorted().joined(separator: between))
	}

	/// The ready-made vibrations, each with its strokes.
	public var rhythms: [(id: String, rhythm: Rhythm)] {
		patterns.map { ($0.id, Rhythm(name: $0.name, strokes: $0.strokes.map(Rhythm.Stroke.init))) }
	}

	public var phoneSound: Group { sounds.phone }
	public var ownSound: Group { sounds.own }

	/// How a sound is called, or nil for none of ours.
	public func soundName(_ id: String) -> String? { ([sounds.phone, sounds.own].first { $0.id == id }?.name) ?? voices.first { $0.id == id }?.name }

	/// The sound that lets a voice be heard as the key of an event has it.
	public func sample(_ id: String, like event: String) -> FeedbackAnswers.Sound {
		if id == sounds.phone.id { return .phone }
		if id == sounds.own.id { return .own }
		return .voice(id: id, role: events[rank(event)].role, take: 0)
	}

	/// The events of a group, the most important first.
	public func events(of group: Group) -> [Event] { events.filter { $0.group == group.id } }

	/// What the choices that name no vibration nor sound mean for an event, a group or all of them, the first being what
	/// stands until the user chooses.
	public static func plain(_ id: String) -> [String] {
		if id == FeedbackChoices.all { return [FeedbackChoices.main, FeedbackChoices.none] }
		let first = id.hasPrefix(FeedbackChoices.ofGroup) ? FeedbackChoices.usual : FeedbackChoices.group
		return [first] + [FeedbackChoices.usual, FeedbackChoices.none, FeedbackChoices.main].filter { $0 != first }
	}

	/// The first stroke of a vibration being made, and the one that follows others.
	public var firstStroke: Rhythm.Stroke { Rhythm.Stroke(limits.first) }

	/// Whether a vibration may be kept as it is.
	public func allows(_ rhythm: Rhythm) -> Bool { Rhythm(rhythm.written, limits: limits) == rhythm }

	/// A vibration as the user made it, as strong as the settings say.
	public func taps(_ rhythm: Rhythm, _ settings: FeedbackSettings) -> [Rhythm.Tap] { rhythm.taps(overall: settings.force, self) }
}
