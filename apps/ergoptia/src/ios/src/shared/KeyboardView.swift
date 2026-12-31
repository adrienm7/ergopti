// apps/ergoptia/src/ios/src/shared/KeyboardView.swift

import KeyboardCore
import UIKit

/// What the view asks of its owner.
@MainActor
protocol KeyboardViewDelegate: AnyObject {
	func keyboardView(_ view: KeyboardView, pressed key: Key, on level: Layout.Level?, touch: (x: Float, y: Float)?)
	/// A sign was chosen over a held key.
	func keyboardView(_ view: KeyboardView, picked sign: String)
	/// The letters expected next, for the area of each key.
	func likelyLetters() -> [String: Float]
	/// Moves the cursor while a finger slides on Space.
	func keyboardView(_ view: KeyboardView, movesCursorBy characters: Int)
	/// A finger slides on Backspace: how many words its place stands for, or nil once it left.
	func keyboardView(_ view: KeyboardView, erasesWords count: Int?)
	/// A finger drew a word: where it went, in key units, and the height of a key for its width.
	func keyboardView(_ view: KeyboardView, drew trace: [(x: Float, y: Float)], ratio: Float)
	/// Shift was held. Answers whether that did something, for which Shift then does nothing more.
	func keyboardViewHeldShift(_ view: KeyboardView) -> Bool
	/// A key went down or opened something: the finger may hear and feel it.
	func keyboardViewFeels(_ view: KeyboardView, _ touch: Feedback.Touch)
	/// A gesture asks for an action.
	func keyboardView(_ view: KeyboardView, acts action: String)
	/// Fingers did something on a big key; a long press opened a layer for it.
	func keyboardView(_ view: KeyboardView, pressed key: Key, _ gesture: BigGesture, on level: Layout.Level?)
	/// Fingers pressed these keys together, for one signal.
	func keyboardView(_ view: KeyboardView, pressedTogether keys: [Key])
	/// The whole keyboard is one button, and was pressed.
	func keyboardViewPressedAnywhere(_ view: KeyboardView)
	/// What a held key opens under the other fingers, once it is read.
	func layerBook() -> LayerBook?
	/// A key of the layer does nothing on iOS, for this reason.
	func keyboardView(_ view: KeyboardView, refuses why: String)
	/// The held key turned the page of the keys.
	func keyboardViewTurned(_ view: KeyboardView)
}

/// A preview of the keyboard has no text to change.
extension KeyboardViewDelegate {
	func keyboardView(_ view: KeyboardView, drew trace: [(x: Float, y: Float)], ratio: Float) {}
	func keyboardView(_ view: KeyboardView, erasesWords count: Int?) {}
	func keyboardView(_ view: KeyboardView, picked sign: String) {}
	func keyboardViewHeldShift(_ view: KeyboardView) -> Bool { false }
	func keyboardViewFeels(_ view: KeyboardView, _ touch: Feedback.Touch) {}
	func keyboardView(_ view: KeyboardView, acts action: String) {}
	func keyboardView(_ view: KeyboardView, pressed key: Key, _ gesture: BigGesture, on level: Layout.Level?) {}
	func keyboardView(_ view: KeyboardView, pressedTogether keys: [Key]) {}
	func keyboardViewPressedAnywhere(_ view: KeyboardView) {}
	func layerBook() -> LayerBook? { nil }
	func keyboardView(_ view: KeyboardView, refuses why: String) {}
	func keyboardViewTurned(_ view: KeyboardView) {}
}

/// Draws the keys in one picture and follows the fingers. One view and no
/// object per key: a keyboard extension counts every megabyte.
final class KeyboardView: UIView, UIInputViewAudioFeedback {
	/// Shares of the height of a key, and the most points each may take.
	enum Size {
		static let letter = (share: CGFloat(0.46), most: CGFloat(25))
		/// How wide « W » is, for its size.
		static let widest: CGFloat = 0.98
		static let symbol = (share: CGFloat(0.5), most: CGFloat(24))
		static let command: CGFloat = 14
		/// Of a key lower than the others, a sign takes more.
		static let lowSymbol: CGFloat = 0.8
		static let name: CGFloat = 13
		static let star: CGFloat = 22
		static let corner = (share: CGFloat(0.24), least: CGFloat(11))
		/// How far the small signs stand from the edges, and what they may take.
		static let cornerInset = CGSize(width: 8, height: 9)
		static let cornerWidth: CGFloat = 14
		/// A narrower key has no room for them.
		static let cornerKey: CGFloat = 30
		/// What a text leaves at both sides.
		static let margin: CGFloat = 4
		static let relief: CGFloat = 1.5
		static let outline: CGFloat = 1.2
		static let bubble = CGSize(width: 50, height: 58)
		static let bubbleText: CGFloat = 30
		static let bubbleCorner: CGFloat = 12
		/// The signs over a held key: how wide each is at most, and its corner.
		static let held = (width: CGFloat(46), text: CGFloat(24), corner: CGFloat(9))
		static let trace: CGFloat = 6
		/// How far a digit makes room for its letters, as a share of its size.
		static let padLetters: CGFloat = 0.32
	}

