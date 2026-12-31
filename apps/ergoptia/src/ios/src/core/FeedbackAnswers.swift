// apps/ergoptia/src/ios/src/core/FeedbackAnswers.swift

import Foundation

/// What the user set of the vibrations and of the sounds.
public struct FeedbackSettings: Equatable, Sendable {
	/// Whether iOS lets this keyboard vibrate, and the user wants it.
	public var vibrates = false
	/// The force, in percent, and the length, in milliseconds, of the stroke of a letter.
	public var force, length: Int
	/// Whether Space, Backspace and Enter differ from a letter.
	public var isApart: Bool
	public var felt, heard: FeedbackChoices
	/// The user's own vibrations, each as it is written.
	public var patterns: [String: String]
	public var sounds = false
	/// The sound of the keys: one of ours, the user's own, or that of the phone.
	public var voice: String
	/// In percent.
	public var volume, pitch, variation: Int
	/// Whether the user's own sound is there.
	public var hasOwnSound: Bool

	public init(
		vibrates: Bool, force: Int, length: Int, isApart: Bool, felt: FeedbackChoices, heard: FeedbackChoices, patterns: [String: String],
		sounds: Bool, voice: String, volume: Int, pitch: Int, variation: Int, hasOwnSound: Bool
	) {
		(self.vibrates, self.force, self.length, self.isApart, self.felt) = (vibrates, force, length, isApart, felt)
		(self.heard, self.patterns, self.sounds, self.voice) = (heard, patterns, sounds, voice)
		(self.volume, self.pitch, self.variation, self.hasOwnSound) = (volume, pitch, variation, hasOwnSound)
	}
}

/// Decides what each event gives to the hand and to the ear, one after the other: what matters most wins, and no letter
/// waits for it.
public struct FeedbackAnswers: Sendable {
	/// A sound to play.
	public enum Sound: Hashable, Sendable {
		/// The click of iOS, which has one for every key.
		case phone
		/// The user's own file.
		case own
		/// One of ours, of which this take is played.
		case voice(id: String, role: String, take: Int)
	}

	public struct Answer: Equatable, Sendable {
		public var taps: [Rhythm.Tap] = []
		public var sound: Sound?
	}

	private let catalog: FeedbackCatalog
	private var hand = FeedbackMeeting()
	private var ear = FeedbackMeeting()
	/// How many letters the word has, for a sound that climbs with it.
	private var step = 0
	/// The take each sound had last, never twice in a row.
	private var last: [String: Int] = [:]

	public init(_ catalog: FeedbackCatalog) { self.catalog = catalog }

	/// - Parameters:
	///   - place: Where the key is on its row, from 0 to 1: some sounds are notes.
	///   - isSecret: In a password, where every key gives the same.
	///   - now: In milliseconds.
	public mutating func give(_ event: String, at place: Double = 0, isSecret: Bool = false, now: Int, _ settings: FeedbackSettings) -> Answer {
		guard let happened = catalog.events.first(where: { $0.id == event }) else { preconditionFailure("no event \(event)") }
		var given = happened
		if isSecret {
			guard happened.isKey else { return Answer() }
			given = catalog.events.first { $0.id == Self.letter }!
		}
		let rank = catalog.rank(given.id)
		var answer = Answer()
		if settings.sounds, let voice = voice(of: given, settings),
			ear.takes(rank, isKey: given.isKey, now: now, window: catalog.meets.window)
		{
			answer.sound = sound(voice, given.role, place: isSecret ? 0 : place)
		}
		step = isSecret ? 0 : Timbre.climbed(step, given.id)
		if settings.vibrates, let taps = taps(of: given, settings),
			hand.takes(rank, isKey: given.isKey, now: now, window: catalog.meets.window)
		{
			answer.taps = taps
		}
		return answer
	}

	private static let letter = "letter"

	/// The vibration of this name: a ready-made one, or one of the user's; nil for neither.
	public func rhythm(named id: String, _ settings: FeedbackSettings) -> Rhythm? {
		if let ready = catalog.patterns.first(where: { $0.id == id }) {
			return Rhythm(name: ready.name, strokes: ready.strokes.map(Rhythm.Stroke.init))
		}
		return settings.patterns[id].flatMap { Rhythm($0, limits: catalog.limits) }
	}

	private func base(of event: FeedbackCatalog.Event) -> FeedbackCatalog.Base? { catalog.bases.first { $0.id == event.base } }

