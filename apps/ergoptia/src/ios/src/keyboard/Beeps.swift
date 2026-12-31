// apps/ergoptia/src/ios/src/keyboard/Beeps.swift

import AVFoundation
import KeyboardCore

/// The sounds of the Morse code. Each is made when it is first heard, and takes a few kilobytes.
@MainActor
final class Beeps {
	/// As Android plays them: the two notes of the 5 of a telephone.
	private static let notes = [770.0, 1336.0]

	private var players: [Int: AVAudioPlayer] = [:]

	func play(_ milliseconds: Int) {
		do {
			let player = try players[milliseconds] ?? made(milliseconds)
			players[milliseconds] = player
			player.currentTime = 0
			player.play()
		} catch {
			Log.error("sounds", "No sound of \(milliseconds) ms.", error)
		}
	}

	private func made(_ milliseconds: Int) throws -> AVAudioPlayer {
		// It mixes with the music of the user, and is silent when the phone is.
		try AVAudioSession.sharedInstance().setCategory(.ambient)
		return try AVAudioPlayer(data: Wave.sound(Beeps.notes, milliseconds: milliseconds))
	}
}
