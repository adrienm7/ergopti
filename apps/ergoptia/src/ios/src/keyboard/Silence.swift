// apps/ergoptia/src/ios/src/keyboard/Silence.swift

import Foundation
import KeyboardCore

/// The silences that end a letter, and the steps of the light, on the clock of iOS. One timer at a time, and none while
/// nothing waits.
final class Silence: NSObject, Pause {
	private var timer: Timer?
	private var then: (() -> Void)?
	#if DEBUG || MEASURED
		/// The tests of a slow Mac touch the keys as many times more slowly.
		private let slower = Store.slower
	#else
		private let slower = 1.0
	#endif

	func wait(_ milliseconds: Int, _ then: @escaping () -> Void) {
		stop()
		self.then = then
		timer = Timer.scheduledTimer(
			timeInterval: slower * Double(milliseconds) / 1000, target: self, selector: #selector(end), userInfo: nil, repeats: false)
	}

	func stop() {
		timer?.invalidate()
		(timer, then) = (nil, nil)
	}

	@objc private func end() {
		let then = then
		stop()
		then?()
	}
}
