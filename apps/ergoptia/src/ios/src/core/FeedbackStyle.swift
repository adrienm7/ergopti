// apps/ergoptia/src/ios/src/core/FeedbackStyle.swift

import Foundation

/// A whole style of vibrations and sounds: the settings it says, the others of the same family being as they are until the
/// user chooses. It goes from phone to phone as a file, with the user's own vibrations and nothing else.
public struct FeedbackStyle: Equatable, Sendable {
	/// Why a file is no style to take.
	public enum Refusal: Error, Equatable { case wrong, tooMany }

	private struct Content: Codable {
		let kind: String
		let format: Int
		let settings: [String: SettingsCatalog.Value]
		let patterns: [String: String]
	}

	public static let patterns = "vibration_patterns"
	static let felt = "vibrate_events"
	static let heard = "sound_events"

	private var values: [String: SettingsCatalog.Value]

	/// What a ready-made one says, as « setting=value ».
	public init(_ style: FeedbackCatalog.Style) {
		values = [:]
		for line in style.set {
			let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
			values[parts[0]] = parts[1] == "true" ? .flag(true) : parts[1] == "false" ? .flag(false) : Int(parts[1]).map { .number($0) } ?? .text(parts[1])
		}
	}

	/// What the user has, the own vibrations included.
	public init(now settings: Settings, _ catalog: FeedbackCatalog) {
		values = [:]
		for id in catalog.settings + [Self.patterns] where settings.has(id) && settings.isChosen(id) { values[id] = settings[id] }
	}

	/// The style a file says, its vibrations beside those that are here; a file with anything else is refused whole. What
	/// iOS does not have is left out.
	public init(file: Data, _ settings: Settings, _ catalog: FeedbackCatalog) throws {
		guard file.count <= catalog.limits.styleBytes, let content = try? JSONDecoder().decode(Content.self, from: file),
			content.kind == catalog.file.kind, content.format == catalog.file.format,
			content.settings.keys.allSatisfy(catalog.settings.contains),
			content.settings.allSatisfy({ !settings.has($0) || settings.accepts($1, for: $0) }),
			content.patterns.values.allSatisfy({ Rhythm($0, limits: catalog.limits) != nil })
		else { throw Refusal.wrong }
		values = content.settings.filter { settings.has($0.key) }
		var own = Self.own(settings)
		var names: [String: String] = [:]
		for (id, rhythm) in content.patterns.sorted(by: { $0.key < $1.key }) {
			let name = own.first { $0.value == rhythm }?.key ?? Self.free(own, catalog)
			(own[name], names[id]) = (rhythm, name)
		}
		guard own.count <= catalog.limits.patterns else { throw Refusal.tooMany }
		values[Self.patterns] = .text(Self.text(own))
		if case .text(let text) = values[Self.felt] {
			guard let felt = try? JSONDecoder().decode([String: String].self, from: Data(text.utf8)) else { throw Refusal.wrong }
			values[Self.felt] = .text(Self.text(felt.mapValues { names[$0] ?? $0 }))
		}
		if case .text(let text) = values[Self.heard], (try? FeedbackChoices(text)) == nil { throw Refusal.wrong }
	}

	/// Puts it in the place of what there was. The own vibrations stay, unless it says others.
	public func wear(_ settings: inout Settings, _ catalog: FeedbackCatalog) {
		for id in catalog.settings where settings.has(id) { settings.restore(id) }
		if values[Self.patterns] != nil { settings.restore(Self.patterns) }
		for (id, value) in values where settings.has(id) { settings[id] = value }
	}

	public func file(_ catalog: FeedbackCatalog) throws -> Data {
		var own: [String: String] = [:]
		if case .text(let text) = values[Self.patterns] { own = try JSONDecoder().decode([String: String].self, from: Data(text.utf8)) }
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
		return try encoder.encode(
			Content(kind: catalog.file.kind, format: catalog.file.format, settings: values.filter { $0.key != Self.patterns }, patterns: own))
	}

	// ======= The user's own vibrations =======

	/// The user's own vibrations, each as it is written.
	public static func own(_ settings: Settings) -> [String: String] {
		(try? JSONDecoder().decode([String: String].self, from: Data(settings.text(patterns).utf8))) ?? [:]
	}

	/// Keeps a vibration, or removes the one of this name.
	/// - Returns: Its name, a new one when it had none; nil when there are too many.
	@discardableResult
	public static func keep(_ rhythm: Rhythm?, as id: String?, _ settings: inout Settings, _ catalog: FeedbackCatalog) -> String? {
		var own = own(settings)
		let name = id ?? free(own, catalog)
		own[name] = rhythm?.written
		guard own.count <= catalog.limits.patterns else { return nil }
		settings[patterns] = .text(text(own))
		return name
	}

	/// The first name no own vibration has.
	private static func free(_ own: [String: String], _ catalog: FeedbackCatalog) -> String {
		var number = 1
		while own[catalog.file.own + String(number)] != nil { number += 1 }
		return catalog.file.own + String(number)
	}

	static func text(_ choices: [String: String]) -> String {
		let encoder = JSONEncoder()
		// The same choices always make the same text.
		encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
		guard let made = try? encoder.encode(choices) else { preconditionFailure("texts always make an object") }
		return String(decoding: made, as: UTF8.self)
	}
}

extension FeedbackSettings {
	/// What the settings say of the vibrations and of the sounds.
	/// - Parameters:
	///   - canVibrate: Whether iOS lets this keyboard vibrate.
	///   - hasOwnSound: Whether the user's own sound is there.
	public init(_ settings: Settings, canVibrate: Bool, hasOwnSound: Bool) {
		// A text that cannot be read chooses nothing: the keys are then as usual.
		func choices(_ id: String) -> FeedbackChoices { (try? FeedbackChoices(settings.text(id))) ?? .atFirst }
		self.init(
			vibrates: canVibrate && settings.flag("vibrate"), force: settings.number("vibrateForce"), length: settings.number("vibrateLength"),
			isApart: settings.flag("vibrateApart"), felt: choices(FeedbackStyle.felt), heard: choices(FeedbackStyle.heard),
			patterns: FeedbackStyle.own(settings), sounds: settings.flag("sound"), voice: settings.text("soundSet"),
			volume: settings.number("soundVolume"), pitch: settings.number("sound_pitch"), variation: settings.number("sound_variation"),
			hasOwnSound: hasOwnSound)
	}
}

extension Settings {
	/// What an event, a group or all of them give, to the hand or to the ear.
	public func choice(felt: Bool, _ id: String) -> String {
		((try? FeedbackChoices(text(felt ? FeedbackStyle.felt : FeedbackStyle.heard))) ?? .atFirst)[id]
	}

	public mutating func choose(felt: Bool, _ id: String, _ choice: String) {
		let side = felt ? FeedbackStyle.felt : FeedbackStyle.heard
		var choices = (try? FeedbackChoices(text(side))) ?? .atFirst
		choices[id] = choice
		self[side] = .text(choices.text)
	}
}
