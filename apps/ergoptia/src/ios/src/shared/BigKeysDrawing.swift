// apps/ergoptia/src/ios/src/shared/BigKeysDrawing.swift

import KeyboardCore
import UIKit

/// How a board of big keys looks, and how a screen reader finds its letters.
extension KeyboardView {
	/// The most points of each letter, and the share of a key each may take.
	private enum BigSize {
		static let touched = CGFloat(Tuning.Keyboard.touched)
		static let grouped = CGFloat(Tuning.Keyboard.grouped)
		static let signal = CGFloat(Tuning.Keyboard.signal)
		static let around = CGFloat(Tuning.Keyboard.around)
		static let close = CGFloat(Tuning.Keyboard.close)
		static let middle = CGFloat(Tuning.Keyboard.middle)
		static let ring = CGFloat(Tuning.Keyboard.ring)
		/// How wide the letter of a side may be, and those of a group.
		static let side: CGFloat = 1 / 3
		static let group = CGFloat(Tuning.Keyboard.group)
		/// How much larger the letter that would be written is.
		static let chosen = CGFloat(Tuning.Keyboard.chosen)
		/// The circle of the loops, and what the lines between its sides keep of their color.
		static let line = CGFloat(Tuning.Keyboard.line)
		static let faint = CGFloat(Tuning.Keyboard.faintIos)
		static let ringed = CGFloat(Tuning.Keyboard.ringed)
	}

	// ======= Places =======

	func middle(_ key: Key) -> CGPoint {
		let frame = frame(key)
		return CGPoint(x: frame.midX, y: frame.midY)
	}

	private func half(_ key: Key) -> CGFloat { min(frame(key).width, frame(key).height) / 2 }

	/// The radius of the circle where a finger rests between two loops.
	func rest(_ key: Key) -> CGFloat { half(key) * CGFloat(model.settings.number("loopRest")) / 100 }

	private func area(_ key: Key) -> Area {
		let frame = frame(key)
		return Area(left: Float(frame.minX), top: Float(frame.minY), width: Float(frame.width), height: Float(frame.height))
	}

	private var cell: SIMD2<Float> { SIMD2(Float(unit.width), Float(unit.height)) }

	private func spot(_ key: Key, _ side: Int, _ board: BigBoard) -> CGPoint {
		CGPoint(board.spot(key, side, area(key), unit: cell, isMirrored: model.isMirrored))
	}

	func press(_ key: Key, _ gesture: BigGesture, on level: Layout.Level? = nil) {
		Pace.measure(.key) { delegate?.keyboardView(self, pressed: key, gesture, on: level) }
	}

	// ======= Drawing =======

	/// The outline of a key as it is drawn.
	private func path(_ key: Key, _ board: BigBoard) -> UIBezierPath {
		let frame = frame(key)
		let path = UIBezierPath()
		switch board.outline(key, area(key), unit: cell, isMirrored: model.isMirrored) {
		case .rectangle: return UIBezierPath(roundedRect: frame, cornerRadius: min(look.corner, frame.height / 2))
		case .disc(let center, let radius):
			path.addArc(withCenter: CGPoint(center), radius: CGFloat(radius), startAngle: 0, endAngle: 2 * .pi, clockwise: true)
		case .lines(let corners):
			path.move(to: CGPoint(corners[0]))
			for corner in corners.dropFirst() { path.addLine(to: CGPoint(corner)) }
		case .sector(let center, let outer, let inner, let from, let wide, let nearFrom, let near):
			path.addArc(withCenter: CGPoint(center), radius: CGFloat(outer), startAngle: from, endAngle: from + wide, clockwise: true)
			path.addArc(
				withCenter: CGPoint(center), radius: CGFloat(inner), startAngle: nearFrom, endAngle: nearFrom + near, clockwise: near > 0)
		}
		path.close()
		return path
	}

