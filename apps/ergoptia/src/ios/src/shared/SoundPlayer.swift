// apps/ergoptia/src/ios/src/shared/SoundPlayer.swift

import AVFoundation
import KeyboardCore
import UIKit

/// Plays the sounds of the keys, each made in the background before it is asked for: no key ever waits for its sound.
@MainActor
final class SoundPlayer {
	/// What the players at hand were made with.
	private var settings: FeedbackSettings?
	private var players: [FeedbackAnswers.Sound: AVAudioPlayer] = [:]
	private var making: Task<Void, Never>?

	/// Makes ready what these settings may ask for, and forgets the rest.
	func ready(_ answers: FeedbackAnswers, _ settings: FeedbackSettings, own: URL?) {
		guard settings != self.settings else { return }
		self.settings = settings
		making?.cancel()
		players = [:]
		let wanted = answers.wanted(settings)
		guard !wanted.isEmpty || settings.sounds && own != nil else { return }
		let volume = SoundPlayer.volume(settings)
		making = Task { [weak self] in
			if let own { self?.keep(.own, try? Data(contentsOf: own), volume) }
			for sound in wanted {
				guard case .voice(let id, let role, let take) = sound else { continue }
				// The recipe is computed away from the keys.
				let file = await Task.detached(priority: .utility) { answers.file(id, role, take: take, settings) }.value
				guard !Task.isCancelled else { return }
				self?.keep(sound, file, volume)
			}
		}
	}

	/// Plays a sound that is ready; one that is not yet stays silent, for late it would seem to be of another key.
	func play(_ sound: FeedbackAnswers.Sound) {
		// iOS plays it only when its own setting « Touches du clavier » is on.
		if sound == .phone { return UIDevice.current.playInputClick() }
		guard let player = players[sound] else { return }
		player.currentTime = 0
		player.play()
	}

	/// Plays a sound once, whatever the keys have, for the pages of settings.
	func preview(_ sound: FeedbackAnswers.Sound, _ answers: FeedbackAnswers, _ settings: FeedbackSettings, own: URL?) {
		switch sound {
		case .phone: UIDevice.current.playInputClick()
		case .own: keep(sound, own.flatMap { try? Data(contentsOf: $0) }, SoundPlayer.volume(settings))
		case .voice(let id, let role, let take):
			keep(sound, answers.file(id, role, take: take, settings), SoundPlayer.volume(settings))
		}
		if sound != .phone { play(sound) }
	}

	private static func volume(_ settings: FeedbackSettings) -> Float { Float(settings.volume) / 100 }

	private func keep(_ sound: FeedbackAnswers.Sound, _ file: Data?, _ volume: Float) {
		guard let file else { return Store.log.error("the sound chosen cannot be read") }
		do {
			// It mixes with the music of the user, and is silent when the phone is.
			try AVAudioSession.sharedInstance().setCategory(.ambient)
			let player = try AVAudioPlayer(data: file)
			player.volume = volume
			player.prepareToPlay()
			players[sound] = player
		} catch {
			Store.log.error("no sound of a key: \(error)")
		}
	}
}
