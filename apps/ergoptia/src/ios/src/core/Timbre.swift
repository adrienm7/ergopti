// apps/ergoptia/src/ios/src/core/Timbre.swift

import Foundation

/// The recipe of a sound: tones and breaths of noise that the shared data lists, and nothing recorded.
struct SoundRecipe: Decodable, Identifiable, Sendable {
	/// A tone that goes from one pitch to another, or noise when it has none, around a band or not.
	struct Part: Decodable, Sendable {
		let from, to, at, band, narrow, swells: Double?
		let fades, level: Double
		let wave: String?
	}

	let id, name, family: String
	let parts: [Part]
	/// What a key has instead of the parts of a letter, or beside them at its own pitch.
	let roles, adds: [String: [Part]]?
	let scale: [Int]?
	let gain: Double?
	let gains: [String: Double]?
	/// Made for an event, and not offered for the keys.
	let signal: Bool?
	/// « word »: the notes climb with each letter of a word, rather than follow the place of the key.
	let follows: String?

	var climbs: Bool { follows == "word" }
}

/// Makes the samples of a voice, the same as every phone does.
struct Timbre {
	let voice: SoundRecipe
	let rules: FeedbackCatalog.Synthesis
	let roles: [FeedbackCatalog.Role]

	private var scale: [Int] { voice.scale ?? [] }

	private func isLetter(_ role: String) -> Bool { role == roles.first?.id }

	/// How many ways a key has to sound: the notes of a scale for a letter, else a few that no ear takes for a machine.
	func takes(_ role: String) -> Int { !isLetter(role) ? rules.otherTakes : scale.isEmpty ? rules.takes : scale.count }

	/// The samples of one take, from -1 to 1. The first take is the recipe itself, the others are a little beside it.
	func made(_ role: String, take: Int) -> [Float] {
		guard let usual = roles.first(where: { $0.id == role }) else { preconditionFailure("no role \(role)") }
		let own = voice.roles?[role]
		let sings = !scale.isEmpty && isLetter(role)
		var pitch = own == nil ? usual.pitch : 1
		if sings { pitch *= pow(2, Double(scale[take]) / rules.octave) }
		// What is added is written at the pitch it is heard at.
		let parts =
			(own ?? voice.parts).map { (part: $0, pitch: pitch) } + (voice.adds?[role] ?? []).map { (part: $0, pitch: 1.0) }
		let longest = parts.reduce(0) { max($0, ($1.part.at ?? 0) * (1 + rules.moment) + $1.part.fades * rules.over / $1.pitch) }
		var samples = [Double](repeating: 0, count: Int((longest / rules.second * rules.rate).rounded()))
		var noise = Chance(1 + take)
		var beside = Chance(rules.beside + take)
		let varies = take > 0 && !sings
		for (part, pitch) in parts {
			let tone = varies ? beside.near(rules.tone) : 1
			let force = varies ? beside.near(rules.force) : 1
			let moment = varies ? beside.near(rules.moment) : 1
			add(
				part, to: &samples, pitch: pitch * tone, level: part.level * force,
				start: Int((part.at ?? 0) * moment / rules.second * rules.rate), fades: part.fades / pitch / rules.second * rules.rate, &noise)
		}
		return leveled(&samples, gain: (voice.gain ?? 1) * (voice.gains?[role] ?? 1))
	}

	private func add(
		_ part: SoundRecipe.Part, to samples: inout [Double], pitch: Double, level: Double, start: Int, fades: Double, _ noise: inout Chance
	) {
		var band = part.band.map { Band(middle: $0 * pitch, narrow: part.narrow ?? 1, rules) }
		let from = part.from ?? 0
		let to = part.to ?? from
		let swells = (part.swells ?? 0) / rules.second * rules.rate
		let isSquare = part.wave == "square"
		var turn = 0.0
		for i in stride(from: 0, to: samples.count - start, by: 1) {
			let left = exp(-Double(i) / fades)
			var value: Double
			if from == 0 {
				value = 2 * noise.next() - 1
				if band != nil { value = band!.through(value) }
			} else {
				turn += 2 * Double.pi * pitch * (from + (to - from) * (1 - left)) / rules.rate
				value = isSquare ? rules.square.reduce(0) { $0 + sin($1 * turn) / $1 } : sin(turn)
			}
			// A breath comes in gently; what is struck does not.
			samples[i + start] += level * left * value * (Double(i) < swells ? Double(i) / swells : 1)
		}
	}

	/// Rises and ends without a crack, and is as loud as every other.
	private func leveled(_ samples: inout [Double], gain: Double) -> [Float] {
		let rise = rules.rise / rules.second * rules.rate
		var most = 0.0
		for i in samples.indices {
			samples[i] *= min(1, Double(i) / rise) * min(1, Double(samples.count - 1 - i) / rise)
			most = max(most, abs(samples[i]))
		}
		return samples.map { Float($0 * rules.peak * gain / most) }
	}

	/// How far up its scale the next letter of the word is, after this event.
	static func climbed(_ step: Int, _ event: String) -> Int {
		switch event {
		case "letter": return step + 1
		case "back": return max(0, step - 1)
		case "space", "enter": return 0
		default: return step
		}
	}

	/// The note of a key by its place on the row, from 0 at the left to 1 at the right.
	static func note(at place: Double, of notes: Int) -> Int { max(0, min(notes - 1, Int(place * Double(notes)))) }

	/// Lets one part of the noise through, made as loud as the whole again.
	private struct Band {
		private let gain, a1, a2: Double
		private var x1 = 0.0
		private var x2 = 0.0
		private var y1 = 0.0
		private var y2 = 0.0

		init(middle: Double, narrow: Double, _ rules: FeedbackCatalog.Synthesis) {
			let turn = 2 * Double.pi * middle / rules.rate
			let alpha = sin(turn) / (2 * narrow)
			let whole = 1 + alpha
			a1 = -2 * cos(turn) / whole
			a2 = (1 - alpha) / whole
			gain = alpha / whole * min(rules.mostGain, (rules.rate * narrow / (2 * middle)).squareRoot())
		}

		mutating func through(_ x: Double) -> Double {
			let y = gain * (x - x2) - a1 * y1 - a2 * y2
			(x2, x1) = (x1, x)
			(y2, y1) = (y1, y)
			return y
		}
	}
}

/// The chances of java.util.Random, whose rule its documentation gives: the same seed says the same on every phone.
private struct Chance {
	private static let multiplier: UInt64 = 0x5_DEEC_E66D
	private static let mask: UInt64 = (1 << 48) - 1
	private var seed: UInt64

	init(_ seed: Int) { self.seed = (UInt64(seed) ^ Chance.multiplier) & Chance.mask }

	private mutating func bits(_ count: UInt64) -> UInt64 {
		seed = (seed &* Chance.multiplier &+ 0xB) & Chance.mask
		return seed >> (48 - count)
	}

	/// From 0 to 1.
	mutating func next() -> Double {
		let high = bits(26) << 27
		return Double(high + bits(27)) / Double(1 << 53 as UInt64)
	}

	/// Near 1, by at most this share.
	mutating func near(_ most: Double) -> Double { 1 + most * (2 * next() - 1) }
}
