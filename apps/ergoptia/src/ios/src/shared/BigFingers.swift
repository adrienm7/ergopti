// apps/ergoptia/src/ios/src/shared/BigFingers.swift

import KeyboardCore
import UIKit

extension SIMD2<Float> {
	init(_ point: CGPoint) { self.init(Float(point.x), Float(point.y)) }
}

extension CGPoint {
	init(_ point: SIMD2<Float>) { self.init(x: CGFloat(point.x), y: CGFloat(point.y)) }
}

extension CGRect {
	init(_ area: Area) {
		self.init(origin: CGPoint(SIMD2(area.left, area.top)), size: CGSize(width: CGFloat(area.width), height: CGFloat(area.height)))
	}
}

/// What the fingers on the big keys ask of the view, always from its own events: the core knows no thread.
extension KeyboardView: @preconcurrency BigFingersHost {
	var width: Float { Float(bounds.width) }

	var least: Float { Float(min(unit.width, unit.height)) }

	func pressSpace(_ key: Key) { delegate?.keyboardView(self, pressed: key, on: nil, touch: nil) }

	func pressTogether(_ keys: [Key]) { delegate?.keyboardView(self, pressedTogether: keys) }

	func moveCursor(by characters: Int) { delegate?.keyboardView(self, movesCursorBy: characters) }

	func opened() { delegate?.keyboardViewFeels(self, .opened) }

	func redraw() { setNeedsDisplay() }

	func after(_ seconds: Double, _ then: @escaping () -> Void) -> () -> Void {
		// The timer calls back on this same thread.
		nonisolated(unsafe) let then = then
		let timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in then() }
		return { timer.invalidate() }
	}
}
