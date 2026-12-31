// apps/ergoptia/src/ios/src/core/HeldLayer.swift

import Foundation

/// How the layers of the computers read on a phone (navigation.json).
public struct NavigationRules: Decodable {
	struct Pair: Decodable {
		let id, does: String
	}
	struct Chord: Decodable {
		let keys, does: String
	}
	struct Borrow: Decodable {
		let code, from: String
	}
	struct Limit: Decodable {
		let id: String
		let actions: [String]
	}
	struct Why: Decodable {
		let id, name: String
	}

	/// The system whose entries a phone reads, and the layer a held key opens.
	public let reads: String
	let layer: String
	/// The layer the keyboard ships, by the name of its file.
	public let file: String
	/// The lines that begin the file of a layer changed here.
	public let heading: [String]
	let actions, selecting: [Pair]
	/// The reason of an action no phone has, and of keys sent as they are.
	let unknown, keys: String
	/// How a count is said, « {n} » in it.
	let times: String
	let chords: [Chord]
	let borrows: [Borrow]
	let limits: [Limit]
	/// The actions a held key does again, those of gestures.json.
	let repeats: [String]
	/// Every action of the keyboard, with its name.
	let known: [Why]
	let whys: [Why]

	public init(json: Data) throws { self = try JSONDecoder().decode(NavigationRules.self, from: json) }

	/// The line that says a reason.
	public func says(_ why: String) -> String? { whys.first { $0.id == why }?.name }

	/// The name of an action, as the settings give it.
	func name(_ action: String) -> String? { known.first { $0.id == action }?.name }
}

/// What the keys do on iOS while a layer of the computers is held: the actions of a layer file become those of the
/// keyboard, and what iOS lets no keyboard do says why instead of doing nothing in silence.
public struct HeldLayer {
	/// What a key does.
	public enum Deed: Equatable {
		/// An action of the keyboard (gestures.json); `repeats` for one a held key does again and a count multiplies.
		case act(String, repeats: Bool)
		/// How many times the next action runs.
		case count(Int)
		/// Nothing: one of the reasons of navigation.json, and the action when the keyboard has one of that name.
		case refused(String, of: String?)
	}

	private let keys: [String: LayerFile.Binding]
	private let rules: NavigationRules
	private let words: LayerVocabulary

	/// The layer that a held key opens, in a file; nil is a file that is not there.
	public init(_ text: String?, rules: NavigationRules, words: LayerVocabulary) {
		self.init(LayerFile(text, platform: rules.reads, words: words), rules: rules, words: words)
	}

	init(_ file: LayerFile, rules: NavigationRules, words: LayerVocabulary) {
		keys = file.layers[rules.layer] ?? [:]
		self.rules = rules
		self.words = words
	}

	/// What a key does, by its place; nil for one the layer leaves free. While selecting, a move selects.
	public func deed(_ code: String, selecting: Bool = false) -> Deed? {
		let borrowed = rules.borrows.first { $0.code == code }.flatMap { keys[$0.from] }
		guard let key = keys[code] ?? borrowed else { return nil }
		if key.count > 0 { return .count(key.count) }
		if let own = key.action, own.hasPrefix(LayerFile.phone) {
			let action = String(own.dropFirst(LayerFile.phone.count))
			return rules.name(action) == nil ? .refused(rules.unknown, of: nil) : act(action, false, selecting)
		}
		if let name = key.action ?? named(key.chords) {
			guard let does = rules.actions.first(where: { $0.id == name })?.does, !does.isEmpty else { return .refused(rules.unknown, of: nil) }
			return act(does, words.actions[name]?.repeats == true, selecting)
		}
		let sent = key.chords.joined(separator: ",")
		guard let own = rules.chords.first(where: { $0.keys == sent }) else { return .refused(rules.keys, of: nil) }
		return act(own.does, false, selecting)
	}

	/// What an action of the keyboard does by itself.
	func deed(doing action: String) -> Deed { act(action, false, false) }

	/// Every key the layer gives something to.
	public var codes: Set<String> { Set(keys.keys).union(rules.borrows.map(\.code).filter { deed($0) != nil }) }

	/// What a screen reader says of a key, with the reason of one that iOS does not let do anything.
	public func name(_ deed: Deed) -> String {
		switch deed {
		case .act(let action, _): return rules.name(action) ?? action
		case .count(let count): return rules.times.replacingOccurrences(of: "{n}", with: "\(count)")
		case .refused(let why, let action): return [action.flatMap(rules.name), rules.says(why)].compactMap { $0 }.joined(separator: ". ")
		}
	}

	/// The move that selects when it is done with this action; the action itself for the others.
	func move(_ action: String) -> String { rules.selecting.first { $0.does == action }?.id ?? action }

	/// The line that says why a key does nothing.
	public func says(_ why: String) -> String? { rules.says(why) }

	/// The action of the computers that sends these keys.
	private func named(_ chords: [String]) -> String? {
		let system = words.place(rules.reads), sent = LayerFile.keys + chords.joined(separator: ",")
		return words.actions.values.filter { $0.does[system] == sent }.map(\.id).min()
	}

	private func act(_ action: String, _ repeats: Bool, _ selecting: Bool) -> Deed {
		let done = selecting ? rules.selecting.first { $0.id == action }?.does ?? action : action
		if let limit = rules.limits.first(where: { $0.actions.contains(done) }) { return .refused(limit.id, of: done) }
		return .act(done, repeats: repeats || rules.repeats.contains(done))
	}
}

/// The layer a held key opens, and the sign of each action.
public struct LayerBook {
	public let layer: HeldLayer
	public let signs: ActionSigns

	public init(layer: HeldLayer, signs: ActionSigns) { (self.layer, self.signs) = (layer, signs) }
}
