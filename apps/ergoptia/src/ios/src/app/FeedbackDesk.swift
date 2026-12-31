// apps/ergoptia/src/ios/src/app/FeedbackDesk.swift

import AVFoundation
import KeyboardCore
import SwiftUI

/// Lets the pages of settings give what the keys would, and reads what they may give.
@MainActor
final class FeedbackDesk {
	let catalog: FeedbackCatalog
	private let answers: FeedbackAnswers
	private let feedback = Feedback()

	init() throws {
		catalog = try Store.feedback()
		answers = FeedbackAnswers(catalog)
	}

	/// An application may always vibrate: only a keyboard needs full access for it.
	private func chosen(_ settings: Settings) -> FeedbackSettings {
		FeedbackSettings(settings, canVibrate: true, hasOwnSound: Store.ownSound != nil)
	}

	/// Gives what an event does with these settings.
	func give(_ event: String, _ settings: Settings) {
		let chosen = chosen(settings)
		// A new one each time: nothing that was tried before keeps this one silent.
		var answers = FeedbackAnswers(catalog)
		let answer = answers.give(event, now: 0, chosen)
		feedback.tap(answer.taps)
		if let sound = answer.sound { feedback.listen(sound, answers, chosen) }
	}

	/// Lets a sound be heard as the key of an event has it.
	func listen(_ sound: String, like event: String, _ settings: Settings) {
		feedback.listen(catalog.sample(sound, like: event), answers, chosen(settings))
	}

	func feel(_ rhythm: Rhythm, _ settings: Settings) { feedback.tap(catalog.taps(rhythm, chosen(settings))) }

	/// The vibration of this name, or nil.
	func rhythm(_ id: String, _ settings: Settings) -> Rhythm? { answers.rhythm(named: id, chosen(settings)) }

	/// Why a file is no sound of a key, or nil once it is kept.
	func keep(sound: Data) throws -> String? {
		if sound.count > catalog.limits.soundBytes { return Texts.Feedback.heavy }
		guard let player = try? AVAudioPlayer(data: sound), player.duration > 0 else { return Texts.Feedback.noSound }
		if player.duration * 1000 > Double(catalog.limits.soundMs) { return Texts.Feedback.long }
		try Store.save(sound: sound)
		return nil
	}
}

/// How the choices are called.
extension FeedbackDesk {
	/// What a choice is called that names no vibration nor sound, or nil.
	static func plain(_ choice: String, _ id: String) -> String? {
		switch choice {
		case FeedbackChoices.group: return Texts.Feedback.group
		case FeedbackChoices.usual: return Texts.Feedback.usual
		case FeedbackChoices.none: return Texts.Feedback.nothing
		case FeedbackChoices.main: return id == FeedbackChoices.all ? Texts.Feedback.above : Texts.Feedback.main
		default: return nil
		}
	}

	func vibrationName(_ id: String, _ settings: Settings) -> String {
		let choice = settings.choice(felt: true, id)
		return FeedbackDesk.plain(choice, id) ?? rhythm(choice, settings)?.name ?? Texts.Feedback.group
	}

	func soundName(_ id: String, _ settings: Settings) -> String {
		let choice = settings.choice(felt: false, id)
		return FeedbackDesk.plain(choice, id) ?? catalog.soundName(choice) ?? Texts.Feedback.group
	}
}
