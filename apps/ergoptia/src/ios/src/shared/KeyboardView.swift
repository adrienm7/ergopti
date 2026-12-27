// apps/ergoptia/src/ios/src/shared/KeyboardView.swift

import KeyboardCore
import UIKit

/// What the view asks of its owner.
@MainActor
protocol KeyboardViewDelegate: AnyObject {
	func keyboardView(_ view: KeyboardView, pressed key: Key, on level: Layout.Level?, touch: (x: Float, y: Float)?)
	/// The letters expected next, for the area of each key.
	func likelyLetters() -> [String: Float]
	/// Moves the cursor while a finger slides on Space.
	func keyboardView(_ view: KeyboardView, movesCursorBy characters: Int)
}

/// Draws the keys in one picture and follows the fingers. One view and no
/// object per key: a keyboard extension counts every megabyte.
final class KeyboardView: UIView, UIInputViewAudioFeedback {
	/// Shares of a key.
	private enum Ratio {
		static let gap: CGFloat = 0.06
		static let text: CGFloat = 0.42
		static let command: CGFloat = 0.28
		static let symbol: CGFloat = 0.36
		static let corner: CGFloat = 0.22
		static let cornerInset: CGFloat = 0.1
		static let bubble: CGFloat = 1.35
		static let line: CGFloat = 0.08
	}

	private static let widestText: CGFloat = 26
	private static let repeatDelay = 0.4
	private static let repeatPeriod = 0.07
	/// A slide this long, in key heights, opens a layer.
	private static let slide: CGFloat = 0.6
	/// The width a finger crosses on Space for one character.
	private static let cursorStep: CGFloat = 10
	private static let repeating: Set<KeyKind> = [.back, .word, .delete, .deleteWord, .left, .right, .up, .down, .wordLeft, .wordRight]

	/// A finger on the keys.
	private struct Press {
		let key: Key
		let start: CGPoint
		var level: Layout.Level?
		/// Whether the key was already written, by repetition or by a slide of the cursor.
		var isSpent = false
		var movedCursor = 0
	}

	weak var delegate: KeyboardViewDelegate?
	private let model: KeyboardModel
	private var presses: [UITouch: Press] = [:]
	private var order: [UITouch] = []
	private var timers: [UITouch: Timer] = [:]
	private var keyElements: [KeyElement] = []

	var look: Look { didSet { refresh() } }
	var enableInputClicksWhenVisible: Bool { true }