	private func taps(of event: FeedbackCatalog.Event, _ settings: FeedbackSettings) -> [Rhythm.Tap]? {
		let base = base(of: event)
		let choice = settings.felt.of(event, usually: base != nil ? FeedbackChoices.main : event.first.isEmpty ? FeedbackChoices.none : event.first) { rhythm(named: $0, settings) != nil }
		if choice == FeedbackChoices.none { return nil }
		guard choice == FeedbackChoices.main else { return rhythm(named: choice, settings)?.taps(overall: settings.force, catalog) }
		let letter = catalog.bases[0]
		// Another key is a letter unless the user tells them apart; what is no key keeps its own.
		let isPlain = base == nil || base!.heard && !settings.isApart
		// Its strokes hold the force already.
		return Rhythm(isPlain ? letter : base!, force: settings.force, length: settings.length, limits: catalog.limits)
			.taps(overall: catalog.limits.mostForce, catalog)
	}

	private func voice(of event: FeedbackCatalog.Event, _ settings: FeedbackSettings) -> String? {
		func exists(_ id: String) -> Bool {
			id == catalog.sounds.own.id ? settings.hasOwnSound : catalog.voices.contains { $0.id == id }
		}
		let choice = settings.heard.of(event, usually: base(of: event)?.heard == true ? FeedbackChoices.main : FeedbackChoices.none, exists: exists)
		if choice == FeedbackChoices.none { return nil }
		guard choice == FeedbackChoices.main else { return choice }
		return exists(settings.voice) ? settings.voice : catalog.sounds.phone.id
	}

	private mutating func sound(_ voice: String, _ role: String, place: Double) -> Sound {
		if voice == catalog.sounds.phone.id { return .phone }
		if voice == catalog.sounds.own.id { return .own }
		let timbre = timbre(voice)
		let count = timbre.takes(role)
		guard role == catalog.roles[0].id, let notes = timbre.voice.scale else {
			let next = last[voice + role].map { ($0 + 1 + Int.random(in: 0..<max(1, count - 1))) % count } ?? 0
			last[voice + role] = next
			return .voice(id: voice, role: role, take: next)
		}
		return .voice(id: voice, role: role, take: timbre.voice.climbs ? step % count : Timbre.note(at: place, of: notes.count))
	}

	private func timbre(_ id: String) -> Timbre {
		guard let voice = catalog.voices.first(where: { $0.id == id }) else { preconditionFailure("no sound \(id)") }
		return Timbre(voice: voice, rules: catalog.synthesis, roles: catalog.roles)
	}

	/// The slowest and the fastest a sound is played.
	private static let speeds = 0.5...2.0
	/// Spreads the takes evenly over the variation, however many they are.
	private static let golden = 0.618_033_988_749_895

	/// A sound of ours as a file to play, at the pitch the user wants: played faster, it is higher.
	public func file(_ id: String, _ role: String, take: Int, _ settings: FeedbackSettings) -> Data {
		let timbre = timbre(id)
		let whole = Double(catalog.limits.mostForce)
		// A note stays in tune with the others.
		let isNote = role == catalog.roles[0].id && timbre.voice.scale != nil
		let place = (Double(take + 1) * Self.golden).truncatingRemainder(dividingBy: 1)
		let moved = isNote ? 0 : Double(settings.variation) / whole * (2 * place - 1)
		let speed = min(max(Double(settings.pitch) / whole * (1 + moved), Self.speeds.lowerBound), Self.speeds.upperBound)
		let samples = timbre.made(role, take: take).map { Int16((Double($0) * Double(Int16.max)).rounded()) }
		return Wave.file(samples, rate: Int((catalog.synthesis.rate * speed).rounded()))
	}

	/// Every sound that these settings may ask for, to have it ready before the first key.
	public func wanted(_ settings: FeedbackSettings) -> [Sound] {
		guard settings.sounds else { return [] }
		var made: [Sound] = []
		for event in catalog.events {
			guard let voice = voice(of: event, settings), voice != catalog.sounds.phone.id, voice != catalog.sounds.own.id else { continue }
			for take in 0..<timbre(voice).takes(event.role) {
				let sound = Sound.voice(id: voice, role: event.role, take: take)
				if !made.contains(sound) { made.append(sound) }
			}
		}
		return made
	}
}
