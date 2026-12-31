// apps/ergoptia/src/ios/src/keyboard/Speech.swift

import AVFoundation
import KeyboardCore
import NaturalLanguage

/// Reads a text aloud with the voices of iOS, which are on the device. Nothing is loaded before the first text.
@MainActor
final class Speech {
	private lazy var voice = AVSpeechSynthesizer()
	private var isUsed = false

	/// Reads, or stops when it is already reading.
	/// - Parameter rate: The speed, 1 being the usual one.
	func toggle(_ text: String, rate: Double) {
		if isUsed, voice.isSpeaking { return stop() }
		isUsed = true
		let words = AVSpeechUtterance(string: text)
		let language = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue
		words.voice = language.flatMap { AVSpeechSynthesisVoice(language: $0) }
		words.rate = min(AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * Float(Voice.rate(rate)))
		voice.speak(words)
	}

	/// Says a key at once: the one the finger just left is no longer waited for.
	func say(_ key: String, rate: Double) {
		stop()
		toggle(key, rate: rate)
	}

	func stop() { if isUsed { voice.stopSpeaking(at: .immediate) } }
}
