// apps/ergoptia/src/ios/src/shared/Feedback.swift

import UIKit

/// What a key gives back: the click of iOS, and a tap felt by the finger, which iOS allows a keyboard with full access alone.
@MainActor
final class Feedback {
	enum Touch {
		/// A key goes down; a long press or a slide opened something; what was done is no letter.
		case key, opened, refused
		/// A key where an index finger rests goes down.
		case bump
	}

	private static let strength: CGFloat = 0.6
	/// Made with the first tap: a keyboard that never vibrates holds none of them.
	private lazy var light = UIImpactFeedbackGenerator(style: .light)
	private lazy var strong = UIImpactFeedbackGenerator(style: .medium)
	private lazy var wrong = UINotificationFeedbackGenerator()

	func give(_ touch: Touch, sounds: Bool, vibrates: Bool) {
		// iOS plays it only when its own setting « Touches du clavier » is on.
		if sounds, touch == .key || touch == .bump { UIDevice.current.playInputClick() }
		guard vibrates else { return }
		if touch == .refused { return wrong.notificationOccurred(.error) }
		let generator = touch == .key ? light : strong
		generator.impactOccurred(intensity: Feedback.strength)
		// The next key must be felt at once.
		generator.prepare()
	}
}
