// apps/ergoptia/src/ios/src/shared/Feedback.swift

import KeyboardCore
import UIKit

/// What a key gives back: a sound, and taps felt by the finger, which iOS allows a keyboard with full access alone.
@MainActor
final class Feedback {
	/// The force of a stroke at which iOS is asked for all it has: under it, what is felt follows the force.
	private static let full = 2.0 / 3

	private var answers: FeedbackAnswers?
	private var settings: FeedbackSettings?
	private var loading: Task<Void, Never>?
	private let player = SoundPlayer()
	/// Made with the first tap: a keyboard that never vibrates holds none of them.
	private var generators: [Rhythm.Weight: UIImpactFeedbackGenerator] = [:]

	/// Takes what the user chose, and makes ready what it needs, away from the keys; nothing when all is off.
	func ready(_ settings: FeedbackSettings) {
		guard settings != self.settings else { return }
		self.settings = settings
		if let answers { return player.ready(answers, settings, own: Store.ownSound) }
		guard settings.vibrates || settings.sounds, loading == nil else { return }
		loading = Task { [weak self] in
			let made = await Task.detached(priority: .userInitiated) { try? FeedbackAnswers(Store.feedback()) }.value
			guard let self else { return }
			loading = nil
			guard let made else { return Store.log.error("the vibrations and the sounds cannot be read") }
			answers = made
			if let settings = self.settings { player.ready(made, settings, own: Store.ownSound) }
		}
	}

	/// Something happened.
	/// - Parameters:
	///   - place: Where the key is on its row, from 0 to 1.
	///   - isSecret: In a password, where every key gives the same.
	func give(_ happening: Happening, at place: Double = 0, isSecret: Bool = false) {
		guard let settings, settings.vibrates || settings.sounds else { return }
		let now = Int(ProcessInfo.processInfo.systemUptime * 1000)
		guard let answer = answers?.give(happening.rawValue, at: place, isSecret: isSecret, now: now, settings) else { return }
		tap(answer.taps)
		if let sound = answer.sound { player.play(sound) }
	}

	/// Gives taps, the first one at once.
	func tap(_ taps: [Rhythm.Tap]) {
		for tap in taps {
			if tap.at == 0 {
				hit(tap)
			} else {
				DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(tap.at)) { [weak self] in self?.hit(tap) }
			}
		}
	}

	/// Lets a sound be heard now, chosen or not.
	func listen(_ sound: FeedbackAnswers.Sound, _ answers: FeedbackAnswers, _ settings: FeedbackSettings) {
		player.preview(sound, answers, settings, own: Store.ownSound)
	}

	private func hit(_ tap: Rhythm.Tap) {
		let generator = generators[tap.weight] ?? UIImpactFeedbackGenerator(style: Feedback.style(tap.weight))
		generators[tap.weight] = generator
		generator.impactOccurred(intensity: min(1, tap.force / Feedback.full))
		// The next key must be felt at once.
		generator.prepare()
	}

	private static func style(_ weight: Rhythm.Weight) -> UIImpactFeedbackGenerator.FeedbackStyle {
		switch weight {
		case .light: return .light
		case .medium: return .medium
		case .heavy: return .heavy
		}
	}
}