	init(model: KeyboardModel, look: Look) {
		self.model = model
		self.look = look
		super.init(frame: .zero)
		isMultipleTouchEnabled = true
		contentMode = .redraw
		isOpaque = false
		// The palette is sRGB: the wide colors a view draws in by itself take twice the memory.
		layer.contentsFormat = .RGBA8Uint
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	var idealHeight: CGFloat { CGFloat(model.board.height) * look.keyHeight }

	/// Draws again after the model changed.
	func refresh() {
		setNeedsDisplay()
		keyElements = []
	}

	// ======= Places =======

	private var unit: CGSize {
		CGSize(width: bounds.width / CGFloat(model.board.width), height: bounds.height / CGFloat(model.board.height))
	}

	private func frame(_ key: Key) -> CGRect {
		let unit = unit
		// Edges and gaps stand on whole pixels: every gap is then as wide as the others.
		let scale = max(1, traitCollection.displayScale)
		func snap(_ length: CGFloat) -> CGFloat { (length * scale).rounded() / scale }
		let gap = max(1 / scale, snap(min(unit.width, unit.height) * Ratio.gap))
		let (left, right) = (snap(CGFloat(key.x) * unit.width), snap(CGFloat(key.x + key.width) * unit.width))
		let (top, bottom) = (snap(CGFloat(key.y) * unit.height), snap(CGFloat(key.y + key.height) * unit.height))
		return CGRect(x: left, y: top, width: right - left, height: bottom - top).insetBy(dx: gap, dy: gap)
	}

	private func position(_ point: CGPoint) -> (x: Float, y: Float) {
		(Float(point.x / unit.width), Float(point.y / unit.height))
	}

	// ======= Drawing =======

	override func draw(_ rect: CGRect) {
		for key in model.board.keys { draw(key) }
		if look.hasBubble, let touch = order.last, let press = presses[touch], !press.isSpent { drawBubble(press) }
	}

	private func draw(_ key: Key) {
		let frame = frame(key)
		let isActive = model.isActive(key)
		let place = Double((key.x + key.width / 2) / model.board.width)
		let dress = look.palette.dress(key.kind, at: place, isActive: isActive)
		let isPressed = presses.values.contains { $0.key.x == key.x && $0.key.y == key.y }
		let corner = dress.isPill ? frame.height / 2 : min(look.corner, frame.height / 2)
		if !dress.isBare || isPressed {
			UIColor(isPressed ? look.palette.pressed : dress.fill).setFill()
			let shape = UIBezierPath(roundedRect: frame, cornerRadius: corner)
			shape.fill()
			if let edge = look.palette.edge(of: isPressed ? look.palette.pressed : dress.fill) {
				UIColor(edge).setStroke()
				shape.stroke()
			}
		}
		let ink = UIColor(isPressed ? look.palette.ink : dress.ink)
		if let text = model.drawn(key) {
			drawText(text, in: frame, ratio: Ratio.text, ink)
			drawCorners(key, in: frame)
		} else if let name = KeySign.symbol(key.kind, isActive: isActive, isLocked: model.shift == .locked) {
			drawSymbol(name, in: frame, ink)
		} else if let text = KeySign.text(key.kind, model.page) {
			drawText(text, in: frame, ratio: key.kind == .star ? Ratio.text : Ratio.command, ink)
		} else if key.kind == .word || key.kind == .deleteWord {
			drawWordEraser(in: frame, isForward: key.kind == .deleteWord, ink)
		} else if key.kind == .space {
			drawText(model.typist.layout.name, in: frame, ratio: Ratio.command, UIColor(look.palette.dim))
		}
	}

	private func drawText(_ text: String, in frame: CGRect, ratio: CGFloat, _ ink: UIColor) {
		var size = min(KeyboardView.widestText, frame.height * ratio)
		var drawn = attributed(text, size, ink)
		// A long text gets smaller rather than cut.
		if drawn.size().width > frame.width {
			size *= frame.width / drawn.size().width
			drawn = attributed(text, size, ink)
		}
		let box = drawn.size()
		drawn.draw(at: CGPoint(x: frame.midX - box.width / 2, y: frame.midY - box.height / 2))
	}

	private func attributed(_ text: String, _ size: CGFloat, _ ink: UIColor) -> NSAttributedString {
		NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: ink])
	}

	private func drawSymbol(_ name: String, in frame: CGRect, _ ink: UIColor) {
		let size = min(KeyboardView.widestText, min(frame.height, frame.width * 1.2) * Ratio.symbol * 1.2)
		let configuration = UIImage.SymbolConfiguration(pointSize: size, weight: .regular)
		guard let image = UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(ink) else {
			preconditionFailure("no symbol \(name)")
		}
		image.draw(at: CGPoint(x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2))
	}

	/// The outline of the eraser with « ab » in it: a word goes, not a letter.
	private func drawWordEraser(in frame: CGRect, isForward: Bool, _ ink: UIColor) {
		let height = min(KeyboardView.widestText, min(frame.height, frame.width) * Ratio.symbol * 1.3)
		let box = CGRect(x: -height * 0.8, y: -height / 2, width: height * 1.6, height: height)
		let shape = UIBezierPath()
		shape.move(to: CGPoint(x: box.minX, y: 0))
		let shoulder = box.minX + height * 0.45
		for point in [(shoulder, box.minY), (box.maxX, box.minY), (box.maxX, box.maxY), (shoulder, box.maxY)] {
			shape.addLine(to: CGPoint(x: point.0, y: point.1))
		}
		shape.close()
		if isForward { shape.apply(CGAffineTransform(scaleX: -1, y: 1)) }
		shape.apply(CGAffineTransform(translationX: frame.midX, y: frame.midY))
		shape.lineWidth = max(1, height * Ratio.line)
		shape.lineJoinStyle = .round
		ink.setStroke()
		shape.stroke()
		let text = attributed("ab", height * 0.6, ink)
		let shift = height * (isForward ? -0.16 : 0.16)
		text.draw(at: CGPoint(x: frame.midX + shift - text.size().width / 2, y: frame.midY - text.size().height / 2))
	}

	/// What the key writes on the other layers, small, unless a letter only gives its capital.
	private func drawCorners(_ key: Key, in frame: CGRect) {
		guard key.kind == .character, !model.shift.isOn, !model.altgr.isOn, model.typist.deadKey == nil,
			let plain = model.drawn(key, on: [])
		else { return }
		let size = frame.height * Ratio.corner
		let inset = frame.height * Ratio.cornerInset
		let ink = UIColor(look.palette.dim)
		if look.hasShiftCorners, let text = model.drawn(key, on: .shift), !text.isEmpty, text != plain.uppercased() {
			attributed(text, size, ink).draw(at: CGPoint(x: frame.minX + inset, y: frame.minY + inset / 2))
		}
		if look.hasAltgrCorners, let text = model.drawn(key, on: .altgr), !text.isEmpty {
			let drawn = attributed(text, size, ink)
			let box = drawn.size()
			drawn.draw(at: CGPoint(x: frame.maxX - inset - box.width, y: frame.maxY - inset / 2 - box.height))
		}
	}

	/// The key under the finger, larger and above it. iOS lets nothing be drawn over the
	/// app, so that the first row shows it inside the keyboard.
	private func drawBubble(_ press: Press) {
		guard press.key.kind == .character, let text = model.drawn(press.key, on: press.level) else { return }
		let frame = frame(press.key)
		var bubble = CGRect(
			x: frame.midX - frame.width * Ratio.bubble / 2, y: frame.minY - frame.height, width: frame.width * Ratio.bubble,
			height: frame.height)
		bubble.origin.x = max(0, min(bounds.width - bubble.width, bubble.minX))
		bubble.origin.y = max(0, bubble.minY)
		UIColor(look.palette.ink).setFill()
		UIBezierPath(roundedRect: bubble, cornerRadius: min(look.corner, bubble.height / 2)).fill()
		drawText(text, in: bubble, ratio: Ratio.text * Ratio.bubble, UIColor(look.palette.back))
	}

	// ======= Touches =======

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		for touch in touches {
			let point = touch.location(in: self)
			let (x, y) = position(point)
			guard let key = model.key(atX: x, y: y, likely: delegate?.likelyLetters() ?? [:]) else { continue }
			// Another finger already down writes its key first: two thumbs overlap in a fast typing.
			for earlier in order { finish(earlier) }
			presses[touch] = Press(key: key, start: point)
			order.append(touch)
			if model.settings.flag("click") { UIDevice.current.playInputClick() }
			if KeyboardView.repeating.contains(key.kind) {
				write(touch)
				schedule(touch, after: KeyboardView.repeatDelay) { [weak self] in self?.repeatKey(touch) }
			} else if key.kind == .character {
				schedule(touch, after: Double(model.settings.number("hold_ms")) / 1000) { [weak self] in self?.hold(touch) }
			}
		}
		setNeedsDisplay()
	}

	private func schedule(_ touch: UITouch, after seconds: Double, _ action: @escaping @MainActor () -> Void) {
		timers[touch]?.invalidate()
		timers[touch] = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
			MainActor.assumeIsolated(action)
		}
	}

	private func repeatKey(_ touch: UITouch) {
		guard presses[touch] != nil else { return }
		write(touch)
		schedule(touch, after: KeyboardView.repeatPeriod) { [weak self] in self?.repeatKey(touch) }
	}

	/// A long press opens AltGr for this key, and shows what it will write.
	private func hold(_ touch: UITouch) {
		guard let press = presses[touch], press.level == nil, let value = model.value(press.key, on: .altgr), !value.isEmpty else {
			return
		}
		presses[touch]?.level = .altgr
		setNeedsDisplay()
	}

	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
		for touch in touches {
			guard let press = presses[touch] else { continue }
			let point = touch.location(in: self)
			if press.key.kind == .space { slideCursor(touch, press, point) } else if press.key.kind == .character { slideLayer(touch, press, point) }
		}
	}

	private func slideCursor(_ touch: UITouch, _ press: Press, _ point: CGPoint) {
		let steps = Int((point.x - press.start.x) / KeyboardView.cursorStep)
		guard steps != press.movedCursor else { return }
		delegate?.keyboardView(self, movesCursorBy: steps - press.movedCursor)
		presses[touch]?.movedCursor = steps
		presses[touch]?.isSpent = true
	}

	private func slideLayer(_ touch: UITouch, _ press: Press, _ point: CGPoint) {
		guard model.settings.flag("glide") else { return }
		let moved = (point.y - press.start.y) / unit.height
		let level: Layout.Level? = moved < -KeyboardView.slide ? .shift : moved > KeyboardView.slide ? .altgr : nil
		guard let level, level != press.level else { return }
		timers.removeValue(forKey: touch)?.invalidate()
		presses[touch]?.level = level
		setNeedsDisplay()
	}

	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { for touch in touches { finish(touch) } }

	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
		for touch in touches { forget(touch) }
		setNeedsDisplay()
	}

	private func finish(_ touch: UITouch) {
		if let press = presses[touch], !press.isSpent { write(touch) }
		forget(touch)
		setNeedsDisplay()
	}

	private func write(_ touch: UITouch) {
		guard let press = presses[touch] else { return }
		presses[touch]?.isSpent = true
		delegate?.keyboardView(self, pressed: press.key, on: press.level, touch: position(press.start))
	}

	private func forget(_ touch: UITouch) {
		presses.removeValue(forKey: touch)
		order.removeAll { $0 === touch }
		timers.removeValue(forKey: touch)?.invalidate()
	}

	// ======= Screen reader =======

	/// A key as a screen reader finds it.
	private final class KeyElement: UIAccessibilityElement {
		var press: (() -> Void)?

		override func accessibilityActivate() -> Bool {
			press?()
			return true
		}
	}

	override var accessibilityElements: [Any]? {
		get {
			if keyElements.isEmpty { keyElements = model.board.keys.map(element) }
			return keyElements
		}
		set { preconditionFailure("the keys are the elements") }
	}

	private func element(_ key: Key) -> KeyElement {
		let element = KeyElement(accessibilityContainer: self)
		element.accessibilityLabel = model.drawn(key) ?? KeySign.name(key.kind)
		element.accessibilityIdentifier = key.code ?? "\(key.kind.rawValue)\(key.text ?? "")"
		element.accessibilityTraits = model.isActive(key) ? [.keyboardKey, .selected] : .keyboardKey
		element.accessibilityFrameInContainerSpace = frame(key)
		element.press = { [weak self] in
			guard let self else { return }
			delegate?.keyboardView(self, pressed: key, on: nil, touch: nil)
		}
		return element
	}
}