	/// The signs under the key of AltGr, a hash with plus and equal below, in a square of 24: segments from a point to another.
	private static let signs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
		(10.65, 5, 8.35, 19), (15.65, 5, 13.35, 19), (6.84, 9.62, 17.84, 9.62), (6.16, 14.38, 17.16, 14.38),
		(7.5, 21.8, 7.5, 26.6), (5.1, 24.2, 9.9, 24.2), (13.9, 22.8, 18.9, 22.8), (13.9, 25.6, 18.9, 25.6)
	]
	private static let signsSide: CGFloat = 24
	/// The letters of a telephone.
	private static let padLetters = ["2": "ABC", "3": "DEF", "4": "GHI", "5": "JKL", "6": "MNO", "7": "PQRS", "8": "TUV", "9": "WXYZ"]
	/// The first signs are the hash, drawn in full; the others tell what else the layer holds.
	private static let hashSigns = 4
	private static let glowStep = 0.1
	private static let glowIn = 0.7
	/// The glow rests this long after the last touch: nothing is drawn while nobody types.
	private static let glowRest = 60.0
	private static let repeatDelay = 0.4
	/// How far past its edge the bar lends its corner to the nearest key.
	static let reach: CGFloat = 8
	/// A slide this long, in key heights, opens a layer.
	private static let slide: CGFloat = 0.6
	/// How far from its beginning a finger draws a word, in keys: nearer, it is a tap that slipped.
	private static let leaves: CGFloat = 0.8
	/// The letters stay readable under the trace.
	private static let traceForce: CGFloat = 0.67
	/// The width a finger crosses on Space for one character.
	static let cursorStep: CGFloat = 10
	private static let repeating: Set<KeyKind> = [.back, .word, .delete, .deleteWord, .left, .right, .up, .down, .wordLeft, .wordRight]

	/// A finger on the keys.
	private struct Press {
		let key: Key
		let start: CGPoint
		var level: Layout.Level?
		/// What stands over the letter, once a slide up asks for it.
		var over: String?
		/// Whether the key was already written, by repetition or by a slide of the cursor.
		var isSpent = false
		var movedCursor = 0
		/// How many times it acted again while it was held.
		var repeats = 0
		/// The words a slide on Backspace removed, nil while the finger did not slide.
		var erasedWords: Int?
		/// Whether its layer is open until the finger leaves.
		var holdsLayer = false
		/// The signs over the key while it is held, and the one the finger is on.
		var signs: [String] = []
		var chosen = 0
		/// Where the finger went when it may draw a word, nil when it may not.
		var trace: [CGPoint]?
		/// Whether it left its key: it draws a word.
		var draws = false
		/// Whether an open layer decides what it does.
		var isLayered = false
		/// When it fell.
		let time: Double
	}

	/// The fingers that fell together, until they tell whether they type.
	private var group = FingerGroup<UITouch>()

	weak var delegate: KeyboardViewDelegate?
	let model: KeyboardModel
	/// The fingers on big keys, which follow rules of their own.
	private(set) lazy var fingers = BigFingers(self)
	private var presses: [UITouch: Press] = [:]
	private var order: [UITouch] = []
	private var timers: [UITouch: Timer] = [:]
	/// The layer under the thumb, and what the count of its number row multiplies.
	private var layers = LayerTouch<UITouch>()
	private var deeds = Deeds()
	private var layerTimer: Timer?
	private var keyElements: [KeyElement] = []
	/// When the text before the cursor became one the star completes, or nil.
	private var readied: Double?
	private var touched = ProcessInfo.processInfo.systemUptime
	/// Whether the open layer turned the page to that of the signs.
	private var hasTurned = false
	/// When what is being handled happened: iOS dates each touch, which a busy phone handles later.
	private(set) var moment = ProcessInfo.processInfo.systemUptime
	private var glow: Timer?
	private var motion: KeyMotion
	/// Draws the keys that move, and rests while none does.
	private var mover: CADisplayLink?

	var look: Look {
		didSet {
			if look.motion != oldValue.motion { motion = KeyMotion(look.motion) }
			shown = nil
			refresh()
		}
	}
	/// What the picture shows: a letter that changes none of it needs no new one.
	private struct Shown: Equatable {
		let board: Int
		let page: Page
		let shift, altgr: LayerState
		let deadKey: String?
		let layout: String
		let enter: EnterKey
		let language: Language?
		let layer: LayerTouch<UITouch>.Layer
		let isLocked: Bool
		let times: Int
	}

	private var shown: Shown?
	var enableInputClicksWhenVisible: Bool { true }
	/// The width, at the left, over which the keys also take the edge of the bar, under the button that hides.
	var lentWidth: CGFloat = 0

	init(model: KeyboardModel, look: Look) {
		self.model = model
		self.look = look
		motion = KeyMotion(look.motion)
		super.init(frame: .zero)
		isMultipleTouchEnabled = true
		contentMode = .redraw
		isOpaque = false
		// The palette is sRGB: the wide colors a view draws in by itself take twice the memory.
		layer.contentsFormat = .RGBA8Uint
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	var idealHeight: CGFloat { rowHeight * CGFloat(model.board.height) + look.sizes.below }

	/// The most of the screen a keyboard takes with its bar, and what it always may: a phone on its side is not high.
	private static let screenShare: CGFloat = 0.55
	private static let leastRoom: CGFloat = 260

	/// The most the screen leaves to a key, in height.
	var tallest: CGFloat {
		let room = max(screen.height * KeyboardView.screenShare, KeyboardView.leastRoom) - look.barHeight - look.sizes.below
		return room / CGFloat(model.board.height)
	}

	private var rowHeight: CGFloat {
		let wanted = isPad ? look.sizes.padHeight : model.big.map { look.sizes.rowHeight(of: $0.board) } ?? look.sizes.keyHeight
		return min(wanted, tallest)
	}

	private var isPad: Bool { model.page == .numbers }

	/// Where the keys stand, without the margins the user leaves around them.
	var ground: CGRect {
		var keys = look.sizes.keys(in: bounds.width, isPad: isPad)
		if let board = model.big?.board {
			// Big keys stop growing on a wide screen, where they stay on the side of the hand that types.
			let width = Double(board.column(Float(keys.width)) * model.board.width)
			keys = (model.isMirrored ? keys.left : keys.left + keys.width - width, width)
		}
		return CGRect(x: keys.left, y: 0, width: keys.width, height: max(0, bounds.height - look.sizes.below))
	}

	/// Draws again after the model changed.
	func refresh() {
		// A list hides the keys, and with them the one that closes the layer.
		if layers.open != .none, model.page.isList || model.page == .numbers { closeLayer() }
		if layers.open != .none { layers.follow(model.board, version: model.boardVersion) }
		let now = Shown(
			board: model.boardVersion, page: model.page, shift: model.shift, altgr: model.altgr, deadKey: model.typist.deadKey,
			layout: model.typist.layout.id, enter: model.enter, language: model.language,
			layer: layers.open, isLocked: layers.isLocked, times: deeds.times)
		fingers.dry()
		guard now != shown else { return }
		shown = now
		setNeedsDisplay()
		keyElements = []
	}

	/// Draws again the key of a finger and what is over it, not the whole keyboard.
	private func redraw(_ press: Press?) {
		guard let press else { return }
		// A trace goes anywhere.
		if press.draws { return setNeedsDisplay() }
		let frame = frame(press.key)
		setNeedsDisplay(frame.insetBy(dx: -look.space - Size.relief, dy: -look.lines - Size.relief))
		if look.hasBubble { setNeedsDisplay(bubble(over: frame).insetBy(dx: -1, dy: -1)) }
		if !press.signs.isEmpty { setNeedsDisplay(signsFrame(press).insetBy(dx: -1, dy: -1)) }
	}

	// ======= Places =======

	var unit: CGSize {
		let ground = ground
		return CGSize(width: ground.width / CGFloat(model.board.width), height: ground.height / CGFloat(model.board.height))
	}

	/// The height of a row for the width of a key.
	var ratio: Float { bounds.isEmpty ? 1 : Float(unit.height / unit.width) }

	func frame(_ key: Key) -> CGRect {
		let unit = unit
		let start = ground.minX
		// Edges and gaps stand on whole pixels: every gap is then as wide as the others.
		let scale = max(1, traitCollection.displayScale)
		func snap(_ length: CGFloat) -> CGFloat { (length * scale).rounded() / scale }
		let (left, right) = (snap(start + CGFloat(key.x) * unit.width), snap(start + CGFloat(key.x + key.width) * unit.width))
		let (top, bottom) = (snap(CGFloat(key.y) * unit.height), snap(CGFloat(key.y + key.height) * unit.height))
		return CGRect(x: left, y: top, width: right - left, height: bottom - top)
			.insetBy(dx: snap(look.space / 2), dy: snap(look.lines / 2))
	}

	private func position(_ point: CGPoint) -> (x: Float, y: Float) {
		(Float((point.x - ground.minX) / unit.width), Float(point.y / unit.height))
	}

	// ======= Drawing =======

	override func draw(_ rect: CGRect) { Pace.measure(.drawing) { drawKeys(in: rect) } }

	private func drawKeys(in rect: CGRect) {
		for key in model.board.keys where frame(key).insetBy(dx: -look.space, dy: -look.lines).intersects(rect) { drawMoving(key) }
		drawWaves()
		if let press = presses.values.first(where: { !$0.signs.isEmpty }) {
			drawSigns(of: press)
		} else if look.hasBubble, let touch = order.last, let press = presses[touch], !press.isSpent, !press.draws { drawBubble(press) }
		for press in presses.values where press.draws { drawTrace(press.trace ?? []) }
		if model.big != nil { drawFingers() }
	}

	private func draw(_ key: Key) {
		let frame = frame(key)
		if layers.isOpener(key) { return drawOpener(frame) }
		if let book = delegate?.layerBook(), layers.covers(key, book.layer) {
			return drawDeed(key, DeedLook(look.palette, layers.deed(key, book.layer), book.signs, book.layer), in: frame)
		}
		let isPill = isPill(key)
		let palette = look.palette
		let isActive = model.isActive(key)
		let place = Double((key.x + key.width / 2) / model.board.width)
		let dress = palette.dress(key.kind, at: place, isActive: isActive)
		let isPressed = presses.values.contains { !$0.draws && $0.key.x == key.x && $0.key.y == key.y } || fingers.finger(on: key) != nil
			|| model.isLit(key)
		let fill = isPressed ? palette.pressed : dress.fill
		let isStrong = key.kind == .enter || key.kind == .star || isActive || isPressed
		let isDigit = isPad && key.kind == .text
		let isAlone = isDigit && look.padShape == .bare
		if let big = model.big, key.kind == .character { return draw(key, of: big, fill: fill, isPressed: isPressed) }
		if isPressed || !(dress.isBare || isAlone) {
			drawShape(frame, fill, isPill: isPill, isStrong: isStrong)
		}
		// Without a key around it, a sign stands on the background.
		let isLoose = (look.shape == .bare || look.shape == .outline || isAlone) && !isStrong
		let ink = isPressed ? palette.ink : isLoose ? palette.inkOnBack : dress.ink
		let room = frame.width - Size.margin
		let center = CGPoint(x: frame.midX, y: frame.midY)
		// Under Shift, Backspace shows that it deletes after the cursor.
		let kind = model.shown(key)
		if let text = model.drawn(key) {
			let isLetter = text.count == 1 && text.first!.isLetter
			if look.hasBumps, key.code == "KeyF" || key.code == "KeyJ" { drawBump(frame) }
			let wanted = min(frame.height * Size.letter.share, Size.letter.most) * (isPad ? look.sizes.padText : look.scale)
			// On a narrow key every letter is as small as the widest one must be, not « W » alone.
			let size = isLetter ? min(wanted, room / Size.widest) : wanted
			let isWaiting = !isPressed && model.isDead(key)
			let letters = isDigit && look.hasPadLetters ? KeyboardView.padLetters[text] : nil
			let raised = letters == nil ? 0 : size * Size.padLetters
			let over = model.typist.deadKey == nil ? model.over(key) : nil
			let lowered = over == nil ? 0 : frame.height * CGFloat(Tuning.Over.down)
			if let over {
				let size = max(CGFloat(Tuning.Over.least), frame.height * CGFloat(Tuning.Over.size))
				drawText(over, CGPoint(x: center.x, y: frame.minY + size * 0.7), size, room, ink)
			}
			drawText(
				look.isCapital && isLetter ? text.uppercased() : text, CGPoint(x: center.x, y: center.y - raised + lowered), size, room,
				isWaiting ? palette.mark : ink)
			if let letters {
				drawText(letters, CGPoint(x: center.x, y: center.y + size * 2 * Size.padLetters), size * Size.padLetters * 1.4, room, ink)
			}
			drawCorners(key, in: frame, ink: isLoose ? palette.inkOnBack : palette.dim)
		} else if key.kind == .star, palette.star != .style {
			drawStar(frame, fill, ink)
		} else if key.kind == .alt {
			drawSigns(frame, ink)
		} else if kind == .enter {
			drawSymbol(model.enter.symbol, in: frame, ink)
		} else if let name = KeySign.symbol(kind, isActive: isActive, isLocked: model.shift == .locked) {
			drawSymbol(name, in: frame, ink)
		} else if let text = KeySign.text(kind, model.page) {
			drawText(text, center, key.kind == .star ? Size.star : Size.command, room, ink)
		} else if kind == .word || kind == .deleteWord {
			drawWordEraser(in: frame, isForward: kind == .deleteWord, UIColor(ink))
		} else if key.kind == .space {
			let (name, quiet) = shown?.language.map { ($0.name, palette.color(of: $0)) } ?? (model.typist.layout.name, palette.dim)
			let isRead = NameRoom.isRead(Double(attributed(name, Size.name, UIColor(quiet)).size().width), in: Double(room))
			drawText(isRead ? name : KeySign.space, center, isRead ? Size.name : Size.command, room, isLoose ? palette.inkOnBack : quiet)
		}
	}

	/// A key of the open layer: what it does, and its letter in a corner.
	private func drawDeed(_ key: Key, _ deed: DeedLook, in frame: CGRect) {
		let isPressed = presses.values.contains { $0.key.x == key.x && $0.key.y == key.y }
		let fill = isPressed ? look.palette.pressed : deed.fill
		drawShape(frame, fill, isPill: false, isStrong: isPressed || deed.selects)
		if deed.selects {
			let line = outline(frame, isPill: false, inset: CGFloat(Tuning.LayerHold.edge) / 2)
			line.lineWidth = CGFloat(Tuning.LayerHold.edge)
			UIColor(look.palette.selection(on: deed.fill)).setStroke()
			line.stroke()
		}
		let ink = isPressed ? look.palette.ink : deed.ink
		let least = CGFloat(Tuning.LayerHold.letter)
		let letter = model.drawn(key, on: []) ?? ""
		let lowered = letter.isEmpty ? 0 : least / 2
		if !letter.isEmpty { drawText(letter, CGPoint(x: frame.minX + least * 0.75, y: frame.minY + least * 0.8), least, least, ink) }
		let room = frame.width - Size.margin
		let center = CGPoint(x: frame.midX, y: frame.midY + lowered)
		if let sign = deed.sign {
			drawSign(sign, center, min(room, symbolSize(frame)), ink)
		} else if let text = deed.text {
			drawText(text, center, Size.name, room, ink)
		}
	}

	/// A sign of the shared data, its lines as thick as its size asks.
	private func drawSign(_ sign: SignPath, _ center: CGPoint, _ side: CGFloat, _ ink: Tone) {
		let unit = side / CGFloat(SignPath.side)
		let from = CGPoint(x: center.x - side / 2, y: center.y - side / 2)
		func point(_ at: SIMD2<Double>) -> CGPoint { CGPoint(x: from.x + CGFloat(at.x) * unit, y: from.y + CGFloat(at.y) * unit) }
		let path = UIBezierPath()
		for step in sign.steps {
			switch step {
			case .move(let to): path.move(to: point(to))
			case .line(let to): path.addLine(to: point(to))
			case .bend(let by, let to): path.addQuadCurve(to: point(to), controlPoint: point(by))
			case .curve(let one, let two, let to): path.addCurve(to: point(to), controlPoint1: point(one), controlPoint2: point(two))
			case .circle(let middle, let radius):
				let side = CGFloat(2 * radius) * unit
				path.append(UIBezierPath(ovalIn: CGRect(origin: point(middle - radius), size: CGSize(width: side, height: side))))
			case .box(let start, let size, let corner):
				let place = CGRect(origin: point(start), size: CGSize(width: CGFloat(size.x) * unit, height: CGFloat(size.y) * unit))
				path.append(UIBezierPath(roundedRect: place, cornerRadius: CGFloat(corner) * unit))
			case .close: path.close()
			}
		}
		(path.lineWidth, path.lineCapStyle, path.lineJoinStyle) = (CGFloat(SignPath.line) * unit, .round, .round)
		UIColor(ink).setStroke()
		path.stroke()
	}

	/// The key that keeps a layer open: its name, the count that waits, and a lock when no finger holds it.
	private func drawOpener(_ frame: CGRect) {
		let dress = look.palette.opener
		drawShape(frame, dress.fill, isPill: false, isStrong: true)
		let side = symbolSize(frame)
		let mark = layers.isLocked && frame.width > CGFloat(Tuning.LayerHold.lock) ? side : 0
		if mark > 0 { drawSymbol("lock.fill", in: CGRect(x: frame.minX, y: frame.minY, width: 2 * mark, height: frame.height), dress.ink) }
		drawText(
			layerName + (deeds.times > 1 ? " ×\(deeds.times)" : ""), CGPoint(x: frame.midX + mark / 2, y: frame.midY), Size.name,
			frame.width - Size.margin - 2 * mark, dress.ink)
	}

	/// The name of the open layer, as its setting gives it.
	private var layerName: String { model.settings.name(of: layers.open.rawValue, in: "layerKey_Space") ?? "" }

	/// Whether a key has two round ends, whatever the form of the others.
	private func isPill(_ key: Key) -> Bool {
		let place = Double((key.x + key.width / 2) / model.board.width)
		return look.palette.dress(key.kind, at: place, isActive: model.isActive(key)).isPill
			|| (isPad && key.kind == .text && look.padShape == .round)
	}

	/// The outline of a key in the form the user chose, some points inside its place.
	private func outline(_ frame: CGRect, isPill: Bool, inset: CGFloat = 0) -> UIBezierPath {
		let place = frame.insetBy(dx: inset, dy: inset)
		if isPill { return UIBezierPath(roundedRect: place, cornerRadius: place.height / 2) }
		let corner = max(0, min(look.corner, frame.height / 2) - inset)
		if look.outline == .round { return UIBezierPath(roundedRect: place, cornerRadius: corner) }
		func point(_ at: SIMD2<Double>) -> CGPoint { CGPoint(x: place.minX + at.x, y: place.minY + at.y) }
		let (start, steps) = look.outline.steps(width: place.width, height: place.height, corner: corner)
		let path = UIBezierPath()
		path.move(to: point(start))
		for step in steps {
			switch step {
			case .line(let end): path.addLine(to: point(end))
			case .curve(let end, let one, let two): path.addCurve(to: point(end), controlPoint1: point(one), controlPoint2: point(two))
			}
		}
		path.close()
		return path
	}

	/// Fills a key, from a shade to another when keys swell.
	private func fillShape(_ path: UIBezierPath, _ fill: Tone, isStrong: Bool) {
		func seen(_ tone: Tone) -> UIColor { isStrong ? UIColor(tone) : look.seen(tone) }
		seen(fill).setFill()
		guard look.shape == .swell, let context = UIGraphicsGetCurrentContext() else { return path.fill() }
		let end = look.palette.swelled(fill)
		let colors = (end.isAtTop ? [end.tone, fill] : [fill, end.tone]).map { seen($0).cgColor }
		guard let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) else { return path.fill() }
		context.saveGState()
		path.addClip()
		let bounds = path.bounds
		context.drawLinearGradient(
			gradient, start: CGPoint(x: bounds.midX, y: bounds.minY), end: CGPoint(x: bounds.midX, y: bounds.maxY), options: [])
		context.restoreGState()
	}

	private func drawShape(_ frame: CGRect, _ fill: Tone, isPill: Bool, isStrong: Bool) {
		if look.shape == .bare, !isStrong { return }
		if look.shape == .outline, !isStrong {
			let line = outline(frame, isPill: isPill, inset: Size.outline / 2)
			line.lineWidth = Size.outline
			UIColor(look.palette.dimOnBack).setStroke()
			return line.stroke()
		}
		// Under a key one sees through, its shadow would darken it.
		if look.shape == .relief, isStrong || look.solid == 1 {
			UIColor(look.palette.shadow).setFill()
			outline(frame.offsetBy(dx: 0, dy: Size.relief), isPill: isPill).fill()
		}
		fillShape(outline(frame, isPill: isPill), fill, isStrong: isStrong)
		if let edge = look.palette.edge(of: fill) {
			let line = outline(frame, isPill: isPill, inset: look.edgeWidth / 2)
			line.lineWidth = look.edgeWidth
			UIColor(edge).setStroke()
			line.stroke()
		}
	}

	func drawText(_ text: String, _ center: CGPoint, _ size: CGFloat, _ room: CGFloat, _ ink: Tone) {
		var drawn = attributed(text, size, UIColor(ink))
		// A long text gets smaller rather than cut.
		let width = drawn.size().width
		if width > room { drawn = attributed(text, size * room / width, UIColor(ink)) }
		let box = drawn.size()
		drawn.draw(at: CGPoint(x: center.x - box.width / 2, y: center.y - box.height / 2))
	}

	private func attributed(_ text: String, _ size: CGFloat, _ ink: UIColor) -> NSAttributedString {
		let font = look.font(size)
		return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink])
	}

	/// The mark of a computer keyboard under the two first fingers.
	private func drawBump(_ frame: CGRect) {
		UIColor(look.palette.dim).setFill()
		UIBezierPath(roundedRect: CGRect(x: frame.midX - 6, y: frame.maxY - 6, width: 12, height: 2), cornerRadius: 1).fill()
	}

	private func symbolSize(_ frame: CGRect) -> CGFloat {
		let share = frame.height < rowHeight * Size.lowSymbol - look.lines ? Size.lowSymbol : Size.symbol.share
		return min(frame.width - Size.margin, frame.height * share, Size.symbol.most)
	}

	private func drawSymbol(_ name: String, in frame: CGRect, _ ink: Tone) {
		let configuration = UIImage.SymbolConfiguration(pointSize: symbolSize(frame) * 0.8, weight: .regular)
		guard let image = UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(UIColor(ink)) else {
			preconditionFailure("no symbol \(name)")
		}
		image.draw(at: CGPoint(x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2))
	}

	/// The key of AltGr shows what its layer holds.
	private func drawSigns(_ frame: CGRect, _ ink: Tone) {
		let side = symbolSize(frame)
		let unit = side / KeyboardView.signsSide
		let from = CGPoint(x: frame.midX - side / 2, y: frame.midY - side / 2)
		for (i, sign) in KeyboardView.signs.enumerated() {
			let line = UIBezierPath()
			line.move(to: CGPoint(x: from.x + sign.0 * unit, y: from.y + sign.1 * unit))
			line.addLine(to: CGPoint(x: from.x + sign.2 * unit, y: from.y + sign.3 * unit))
			line.lineWidth = (i < KeyboardView.hashSigns ? 1.9 : 1.5) * unit
			line.lineCapStyle = .round
			UIColor(ink).setStroke()
			line.stroke()
		}
		// In the ink of the sign: a color of its own would tell nothing to an eye that does not see it.
		guard model.altgr.isOn else { return }
		let half = model.altgr == .locked ? frame.width / 2 - 9 : frame.width / 6
		UIColor(ink).setFill()
		UIBezierPath(rect: CGRect(x: frame.midX - half, y: frame.maxY - 5, width: 2 * half, height: 3)).fill()
	}

	/// The outline of the eraser with « ab » in it: a word goes, not a letter.
	private func drawWordEraser(in frame: CGRect, isForward: Bool, _ ink: UIColor) {
		let unit = symbolSize(frame) / KeyboardView.signsSide
		let shape = UIBezierPath()
		shape.move(to: CGPoint(x: -9.5, y: 0))
		for (x, y) in [(-3.0, -7.0), (8, -7)] { shape.addLine(to: CGPoint(x: x, y: y)) }
		shape.addQuadCurve(to: CGPoint(x: 10, y: -5), controlPoint: CGPoint(x: 10, y: -7))
		shape.addLine(to: CGPoint(x: 10, y: 5))
		shape.addQuadCurve(to: CGPoint(x: 8, y: 7), controlPoint: CGPoint(x: 10, y: 7))
		shape.addLine(to: CGPoint(x: -3, y: 7))
		shape.close()
		shape.apply(CGAffineTransform(scaleX: isForward ? -unit : unit, y: unit))
		shape.apply(CGAffineTransform(translationX: frame.midX, y: frame.midY))
		shape.lineWidth = 1.8 * unit
		shape.lineJoinStyle = .round
		ink.setStroke()
		shape.stroke()
		let font = UIFont.systemFont(ofSize: 11, weight: .bold)
		let text = NSAttributedString(string: "ab", attributes: [.font: font, .foregroundColor: ink])
		let shift: CGFloat = isForward ? -1.5 : 1.5
		text.draw(at: CGPoint(x: frame.midX + shift - text.size().width / 2, y: frame.midY - text.size().height / 2))
	}

	/// What the key writes on the other layers, small, unless a letter only gives its capital.
	private func drawCorners(_ key: Key, in frame: CGRect, ink: Tone) {
		guard key.kind == .character, frame.width >= Size.cornerKey, model.typist.deadKey == nil, let shown = model.drawn(key),
			let plain = model.drawn(key, on: [])
		else { return }
		let size = max(Size.corner.least, frame.height * Size.corner.share)
		func draw(_ level: Layout.Level, x: CGFloat, y: CGFloat) -> String? {
			guard let text = model.drawn(key, on: level)?.trimmingCharacters(in: .init(charactersIn: "⍽")),
				!text.isEmpty, text != shown
			else { return nil }
			drawText(text, CGPoint(x: x, y: y), size, Size.cornerWidth, ink)
			return text
		}
		let (left, right) = (frame.minX + Size.cornerInset.width, frame.maxX - Size.cornerInset.width)
		let (top, bottom) = (frame.minY + Size.cornerInset.height, frame.maxY - Size.cornerInset.height)
		let isLetter = plain.count == 1 && plain.first!.isLetter
		// The top of the key is for what stands over the letter: two signs side by side there would read as one.
		let isFree = model.over(key) == nil
		if isFree, look.hasShiftCorners, !model.shift.isOn, !model.altgr.isOn, !isLetter { _ = draw(.shift, x: left, y: top) }
		if look.hasAltgrCorners, !model.altgr.isOn { _ = draw(.altgr, x: right, y: bottom) }
		if isFree, look.hasBothCorners, !(model.shift.isOn && model.altgr.isOn) { _ = draw([.shift, .altgr], x: right, y: top) }
	}

	/// What the finger hides, over the key and inside the keyboard: an extension draws nowhere else.
	private func drawBubble(_ press: Press) {
		guard press.key.kind == .character, let text = press.over ?? model.drawn(press.key, on: press.level) else { return }
		let bubble = bubble(over: frame(press.key))
		UIColor(look.palette.ink).setFill()
		UIBezierPath(roundedRect: bubble, cornerRadius: Size.bubbleCorner).fill()
		let ink = look.palette.inkOnInk
		drawText(text, CGPoint(x: bubble.midX, y: bubble.midY), Size.bubbleText, bubble.width - 2 * Size.margin, ink)
	}

	private func bubble(over frame: CGRect) -> CGRect {
		let width = max(frame.width, Size.bubble.width)
		let x = max(width / 2, min(bounds.width - width / 2, frame.midX))
		let y = max(0, frame.minY - Size.bubble.height - Size.margin)
		return CGRect(x: x - width / 2, y: y, width: width, height: Size.bubble.height)
	}

	/// Where the signs of a held key stand: over it, inside the keyboard, each narrower when they are many.
	private func signsFrame(_ press: Press) -> CGRect {
		let frame = frame(press.key)
		let width = signWidth(press) * CGFloat(press.signs.count)
		// The sign taken first stands over the finger.
		let left = max(bounds.minX, min(bounds.maxX - width, frame.midX - 1.5 * signWidth(press)))
		return CGRect(x: left, y: max(0, frame.minY - Size.bubble.height - Size.margin), width: width, height: Size.bubble.height)
	}

	private func signWidth(_ press: Press) -> CGFloat { min(Size.held.width, bounds.width / CGFloat(max(1, press.signs.count))) }

	private func drawSigns(of press: Press) {
		let whole = signsFrame(press)
		let palette = look.palette
		UIColor(palette.ink).setFill()
		UIBezierPath(roundedRect: whole, cornerRadius: Size.bubbleCorner).fill()
		for (at, sign) in press.signs.enumerated() {
			let width = signWidth(press)
			let cell = CGRect(x: whole.minX + CGFloat(at) * width, y: whole.minY, width: width, height: whole.height)
			let isChosen = at == press.chosen
			if isChosen {
				UIColor(palette.inkOnInk).setFill()
				UIBezierPath(roundedRect: cell.insetBy(dx: Size.margin, dy: Size.margin), cornerRadius: Size.held.corner).fill()
			}
			let center = CGPoint(x: cell.midX, y: cell.midY)
			drawText(model.drawn(sign), center, Size.held.text, width - 2 * Size.margin, isChosen ? palette.ink : palette.inkOnInk)
		}
	}

	func drawTrace(_ points: [CGPoint]) {
		guard let first = points.first else { return }
		let line = UIBezierPath()
		line.move(to: first)
		for point in points.dropFirst() { line.addLine(to: point) }
		line.lineWidth = Size.trace
		line.lineCapStyle = .round
		line.lineJoinStyle = .round
		UIColor(look.palette.mark).withAlphaComponent(KeyboardView.traceForce).setStroke()
		line.stroke()
	}

	// ======= Movement =======

	/// Whether nothing may move for pleasure alone.
	private var isStill: Bool { UIAccessibility.isReduceMotionEnabled || look.isCalm }

	/// Draws a key, smaller or under a color that leaves while it moves.
	private func drawMoving(_ key: Key) {
		guard let moving = motion.look(key, at: ProcessInfo.processInfo.systemUptime), let context = UIGraphicsGetCurrentContext() else {
			return draw(key)
		}
		let frame = frame(key)
		context.saveGState()
		context.translateBy(x: frame.midX, y: frame.midY)
		context.scaleBy(x: moving.size, y: moving.size)
		context.translateBy(x: -frame.midX, y: -frame.midY)
		draw(key)
		context.restoreGState()
		if moving.cover == 0 { return }
		UIColor(look.palette.pressed).withAlphaComponent(moving.cover).setFill()
		outline(frame, isPill: isPill(key)).fill()
	}

	/// The lines that leave the struck keys, over the ones around them.
	private func drawWaves() {
		let now = ProcessInfo.processInfo.systemUptime
		for key in model.board.keys {
			guard let wave = motion.look(key, at: now)?.wave else { continue }
			let line = outline(frame(key), isPill: isPill(key), inset: -wave.distance)
			line.lineWidth = wave.width
			UIColor(look.palette.mark).withAlphaComponent(wave.force).setStroke()
			line.stroke()
		}
	}

	/// The finger of a key left it: the key moves from now on.
	private func move(_ key: Key) {
		motion.left(key, at: ProcessInfo.processInfo.systemUptime, isCalm: isStill)
		guard motion.has(key), mover == nil else { return }
		let link = CADisplayLink(target: self, selector: #selector(moveKeys))
		link.add(to: .main, forMode: .common)
		mover = link
	}

	@objc private func moveKeys() {
		let far = look.motion == .wave ? KeyMotion.far : 0
		for key in model.board.keys where motion.has(key) {
			setNeedsDisplay(frame(key).insetBy(dx: -look.space - far, dy: -look.lines - far))
		}
		motion.rest(ProcessInfo.processInfo.systemUptime)
		if !motion.moves(ProcessInfo.processInfo.systemUptime) { rest() }
	}

	/// A link keeps its view alive: it goes with the last movement, or with the view.
	private func rest() {
		mover?.invalidate()
		mover = nil
	}

	override func willMove(toWindow window: UIWindow?) {
		super.willMove(toWindow: window)
		if window == nil { rest() }
	}

	// ======= Star =======

	/// Tells whether the star would write a hotstring now.
	func ready(_ isReady: Bool) {
		guard isReady != (readied != nil) else { return }
		readied = isReady ? ProcessInfo.processInfo.systemUptime : nil
		drawStarAgain()
	}

	private func drawStarAgain() {
		for key in model.board.keys where key.kind == .star { setNeedsDisplay(frame(key).insetBy(dx: -look.space, dy: -look.lines)) }
	}

	private func drawStar(_ frame: CGRect, _ fill: Tone, _ ink: Tone) {
		let star = look.palette.star
		let size = min(frame.height * Size.letter.share, Size.star)
		let center = CGPoint(x: frame.midX, y: frame.midY)
		if star == .gradient { return drawGradientStar(center, size, fill) }
		if star == .outline { drawOutline(frame, ink) }
		let now = ProcessInfo.processInfo.systemUptime
		guard star.glows, let since = look.glowsAlways ? now : readied.map({ now - $0 }) else {
			return drawText(Hotstrings.magic, center, size, frame.width, ink)
		}
		let isMoving = star.turns && !isStill
		let risen = look.glowsAlways || isStill ? 1 : min(1, since / KeyboardView.glowIn)
		let turn = isMoving ? (1 - cos(2 * .pi * since / look.glowTurn)) / 2 : 0
		let colors = look.palette.glow(turn: turn, risen: risen, on: fill)
		let force = look.glowForce * risen
		guard let context = UIGraphicsGetCurrentContext() else { return }
		for spread in [12.0, 5.0] {
			context.saveGState()
			let halo = UIColor(colors.halo).withAlphaComponent(force).cgColor
			context.setShadow(offset: .zero, blur: spread * (0.5 + force / 2) * 2, color: halo)
			drawText(Hotstrings.magic, center, size, frame.width, colors.ink)
			context.restoreGState()
		}
		if star == .shiftEdge { drawOutline(frame, colors.halo) }
		if isMoving || risen < 1, now - touched < KeyboardView.glowRest, glow == nil {
			glow = Timer.scheduledTimer(withTimeInterval: KeyboardView.glowStep, repeats: false) { [weak self] _ in
				MainActor.assumeIsolated {
					self?.glow = nil
					self?.drawStarAgain()
				}
			}
		}
	}

	private func drawOutline(_ frame: CGRect, _ color: Tone) {
		let line = outline(frame, isPill: false, inset: Size.outline / 2)
		line.lineWidth = Size.outline
		UIColor(color).setStroke()
		line.stroke()
	}

	private func drawGradientStar(_ center: CGPoint, _ size: CGFloat, _ fill: Tone) {
		let star = attributed(Hotstrings.magic, size, .white)
		let box = CGRect(
			x: center.x - star.size().width / 2, y: center.y - star.size().height / 2, width: star.size().width,
			height: star.size().height)
		let colors = look.palette.gradient(on: fill).map { UIColor($0).cgColor }
		let picture = UIGraphicsImageRenderer(size: box.size).image { renderer in
			star.draw(at: .zero)
			renderer.cgContext.setBlendMode(.sourceIn)
			guard let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) else { return }
			renderer.cgContext.drawLinearGradient(
				gradient, start: .zero, end: CGPoint(x: box.width, y: box.height), options: [])
		}
		picture.draw(in: box)
	}

	// ======= Touches =======

	override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
		let isLent = point.x < ground.minX + lentWidth && bounds.insetBy(dx: 0, dy: -KeyboardView.reach).contains(point)
		return isLent || super.point(inside: point, with: event)
	}

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		touched = ProcessInfo.processInfo.systemUptime
		moment = touches.map(\.timestamp).max() ?? touched
		if model.big?.scan != nil {
			delegate?.keyboardViewPressedAnywhere(self)
			return
		}
		for touch in touches {
			moment = touch.timestamp
			let point = touch.location(in: self)
			guard let key = key(at: point) else { continue }
			if model.big != nil, fingers.land(touch, key, point) {
				delegate?.keyboardViewFeels(self, .key)
				continue
			}
			if layers.open == .none, join(touch, key, point) {
				layers.forget()
				continue
			}
			if isTaken(touch, key, point) { continue }
			// Another finger already down writes its key first: two thumbs overlap in a fast typing.
			for earlier in order where presses[earlier]?.holdsLayer != true { finish(earlier) }
			presses[touch] = Press(key: key, start: point, time: moment)
			if key.kind == .character, model.canDraw { presses[touch]?.trace = [point] }
			order.append(touch)
			redraw(presses[touch])
			delegate?.keyboardViewFeels(self, .key)
			if KeyboardView.repeating.contains(key.kind) {
				if key.kind == .back { model.landOnBack() }
				write(touch)
				schedule(touch, after: KeyboardView.repeatDelay) { [weak self] in self?.repeatKey(touch) }
			} else if key.kind == .character || key.kind == .text {
				schedule(touch, after: Double(model.settings.number("hold")) / 1000) { [weak self] in self?.hold(touch) }
			} else if model.isHeld(key) {
				model.hold(key.kind)
				presses[touch]?.holdsLayer = true
				refresh()
			} else if key.kind == .shift {
				schedule(touch, after: Double(model.settings.number("hold")) / 1000) { [weak self] in self?.holdShift(touch) }
			} else if key.kind == .space, model.big == nil, let book = delegate?.layerBook() {
				if layers.begin(touch, key, model.settings, now) { perform([], book) }
			} else if key.kind == .page {
				schedule(touch, after: Double(model.settings.number("hold")) / 1000) { [weak self] in self?.holdPage(touch) }
			}
		}
	}

	// ======= The layer under the thumb =======

	/// The clock of the layers, in ms: when the fingers moved, not when a busy phone handles it.
	private var now: Int { Int(moment * 1000) }

	/// Whether an open or held layer decides what this finger does, which it may do at once.
	private func isTaken(_ touch: UITouch, _ key: Key, _ point: CGPoint) -> Bool {
		guard layers.isHeld || layers.open != .none, let book = delegate?.layerBook() else { return false }
		presses[touch] = Press(key: key, start: point, time: moment)
		presses[touch]?.isSpent = true
		presses[touch]?.isLayered = true
		let (steps, isTaken) = layers.land(touch, key, now, book.layer)
		perform(steps, book)
		if !isTaken { forget(touch) } else {
			redraw(presses[touch])
			delegate?.keyboardViewFeels(self, .key)
		}
		return isTaken
	}

	/// Does what the layer asks, then waits for what comes with time.
	private func perform(_ steps: [LayerTouch<UITouch>.Step], _ book: LayerBook) {
		for step in steps {
			switch step {
			case .shows: showLayer()
			case .taps(let touch): write(touch)
			case .types(let touch):
				guard let press = presses[touch], let key = key(at: press.start) else { continue }
				delegate?.keyboardView(self, pressed: key, on: nil, touch: position(press.start))
			case .plays(let deed, let touch): play(deed, touch)
			case .presses(let touch): work(touch)
			}
		}
		layerTimer?.invalidate()
		layerTimer = layers.next.map { next in timer(after: Double(max(0, next - now)) / 1000) { [weak self] in self?.waited() } }
	}

	/// What the layer does because no finger moved.
	private func waited() {
		guard let book = delegate?.layerBook() else { return }
		moment = ProcessInfo.processInfo.systemUptime
		perform(layers.pass(now, book.layer), book)
	}

	/// A layer opened or closed: that of the signs is a page of the keyboard.
	private func showLayer() {
		if layers.open != .none {
			deeds.forget()
			delegate?.keyboardViewFeels(self, .opened)
		}
		if layers.open == .signs, model.page == .letters {
			model.show(.signs)
			hasTurned = true
			delegate?.keyboardViewTurned(self)
		} else if hasTurned {
			hasTurned = false
			if model.page == .signs { model.show(.letters) }
			delegate?.keyboardViewTurned(self)
		}
		refresh()
	}

	/// Does what a key of the layer says, again while its finger stays for what repeats.
	private func play(_ deed: HeldLayer.Deed?, _ touch: UITouch) {
		if case .refused(let why, _)? = deed {
			if let says = delegate?.layerBook()?.layer.says(why) { delegate?.keyboardView(self, refuses: says) }
			return
		}
		for action in deeds.play(deed) { delegate?.keyboardView(self, acts: action) }
		refresh()
		if case .act(_, true)? = deed { schedule(touch, after: KeyboardView.repeatDelay) { [weak self] in self?.playAgain(deed, touch) } }
	}

	private func playAgain(_ deed: HeldLayer.Deed?, _ touch: UITouch) {
		guard let press = presses[touch] else { return }
		for action in deeds.play(deed, isAgain: true) { delegate?.keyboardView(self, acts: action) }
		presses[touch]?.repeats += 1
		schedule(touch, after: model.eraser.wait(.right, after: press.repeats + 1)) { [weak self] in self?.playAgain(deed, touch) }
	}

	/// The usual work of a key that the layer leaves alone.
	private func work(_ touch: UITouch) {
		guard let key = presses[touch]?.key else { return }
		if key.kind == .back { model.landOnBack() }
		write(touch)
		guard KeyboardView.repeating.contains(key.kind) else { return }
		schedule(touch, after: KeyboardView.repeatDelay) { [weak self] in self?.repeatKey(touch) }
	}

	/// Leaves the layer at once: the keyboard goes, or the field changes.
	func closeLayer() {
		layerTimer?.invalidate()
		if !layers.stop().isEmpty { showLayer() }
	}

	private func key(at point: CGPoint) -> Key? {
		let unit = unit
		if model.big != nil {
			let start = ground.minX
			return model.key(
				at: SIMD2(point),
				area: {
					Area(
						left: Float(start + CGFloat($0.x) * unit.width), top: Float(CGFloat($0.y) * unit.height),
						width: Float(CGFloat($0.width) * unit.width), height: Float(CGFloat($0.height) * unit.height))
				}, unit: SIMD2(Float(unit.width), Float(unit.height)))
		}
		let (x, y) = position(point)
		return model.key(atX: x, y: y, likely: delegate?.likelyLetters() ?? [:], ratio: Float(unit.height / unit.width), time: moment)
	}

	// ======= Several fingers =======

	/// Whether the key of a finger only writes: the others work at once, and take part in no gesture.
	private func writes(_ press: Press) -> Bool {
		!press.isSpent && press.level == nil && press.signs.isEmpty && !press.draws && [.character, .text, .space].contains(press.key.kind)
	}

	/// Adds a finger that falls with the others: the keys wait until it is known what they do.
	private func join(_ touch: UITouch, _ key: Key, _ point: CGPoint) -> Bool {
		guard model.hasGestures, group.isEmpty ? order.count == 1 : order.count == group.count, let first = order.first,
			let press = presses[first], order.allSatisfy({ presses[$0].map(writes) ?? false }), [.character, .text, .space].contains(key.kind)
		else { return false }
		let isJoined = group.join(
			touch, x: point.x, y: point.y, at: moment,
			first: (first, Double(press.start.x), Double(press.start.y), press.time))
		if !isJoined { return false }
		for other in order {
			timers.removeValue(forKey: other)?.invalidate()
			presses[other]?.trace = nil
		}
		presses[touch] = Press(key: key, start: point, time: moment)
		order.append(touch)
		redraw(presses[touch])
		delegate?.keyboardViewFeels(self, .key)
		return true
	}

	/// Does what the fingers turned out to do.
	private func settle(_ outcome: FingerGroup<UITouch>.Outcome, _ fingers: Int) {
		switch outcome {
		case .waits: return
		case .types(let touches): for touch in touches { finish(touch) }
		case .gesture(let move):
			let touches = order
			for touch in touches { forget(touch) }
			act(move, fingers)
		}
	}

	/// - Returns: Whether the user gave something to do to this move.
	@discardableResult
	private func act(_ move: Move, _ fingers: Int) -> Bool {
		guard let action = model.action(move, fingers: fingers) else { return false }
		delegate?.keyboardViewFeels(self, .opened)
		delegate?.keyboardView(self, acts: action)
		return true
	}

	private func schedule(_ touch: UITouch, after seconds: Double, _ action: @escaping @MainActor () -> Void) {
		timers[touch]?.invalidate()
		timers[touch] = timer(after: seconds, action)
	}

	private func timer(after seconds: Double, _ action: @escaping @MainActor () -> Void) -> Timer {
		Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated(action) }
	}

	private func repeatKey(_ touch: UITouch) {
		guard let press = presses[touch] else { return }
		moment = ProcessInfo.processInfo.systemUptime
		let kind = model.shown(press.key)
		if model.eraser.takesWord(kind, after: press.repeats) {
			delegate?.keyboardView(self, pressed: Key(kind: .word), on: nil, touch: nil)
		} else {
			write(touch)
		}
		presses[touch]?.repeats += 1
		schedule(touch, after: model.eraser.wait(kind, after: press.repeats + 1)) { [weak self] in self?.repeatKey(touch) }
	}

	/// A long press shows the signs of this key: a finger that does not move takes the first after its own, and one that
	/// slides takes the one it stops on.
	private func hold(_ touch: UITouch) {
		guard let press = presses[touch], press.level == nil else { return }
		let signs = model.signs(over: press.key)
		guard signs.count > 1 else { return }
		presses[touch]?.signs = signs
		presses[touch]?.chosen = 1
		presses[touch]?.trace = nil
		delegate?.keyboardViewFeels(self, .opened)
		redraw(presses[touch])
	}

	/// The modes of the keyboard, for who hides the button of the bar that opens them too.
	private func holdPage(_ touch: UITouch) {
		guard presses[touch] != nil else { return }
		forget(touch)
		delegate?.keyboardViewFeels(self, .opened)
		delegate?.keyboardView(self, acts: KeyKind.stand.rawValue)
	}

	private func holdShift(_ touch: UITouch) {
		guard presses[touch] != nil, delegate?.keyboardViewHeldShift(self) == true else { return }
		delegate?.keyboardViewFeels(self, .opened)
		presses[touch]?.isSpent = true
	}

	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
		for touch in touches {
			moment = touch.timestamp
			if !fingers.move(touch, event) { track(touch, event) }
		}
	}

	/// What a finger does from where it landed to where it is now, on its way or as it leaves.
	private func track(_ touch: UITouch, _ event: UIEvent?) {
		guard let press = presses[touch], !press.isLayered else { return }
		let point = touch.location(in: self)
		if group.contains(touch) {
			let fingers = group.count
			settle(group.move(touch, x: point.x, y: point.y), fingers)
			return
		}
		if !press.signs.isEmpty {
			let steps = Int(((point.x - press.start.x) / signWidth(press)).rounded())
			let chosen = max(0, min(press.signs.count - 1, 1 + steps))
			if chosen != press.chosen {
				presses[touch]?.chosen = chosen
				redraw(presses[touch])
			}
			return
		}
		if follow(touch, event) { return }
		if press.key.kind == .back, model.settings.flag("backSlide") {
			slideErase(touch, press, point)
		} else if press.key.kind == .space, model.settings.flag("glide") { slideCursor(touch, press, point) } else if press.key.kind == .character {
			slideLayer(touch, press, point)
		}
	}

	/// Follows a finger that may draw a word.
	/// - Returns: Whether it does.
	private func follow(_ touch: UITouch, _ event: UIEvent?) -> Bool {
		guard var press = presses[touch], press.trace != nil else { return false }
		// What the finger did since the last picture: without it, a fast trace would cut its corners.
		let points = (event?.coalescedTouches(for: touch) ?? [touch]).map { $0.location(in: self) }
		press.trace! += points
		if !press.draws, let point = points.last {
			let (x, y) = (abs(point.x - press.start.x) / unit.width, abs(point.y - press.start.y) / unit.height)
			press.draws = max(x, y) > KeyboardView.leaves
			if press.draws {
				press.level = nil
				timers.removeValue(forKey: touch)?.invalidate()
			}
		}
		presses[touch] = press
		if press.draws { setNeedsDisplay() }
		return press.draws
	}

	private func slideCursor(_ touch: UITouch, _ press: Press, _ point: CGPoint) {
		let steps = Int((point.x - press.start.x) / KeyboardView.cursorStep)
		guard steps != press.movedCursor else { return }
		if layers.has(touch), let book = delegate?.layerBook() {
			let (steps, moves) = layers.slide(now, book.layer)
			perform(steps, book)
			if !moves { return }
		}
		delegate?.keyboardView(self, movesCursorBy: steps - press.movedCursor)
		presses[touch]?.movedCursor = steps
		presses[touch]?.isSpent = true
	}

	private func slideErase(_ touch: UITouch, _ press: Press, _ point: CGPoint) {
		let words = max(0, Int(Double(press.start.x - point.x) / Eraser.step))
		guard words != press.erasedWords ?? 0 else { return }
		// The key repeated while it was held: from now on the finger says what goes.
		timers.removeValue(forKey: touch)?.invalidate()
		presses[touch]?.erasedWords = words
		delegate?.keyboardView(self, erasesWords: words)
		delegate?.keyboardViewFeels(self, .opened)
	}

	private func slideLayer(_ touch: UITouch, _ press: Press, _ point: CGPoint) {
		// What the user gave to one finger comes before the layers.
		if !press.isSpent, let move = Move(dx: point.x - press.start.x, dy: point.y - press.start.y), act(move, 1) { return forget(touch) }
		let moved = (point.y - press.start.y) / unit.height
		guard abs(moved) > KeyboardView.slide, let slide = model.slide(press.key, isUp: moved < 0) else { return }
		let over = slide == .over ? model.over(press.key) : nil
		let level: Layout.Level? = slide == .shift ? .shift : slide == .altgr ? .altgr : nil
		guard level != press.level || over != press.over else { return }
		timers.removeValue(forKey: touch)?.invalidate()
		presses[touch]?.level = level
		presses[touch]?.over = over
		redraw(presses[touch])
	}

	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
		for touch in touches {
			moment = touch.timestamp
			if fingers.lift(touch) { continue }
			// Where it leaves is part of what it did: a slow phone gives no move for the end of a quick slide.
			track(touch, event)
			guard group.contains(touch) else {
				finish(touch)
				continue
			}
			let fingers = group.count
			settle(group.lift(touch, at: moment) { model.action(.tap, fingers: $0) != nil }, fingers)
		}
	}

	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
		if touches.contains(where: group.contains) {
			for touch in order { forget(touch) }
			group.clear()
			layers.forget()
		}
		for touch in touches {
			if fingers.cancel(touch) { continue }
			if layers.has(touch) { closeLayer() }
			if let press = presses[touch], press.holdsLayer { _ = model.release(press.key.kind) }
			forget(touch)
		}
		refresh()
	}

	private func finish(_ touch: UITouch) {
		if layers.has(touch), let book = delegate?.layerBook() {
			perform(layers.lift(touch, now, book.layer), book)
			return forget(touch)
		}
		if let press = presses[touch], !press.draws { move(press.key) }
		if let press = presses[touch], press.holdsLayer, model.release(press.key.kind) {
			presses[touch]?.isSpent = true
			refresh()
		}
		if let press = presses[touch], !press.isSpent {
			if press.draws, let trace = press.trace {
				presses[touch]?.isSpent = true
				let went = trace.map(position)
				if let over = model.rises(press.key, went) {
					delegate?.keyboardView(self, picked: over)
				} else {
					delegate?.keyboardView(self, drew: went, ratio: Float(unit.height / unit.width))
				}
			} else {
				write(touch)
			}
		}
		forget(touch)
	}

	private func write(_ touch: UITouch) {
		guard let press = presses[touch] else { return }
		presses[touch]?.isSpent = true
		if !press.signs.isEmpty {
			Pace.measure(.key) { delegate?.keyboardView(self, picked: press.signs[press.chosen]) }
			return
		}
		if let over = press.over {
			Pace.measure(.key) { delegate?.keyboardView(self, picked: over) }
			return
		}
		Pace.measure(.key) { delegate?.keyboardView(self, pressed: press.key, on: press.level, touch: position(press.start)) }
	}

	private func forget(_ touch: UITouch) {
		redraw(presses[touch])
		if presses[touch]?.erasedWords != nil { delegate?.keyboardView(self, erasesWords: nil) }
		presses.removeValue(forKey: touch)
		order.removeAll { $0 === touch }
		timers.removeValue(forKey: touch)?.invalidate()
	}

	// ======= Screen reader =======

	/// A key as a screen reader finds it.
	final class KeyElement: UIAccessibilityElement {
		var press: (() -> Void)?

		override func accessibilityActivate() -> Bool {
			press?()
			return true
		}
	}

	override var accessibilityElements: [Any]? {
		get {
			if keyElements.isEmpty { keyElements = model.board.keys.flatMap { key in model.big.flatMap { elements(key, of: $0) } ?? [element(key)] } }
			return keyElements
		}
		set { preconditionFailure("the keys are the elements") }
	}

	/// What a long press, a slide or a held key does, for who can do none of them.
	private func actions(_ key: Key) -> [UIAccessibilityCustomAction] {
		func action(_ name: String, _ act: @escaping @MainActor (KeyboardView) -> Void) -> UIAccessibilityCustomAction {
			UIAccessibilityCustomAction(name: name) { [weak self] _ in
				guard let self else { return false }
				act(self)
				return true
			}
		}
		switch model.shown(key) {
		case .character, .text:
			return model.signs(over: key).dropFirst().map { sign in
				action(KeySign.spoken(model.drawn(sign))) { $0.delegate?.keyboardView($0, picked: sign) }
			}
		case .back: return [action(Texts.Keyboard.deleteWord) { $0.delegate?.keyboardView($0, pressed: Key(kind: .word), on: nil, touch: nil) }]
		case .page: return [action(ModeData.Texts.title) { $0.delegate?.keyboardView($0, acts: KeyKind.stand.rawValue) }]
		case .shift: return [action(Texts.Keyboard.wordCapitals) { _ = $0.delegate?.keyboardViewHeldShift($0) }]
		default: return []
		}
	}

	/// What a key says and does under a layer that stays open.
	private func tell(_ element: KeyElement, _ key: Key) {
		if layers.isOpener(key) {
			(element.accessibilityLabel, element.accessibilityHint) = (layerName, nil)
			element.accessibilityValue = layers.isLocked ? "Verrouillée" : nil
			element.press = { [weak self] in self?.closeLayer() }
			return
		}
		guard let book = delegate?.layerBook(), layers.covers(key, book.layer) else { return }
		let deed = layers.deed(key, book.layer)
		element.accessibilityLabel = deed.map(book.layer.name) ?? KeySign.empty
		element.accessibilityCustomActions = nil
		element.press = { [weak self] in
			guard let self else { return }
			if case .refused(let why, _)? = deed, let says = book.layer.says(why) { delegate?.keyboardView(self, refuses: says) }
			for action in deeds.play(deed) { delegate?.keyboardView(self, acts: action) }
			refresh()
		}
	}

	private func element(_ key: Key) -> KeyElement {
		let element = KeyElement(accessibilityContainer: self)
		element.accessibilityLabel = model.drawn(key).map(KeySign.spoken) ?? (key.kind == .enter ? model.enter.name : KeySign.name(model.shown(key)))
		element.accessibilityIdentifier = key.code ?? "\(key.kind.rawValue)\(key.text ?? "")"
		element.accessibilityTraits = model.isActive(key) ? [.keyboardKey, .selected] : .keyboardKey
		element.accessibilityFrameInContainerSpace = frame(key)
		switch key.kind {
		case .shift, .caps: element.accessibilityValue = model.shift == .locked ? "Verrouillée" : nil
		case .alt: element.accessibilityValue = model.altgr == .locked ? "Verrouillée" : nil
		case .space: (element.accessibilityHint, element.accessibilityValue) = (model.typist.layout.name, shown?.language?.name)
		default: break
		}
		element.accessibilityCustomActions = actions(key)
		element.press = { [weak self] in
			guard let self else { return }
			moment = ProcessInfo.processInfo.systemUptime
			delegate?.keyboardView(self, pressed: key, on: nil, touch: nil)
		}
		if layers.open != .none { tell(element, key) }
		return element
	}
}
