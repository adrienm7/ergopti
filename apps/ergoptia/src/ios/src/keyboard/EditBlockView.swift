// apps/ergoptia/src/ios/src/keyboard/EditBlockView.swift

import KeyboardCore
import UIKit

/// The block that edits a text, over the keys or beside them (EditBlock): it draws its keys and does what they say
/// (EditBlockView.java). One view for all of them, like the keys: an extension counts every megabyte.
final class EditBlockView: UIView {
	private final class Element: UIAccessibilityElement {
		var press: (() -> Void)?

		override func accessibilityActivate() -> Bool {
			press?()
			return true
		}
	}

	/// Does an action of the keyboard.
	var onAct: ((String) -> Void)?
	/// Goes back to the letters.
	var onLetters: (() -> Void)?
	/// Says why a key does nothing.
	var onRefused: ((String) -> Void)?
	var onFeel: (() -> Void)?

	private let look: Look
	private let book: LayerBook
	private let settings: Settings
	private let eraser: Eraser
	private var block: EditBlock
	private var deeds = Deeds()
	/// Whether a text is selected in the field.
	var hasSelection: Bool { didSet { if hasSelection != oldValue { refresh() } } }
	/// The key under the finger, the cursor it moves, and how many times it did its work without lifting.
	private var down: EditBlock.Place?
	private var slide: Trackpad?
	private var times = 0
	private var timer: Timer?
	private var finger: UITouch?
	private var elements: [Element] = []

	init(look: Look, settings: Settings, book: LayerBook, hasSelection: Bool) {
		(self.look, self.settings, self.book, self.hasSelection) = (look, settings, book, hasSelection)
		eraser = Eraser(settings)
		block = EditBlock(settings, width: 0, height: 0)
		super.init(frame: .zero)
		backgroundColor = UIColor(look.palette.back)
		contentMode = .redraw
		isMultipleTouchEnabled = true
		accessibilityIdentifier = "edit-block"
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	override func layoutSubviews() {
		super.layoutSubviews()
		let now = EditBlock(settings, width: Double(bounds.width), height: Double(bounds.height))
		guard now.places != block.places else { return }
		stop()
		block = now
		refresh()
	}

	private func refresh() {
		elements = []
		setNeedsDisplay()
	}

	// ======= What a key does =======

	private func shown(_ place: EditBlock.Place) -> EditKeyLook {
		EditKeyLook(place, block, look.palette, book, hasSelection: hasSelection, isPressed: place == down)
	}

	private func play(_ place: EditBlock.Place, isAgain: Bool = false) {
		if place.isLetters {
			onLetters?()
			return
		}
		let key = shown(place)
		if let why = key.why {
			if !isAgain { onRefused?(why) }
			return
		}
		for action in deeds.play(key.deed, isAgain: isAgain) { onAct?(action) }
	}

	private func wait(_ seconds: Double) {
		timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
			MainActor.assumeIsolated { self?.again() }
		}
	}

	private func again() {
		guard let down else { return }
		play(down, isAgain: times > 0)
		times += 1
		wait(eraser.wait(.right, after: times))
	}

	/// Leaves the key under the finger alone.
	func stop() {
		timer?.invalidate()
		(timer, down, slide, finger, times) = (nil, nil, nil, nil, 0)
		setNeedsDisplay()
	}