	/// - Parameter fill: The color of the key now.
	func draw(_ key: Key, of big: BigKeys, fill: Tone, isPressed: Bool) {
		let palette = look.palette
		let frame = frame(key)
		let isLoose = (look.shape == .bare || look.shape == .outline) && !isPressed
		let ink = isLoose ? palette.inkOnBack : palette.ink
		drawShape(path(key, big.board), fill, ink, isPressed: isPressed)
		let quiet = isPressed ? palette.ink : isLoose ? palette.inkOnBack : palette.dim
		let finger = fingers.finger(on: key)
		let value = model.value(key, on: finger?.level)
		if case .loops = big.area(value) { return drawLoops(key, big, ink: ink, quiet: quiet) }
		let meant = finger.flatMap { $0.level == nil && $0.letters.isEmpty ? model.side(key, $0.stroke) : nil }
		if finger?.level == nil { drawSides(key, big.board, meant: meant, ink: ink, quiet: quiet, isPressed: isPressed) }
		let isDrawn = big.area(value) != nil
		// What is drawn takes the place of what says to draw.
		guard let text = model.drawn(key, on: finger?.level), !isDrawn || !(big.isInking || finger != nil) else { return }
		let isGroup = Group.isOne(value) || (big.board.guesses && value?.first?.isLetter == true)
		let most = Signal.isOne(value) && !isDrawn ? BigSize.signal : isGroup ? BigSize.grouped : BigSize.touched
		let center = CGPoint(big.board.middle(key, area(key), unit: cell, isMirrored: model.isMirrored))
		// A lone letter among groups is written as they are.
		let shown = isGroup || (look.isCapital && value?.count == 1) ? text.uppercased() : text
		drawText(shown, center, min(frame.height * BigSize.middle, most) * look.scale, frame.width * BigSize.group, isDrawn || meant != nil ? quiet : ink)
	}

	private func drawShape(_ path: UIBezierPath, _ fill: Tone, _ ink: Tone, isPressed: Bool) {
		if !isPressed, look.needsPlates, look.shape == .bare || look.shape == .outline { fillPlate(path, look.palette.back, ink) }
		if look.shape == .bare, !isPressed { return }
		if look.shape == .outline, !isPressed {
			path.lineWidth = Size.outline
			UIColor(look.palette.dimOnBack).setStroke()
			return path.stroke()
		}
		let opacity = isPressed ? 1 : look.opacity(fill: fill, [ink])
		UIColor(fill).withAlphaComponent(opacity).setFill()
		path.fill()
		if let edge = look.palette.edge(of: fill, Int((opacity * 100).rounded())) {
			path.lineWidth = look.edgeWidth
			UIColor(edge).setStroke()
			path.stroke()
		}
	}

	/// The letters around the one of the touch, each where the finger slides to write it.
	private func drawSides(_ key: Key, _ board: BigBoard, meant: Int?, ink: Tone, quiet: Tone, isPressed: Bool) {
		let frame = frame(key)
		let size = min(board.isNarrow(key) ? BigSize.close : BigSize.around, frame.height * BigSize.ring) * look.scale
		for side in BigBoard.sides.indices {
			guard let letter = model.drawn(key, side: side), isPressed || !letter.isSeldom else { continue }
			let isMeant = side == meant
			drawText(
				look.isCapital ? letter.text.uppercased() : letter.text, spot(key, side, board), isMeant ? size * BigSize.chosen : size,
				frame.width * BigSize.side, isMeant ? ink : quiet)
		}
	}

	private func drawLoops(_ key: Key, _ big: BigKeys, ink: Tone, quiet: Tone) {
		guard let face = big.face(center: SIMD2(middle(key)), half: Float(half(key)), rest: Float(rest(key))), let value = model.value(key)
		else { return }
		let lines = UIBezierPath(
			arcCenter: CGPoint(face.center), radius: CGFloat(face.rest), startAngle: 0, endAngle: 2 * .pi, clockwise: true)
		for line in face.lines {
			lines.move(to: CGPoint(line.from))
			lines.addLine(to: CGPoint(line.to))
		}
		lines.lineWidth = BigSize.line
		UIColor(quiet).withAlphaComponent(BigSize.faint).setStroke()
		lines.stroke()
		let isCapital = look.isCapital || model.shift.isOn
		func write(_ letter: LoopFace.Letter, _ at: SIMD2<Float>, _ size: Float, _ ink: Tone) {
			drawText(letter.text, CGPoint(at), CGFloat(size), CGFloat(2 * size), ink)
		}
		for letter in face.letters(value, isCapital: isCapital) {
			write(letter, letter.at, letter.size * Float(look.scale), letter.isStraight ? ink : quiet)
		}
		// The letter that coming back now writes: large in the circle, and ringed where it stands.
		guard let loop = fingers.finger(on: key)?.loop?.now else { return }
		let letter = face.letter(value, loop, isCapital: isCapital)
		let ring = UIBezierPath(
			arcCenter: CGPoint(letter.at), radius: CGFloat(face.ringRadius), startAngle: 0, endAngle: 2 * .pi, clockwise: true)
		ring.lineWidth = BigSize.ringed
		UIColor(look.palette.mark).setStroke()
		ring.stroke()
		write(letter, face.center, face.chosenSize, look.palette.mark)
	}

