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
	/// - Parameters:
	///   - rate: The speed, 1 being the usual one.
	///   - languages: Those of the keyboard in use, among which the text is; none for who has one keyboard.
	func toggle(_ text: String, rate: Double, languages: [String]) {
		if isUsed, voice.isSpeaking { return stop() }
		isUsed = true
		let words = AVSpeechUtterance(string: text)
		let recognizer = NLLanguageRecognizer()
		recognizer.languageConstraints = languages.map { NLLanguage($0) }
		recognizer.processString(text)
		let language = recognizer.dominantLanguage?.rawValue ?? languages.first
		words.voice = language.flatMap { AVSpeechSynthesisVoice(language: $0) }
		words.rate = min(AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * Float(Voice.rate(rate)))
		voice.speak(words)
	}

	func stop() { if isUsed { voice.stopSpeaking(at: .immediate) } }
}
