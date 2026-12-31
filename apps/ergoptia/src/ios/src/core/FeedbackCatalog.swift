// apps/ergoptia/src/ios/src/core/FeedbackCatalog.swift

import Foundation

/// What both phones give back to the hand and to the ear (feedback.json): the events, the vibrations, the sounds and the
/// ready-made styles. The names of the fields are those of the file.
public struct FeedbackCatalog: Decodable, Sendable {
	/// Something that has an identity and a name to read.
	public struct Group: Decodable, Identifiable, Sendable {
		public let id, name: String
	}

	/// Something that may happen, the most important first.
	public struct Event: Decodable, Identifiable, Sendable {
		public let id, group, name: String
		/// What it gives while the user chose nothing: a base, or nothing when it is empty.
		let base, role: String
		/// The vibration of an event without a base, while the user chose nothing; or nothing when it is empty.
		let first: String
		/// A key going down: two of them never wait for each other.
		let key: Bool?

		var isKey: Bool { key ?? false }
	}

	/// How an event differs from the letter while the user chose nothing.
	struct Base: Decodable, Sendable {
		let id: String
		let longer, stronger: Double
		let heard: Bool
	}

	struct Role: Decodable, Sendable {
		let id: String
		let pitch: Double
	}

	/// A ready-made vibration.
	struct Pattern: Decodable, Sendable {
		let id, name: String
		let strokes: [[Int]]
	}

	/// Everything set at once, as « setting=value ».
	public struct Style: Decodable, Identifiable, Sendable {
		public let id, name, help: String
		/// The theme that goes with it, which is only suggested.
		let theme: String?
		let set: [String]
	}

	public struct Limits: Decodable, Sendable {
		let name: Int
		public let strokes, leastLength, mostLength, mostPause, leastForce, mostForce, mostTotal: Int
		public let patterns, soundMs, soundBytes, firstPause, step, leap, drawn, styleBytes: Int
		let first: [Int]
	}

	struct Synthesis: Decodable, Sendable {
		let rate, over, rise, peak, tone, force, moment, mostGain, octave, second: Double
		let square: [Double]
		let takes, otherTakes, beside: Int
	}

	struct Devices: Decodable, Sendable {
		let tapEach, light, medium: Int
	}

	/// A key that lets an event be tried.
	public struct Try: Decodable, Sendable {
		public let event, name: String
	}

	/// A style as a file.
	struct File: Decodable, Sendable {
		let kind, own: String
		let format: Int
	}

	struct Meets: Decodable, Sendable {
		let window: Int
	}

	struct Sounds: Decodable, Sendable {
		let phone, own: Group
	}

	let meets: Meets
	public let limits: Limits
	/// The settings that a style holds.
	public let settings: [String]
	let synthesis: Synthesis
	let devices: Devices
	let file: File
	let sounds: Sounds
	let roles: [Role]
	public let groups: [Group]
	let bases: [Base]
	public let events: [Event]
	let patterns: [Pattern]
	/// The families of the sounds, in the order of the lists.
	public let families: [Group]
	let voices: [SoundRecipe]
	public let styles: [Style]
	public let tries: [Try]

	public init(json: Data) throws { self = try JSONDecoder().decode(FeedbackCatalog.self, from: json) }

	/// The place of an event, the first being the most important.
	func rank(_ event: String) -> Int {
		guard let place = events.firstIndex(where: { $0.id == event }) else { preconditionFailure("no event \(event)") }
		return place
	}
}