	private func time(_ touch: UITouch) -> Int { Int(touch.timestamp * 1000) }

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
			// Two thumbs in a hurry overlap: the first key does its work before the second one is pressed.
			lift()
			let point = touch.location(in: self)
			let (x, y) = (Double(point.x), Double(point.y))
			(finger, down) = (touch, block.place(at: x, y))
			if block.isOnPad(x, y) { slide = Trackpad(x: x, y: y, time: time(touch), isFar: true) }
			guard let down else { continue }
			onFeel?()
			if shown(down).why == nil, case .act(_, true)? = shown(down).deed { wait(KeyboardView.repeatDelay) }
			setNeedsDisplay()
		}
	}

	/// On the pad the finger moves the cursor, from wherever it landed; elsewhere it leaves its key.
	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
		guard let finger, touches.contains(finger) else { return }
		let point = finger.location(in: self)
		let (x, y) = (Double(point.x), Double(point.y))
		guard slide != nil else {
			if let down, block.place(at: x, y) != down { stop() }
			return
		}
		// A key that repeats has begun its own work.
		guard times == 0, let step = slide?.slide(x: x, y: y, time: time(finger)) else { return }
		timer?.invalidate()
		if down != nil {
			down = nil
			setNeedsDisplay()
		}
		switch step {
		case .letters(let count): for _ in 0..<abs(count) { onAct?(count < 0 ? "left" : "right") }
		case .lines(let count): for _ in 0..<abs(count) { onAct?(count < 0 ? "lineup" : "linedown") }
		}
	}

	private func lift() {
		let place = times > 0 ? nil : down
		stop()
		if let place { play(place) }
	}

	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
		if let finger, touches.contains(finger) { lift() }
	}

	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { stop() }

	// ======= Screen reader =======

	override var accessibilityElements: [Any]? {
		get {
			if elements.isEmpty {
				elements = block.places.map { place in
					let element = Element(accessibilityContainer: self)
					element.accessibilityLabel = shown(place).spoken
					element.accessibilityTraits = shown(place).why == nil ? .button : [.button, .notEnabled]
					element.accessibilityIdentifier = "edit-\(place.id)"
					element.accessibilityFrameInContainerSpace = frame(place.box)
					element.press = { [weak self] in self?.play(place) }
					return element
				}
			}
			return elements
		}
		set { preconditionFailure("the keys are the elements") }
	}

	override func accessibilityPerformEscape() -> Bool {
		onLetters?()
		return true
	}

	// ======= The drawing =======

	private func frame(_ box: EditBlock.Box) -> CGRect { CGRect(x: box.left, y: box.top, width: box.width, height: box.height) }

	private func ground(_ box: EditBlock.Box, _ tone: Tone) {
		let inset = CGFloat(BlockData.gap) / 2
		UIColor(tone).setFill()
		UIBezierPath(roundedRect: frame(box).insetBy(dx: inset, dy: inset), cornerRadius: look.corner).fill()
	}

	override func draw(_ rect: CGRect) {
		let palette = look.palette
		if let tone = EditKeyLook.tone(block.padGround, palette) { ground(block.pad, tone) }
		for strip in block.strips { ground(strip, palette.special) }
		let (middle, side) = (block.pad.middle, 2 * BlockData.Dots.size)
		for dot in EditKeyLook.dots(block, palette) {
			UIColor(dot.tone).setFill()
			UIBezierPath(ovalIn: CGRect(x: middle.x + dot.x - side / 2, y: middle.y + dot.y - side / 2, width: side, height: side)).fill()
		}
		for place in block.places {
			let (key, center) = (shown(place), CGPoint(x: place.box.middle.x, y: place.box.middle.y))
			if let fill = key.fill { ground(place.box, fill) }
			if let sign = key.sign { sign.draw(center, CGFloat(place.sign), key.ink) } else if let text = key.text { write(text, center, place.box.width, key.ink) }
		}
	}

	/// A name in the middle of its key, smaller where the key is narrow, down to the least that reads.
	private func write(_ text: String, _ center: CGPoint, _ width: Double, _ ink: Tone) {
		let room = CGFloat(width) - 2 * CGFloat(BlockData.gap)
		func drawn(_ size: CGFloat) -> NSAttributedString {
			NSAttributedString(string: text, attributes: [.font: look.font(size), .foregroundColor: UIColor(ink)])
		}
		let usual = UIFontMetrics.default.scaledValue(for: CGFloat(BlockData.text))
		let wide = drawn(usual).size().width
		let line = drawn(wide <= room ? usual : max(CGFloat(BlockData.least), usual * room / wide))
		let size = line.size()
		line.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
	}
}