	/// What the fingers draw, and the letters that a long press tells apart.
	func drawFingers() {
		for line in fingers.ink { drawTrace(line) }
		for finger in fingers.all {
			if !finger.line.isEmpty { drawTrace(finger.line) }
			if !finger.letters.isEmpty { drawLetters(finger) }
		}
	}

	private func drawLetters(_ finger: BigFingers.Finger) {
		let list = fingers.list(finger)
		UIColor(look.palette.ink).setFill()
		UIBezierPath(roundedRect: list, cornerRadius: Size.bubbleCorner).fill()
		for (i, letter) in finger.letters.enumerated() {
			let cell = CGRect(
				x: list.minX + CGFloat(i) * BigFingers.cell.width, y: list.minY, width: BigFingers.cell.width, height: list.height)
			let isChosen = i == finger.chosen
			if isChosen {
				UIColor(look.palette.key).setFill()
				UIBezierPath(
					roundedRect: cell.insetBy(dx: BigFingers.over, dy: BigFingers.over), cornerRadius: Size.bubbleCorner - BigFingers.over
				).fill()
			}
			let ink = isChosen ? look.palette.ink : look.palette.inkOnInk
			drawText(letter, CGPoint(x: cell.midX, y: cell.midY), Size.bubbleText, cell.width - Size.margin, ink)
		}
	}

	// ======= Screen reader =======

	/// A big key, then each letter around it where it is drawn: a finger that explores finds them there, and slides to none.
	/// - Returns: Nil for a key that is not one of them.
	func elements(_ key: Key, of big: BigKeys) -> [KeyElement]? {
		guard key.kind == .character else { return nil }
		let frame = frame(key)
		let part = CGSize(width: frame.width * BigSize.side, height: frame.height * BigSize.side)
		func element(_ side: Int?, _ text: String, at center: CGPoint, _ size: CGSize) -> KeyElement {
			let element = KeyElement(accessibilityContainer: self)
			element.accessibilityLabel = text
			element.accessibilityIdentifier = (key.code ?? "") + (side.map { "-\($0)" } ?? "")
			element.accessibilityTraits = .keyboardKey
			element.accessibilityFrameInContainerSpace = CGRect(
				x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
			element.press = { [weak self] in self?.press(key, .side(side)) }
			return element
		}
		let sides = BigBoard.sides.indices.compactMap { side in
			model.drawn(key, side: side).map { element(side, KeySign.spoken($0.text), at: spot(key, side, big.board), part) }
		}
		let center = CGPoint(big.board.middle(key, area(key), unit: cell, isMirrored: model.isMirrored))
		guard let own = model.spoken(key) ?? model.drawn(key).map(KeySign.spoken) else { return sides }
		let middle = element(nil, own, at: center, sides.isEmpty ? frame.size : part)
		let letters = model.certain(key)
		if !letters.isEmpty {
			// What a long press writes, for who cannot press long.
			middle.accessibilityCustomActions = letters.map { letter in
				UIAccessibilityCustomAction(name: KeySign.spoken(letter)) { [weak self] _ in
					self?.press(key, .certain(letter))
					return true
				}
			}
		}
		// Drawing, several keys at once or how long a finger stays cannot go through a double tap: the finger touches the key itself.
		if big.needsFingers(model.value(key)) { middle.accessibilityTraits.insert(.allowsDirectInteraction) }
		return [middle] + sides
	}
}
