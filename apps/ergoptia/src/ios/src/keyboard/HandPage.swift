// apps/ergoptia/src/ios/src/keyboard/HandPage.swift

import KeyboardCore
import UIKit

/// The page to write by hand in place of the keys: the paper, and the keys that no writing replaces around it.
final class HandPage: PageView {
	/// What is asked of the keyboard, after the ink that is still being read.
	enum Act {
		case key(KeyKind)
		case sign(String)
		/// The next word follows the last one without a space.
		case join
	}

	private static let signs = [(",", "Virgule"), (".", "Point")]
	private static let holdSeconds = Double(Tuning.Handwriting.holdMs) / 1000
	private static let repeatSeconds = Double(Tuning.Handwriting.repeatMs) / 1000

	let paper: InkPaper
	var onInk: ((Ink) -> Void)?
	var onAct: ((Act) -> Void)?
	private let pause: Double
	private var waiting: Timer?
	private var erasing: Timer?
	private var hasRepeated = false

	/// - Parameters:
	///   - pause: How long the next stroke is waited for, in seconds.
	///   - isLeft: Whether the keys stand at the left, so that a left hand does not cover them while it writes.
	///   - needsGlobe: Whether iOS shows no key of its own to change the keyboard.
	init(look: Look, pause: Double, isLeft: Bool, needsGlobe: Bool) {
		self.pause = pause
		paper = InkPaper(look: look)
		super.init(look: look, hint: nil)
		paper.onBegin = { [weak self] in self?.waiting?.invalidate() }
		paper.onEnd = { [weak self] in self?.wait() }
		paper.onGesture = { [weak self] in self?.obey($0) }
		let side = row([eraser(), key(.enter)], isLeft: false)
		side.axis = .vertical
		side.distribution = .fillEqually
		let top = row([paper, side], isLeft: isLeft)
		let globe = needsGlobe ? [key(.globe)] : []
		let space = key(.space)
		space.configuration?.title = KeySign.space
		let signs = HandPage.signs.map { sign, name in
			let button = plain(name, id: "hand-\(sign)") { [weak self] in self?.ask(.sign(sign)) }
			button.configuration?.title = sign
			return button
		}
		let letters = key(.page)
		letters.configuration?.title = KeySign.text(.page, .ink)
		letters.accessibilityLabel = Texts.Keyboard.lettersPage
		let low = row([letters] + globe + [space] + signs, isLeft: isLeft)
		let all = UIStackView(arrangedSubviews: [top, low])
		all.axis = .vertical
		all.spacing = PageView.gap
		all.isLayoutMarginsRelativeArrangement = true
		all.directionalLayoutMargins = .init(top: PageView.gap, leading: PageView.gap, bottom: PageView.gap, trailing: PageView.gap)
		fillBody(all)
		for wide in [paper, space] {
			wide.setContentHuggingPriority(.defaultLow, for: .horizontal)
			wide.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		}
		let sizes = ([letters] + globe + signs).map { $0.widthAnchor.constraint(greaterThanOrEqualToConstant: PageView.target) } + [
			side.widthAnchor.constraint(equalToConstant: PageView.target), low.heightAnchor.constraint(equalToConstant: PageView.target)
		]
		// The page first has no size at all, against which these must not break.
		for size in sizes { size.priority = .required - 1 }
		NSLayoutConstraint.activate(sizes)
	}

	/// A row whose first part stands at the other end for a left hand.
	private func row(_ parts: [UIView], isLeft: Bool) -> UIStackView {
		let row = UIStackView(arrangedSubviews: isLeft ? parts.reversed() : parts)
		row.semanticContentAttribute = .forceLeftToRight
		row.spacing = PageView.gap
		return row
	}

	private func key(_ kind: KeyKind) -> UIButton {
		let button = plain(KeySign.name(kind), id: "hand-\(kind.rawValue)") { [weak self] in self?.ask(.key(kind)) }
		button.configuration?.image = KeySign.symbol(kind, isActive: false, isLocked: false).flatMap { UIImage(systemName: $0) }
		return button
	}

	private func plain(_ name: String, id: String, _ act: @escaping () -> Void) -> UIButton {
		let button = UIButton(type: .system, primaryAction: UIAction { _ in act() })
		var configuration = UIButton.Configuration.filled()
		let dress = look.palette.dress(.shift)
		configuration.baseBackgroundColor = UIColor(dress.fill)
		configuration.baseForegroundColor = UIColor(dress.ink)
		configuration.contentInsets = .zero
		configuration.background.cornerRadius = look.corner
		button.configuration = configuration
		button.accessibilityLabel = name
		button.accessibilityIdentifier = id
		button.accessibilityTraits = .keyboardKey
		return button
	}

	/// Backspace: the ink that no one read yet first, then the text, again and again while it is held.
	private func eraser() -> UIButton {
		let button = plain(KeySign.name(.back), id: "hand-back") { [weak self] in
			guard let self else { return }
			stopErasing()
			if !hasRepeated { erase() }
			hasRepeated = false
		}
		button.configuration?.image = KeySign.symbol(.back, isActive: false, isLocked: false).flatMap { UIImage(systemName: $0) }
		button.addAction(UIAction { [weak self] _ in self?.holdEraser() }, for: .touchDown)
		button.addAction(
			UIAction { [weak self] _ in
				self?.stopErasing()
				self?.hasRepeated = false
			}, for: [.touchUpOutside, .touchCancel])
		return button
	}

	private func holdEraser() {
		erasing = Timer.scheduledTimer(withTimeInterval: HandPage.holdSeconds, repeats: false) { [weak self] _ in
			MainActor.assumeIsolated { self?.eraseAgain() }
		}
	}

	private func eraseAgain() {
		hasRepeated = true
		erase()
		erasing = Timer.scheduledTimer(withTimeInterval: HandPage.repeatSeconds, repeats: false) { [weak self] _ in
			MainActor.assumeIsolated { self?.eraseAgain() }
		}
	}

	private func stopErasing() {
		erasing?.invalidate()
		erasing = nil
	}

	private func erase() { if paper.isWet { drop() } else { onAct?(.key(.back)) } }

	/// A key is pressed: what is written comes first.
	private func ask(_ act: Act) {
		read()
		onAct?(act)
	}

	private func obey(_ gesture: InkGesture) {
		switch gesture {
		case .none: break
		case .erase: onAct?(.key(.word))
		case .join: onAct?(.join)
		case .space: onAct?(.key(.space))
		case .enter: onAct?(.key(.enter))
		}
	}

	private func wait() {
		waiting?.invalidate()
		guard paper.isWet else { return }
		waiting = Timer.scheduledTimer(withTimeInterval: pause, repeats: false) { [weak self] _ in
			MainActor.assumeIsolated { self?.read() }
		}
	}

	private func read() {
		waiting?.invalidate()
		if paper.isWet { onInk?(paper.take()) }
	}

	/// What is written is for no one any more.
	func drop() {
		waiting?.invalidate()
		paper.dry()
	}

	/// What is written is read before the page leaves.
	func leave() {
		stopErasing()
		read()
	}
}

/// Where a pen or a finger writes. The lines are drawn by iOS, outside the memory of the keyboard, and reach where the pen
/// will be at the next image: the ink stays under it.
final class InkPaper: UIView {
	private static let wide = CGFloat(Tuning.Handwriting.wide)
	private static let palm = CGFloat(Tuning.Handwriting.palm)
	/// Where the line to write on is, from the top.
	private static let line = CGFloat(Tuning.Handwriting.line)

	/// The pen touches: what was about to be read goes on.
	var onBegin: (() -> Void)?
	var onEnd: (() -> Void)?
	/// A stroke alone on the paper orders something.
	var onGesture: ((InkGesture) -> Void)?
	private var sheet = InkSheet()
	private var writer: UITouch?
	private let ink = CAShapeLayer()
	private let rule = CALayer()
	private let hint = UILabel()
	var isWet: Bool { sheet.isWet }

	init(look: Look) {
		super.init(frame: .zero)
		let dress = look.palette.dress(.character)
		backgroundColor = UIColor(dress.fill)
		layer.cornerRadius = look.corner
		clipsToBounds = true
		isMultipleTouchEnabled = true
		rule.backgroundColor = UIColor(look.palette.left(on: dress)).cgColor
		ink.strokeColor = UIColor(dress.ink).cgColor
		ink.fillColor = nil
		ink.lineWidth = InkPaper.wide
		(ink.lineCap, ink.lineJoin) = (.round, .round)
		// Each point shows at once: a layer of its own else goes there little by little.
		(ink.actions, rule.actions) = (["path": NSNull()], ["bounds": NSNull(), "position": NSNull()])
		layer.addSublayer(rule)
		layer.addSublayer(ink)
		hint.text = Texts.Handwriting.hint
		hint.font = .preferredFont(forTextStyle: .body)
		hint.textColor = UIColor(look.palette.left(on: dress))
		hint.textAlignment = .center
		hint.isAccessibilityElement = false
		addSubview(hint)
		isAccessibilityElement = true
		accessibilityLabel = Texts.Handwriting.hint
		accessibilityIdentifier = "hand-paper"
		// VoiceOver lets the fingers through: this is drawn on, not pressed.
		accessibilityTraits = .allowsDirectInteraction
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	override func layoutSubviews() {
		super.layoutSubviews()
		let (edge, height) = (2 * InkPaper.wide, bounds.height * InkPaper.line)
		rule.frame = CGRect(x: edge, y: height, width: max(0, bounds.width - 2 * edge), height: 1)
		let tall = hint.intrinsicContentSize.height
		hint.frame = CGRect(x: 0, y: height - tall - edge, width: bounds.width, height: tall)
	}

	func take() -> Ink {
		defer { show() }
		writer = nil
		return sheet.take()
	}

	func dry() {
		writer = nil
		sheet.dry()
		show()
	}

	// ======= Touches =======

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { follow(touches, event) }
	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { follow(touches, event) }
	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { follow(touches, event) }
	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { follow(touches, event) }

	/// Follows these touches, whichever view they began on.
	func follow(_ touches: Set<UITouch>, _ event: UIEvent?) {
		for touch in touches {
			switch touch.phase {
			case .began: begin(touch)
			case .moved: if touch == writer { go(touch, event) }
			case .ended: if touch == writer { end(touch) }
			case .cancelled: if touch == writer { lose() }
			default: break
			}
		}
	}

	private func point(_ touch: UITouch) -> Ink.Point {
		let at = touch.preciseLocation(in: self)
		return Ink.Point(x: Float(at.x), y: Float(at.y))
	}

	private static func isPalm(_ touch: UITouch) -> Bool { touch.type != .pencil && touch.majorRadius > palm }

	private func begin(_ touch: UITouch) {
		guard !InkPaper.isPalm(touch), sheet.begin(isPen: touch.type == .pencil, point(touch)) else { return }
		writer = touch
		onBegin?()
		show()
	}

	private func go(_ touch: UITouch, _ event: UIEvent?) {
		if InkPaper.isPalm(touch) { return lose() }
		// Every point that the pen passed since the last image, not only the last one.
		for part in event?.coalescedTouches(for: touch) ?? [touch] { sheet.go(point(part)) }
		show(ahead: event?.predictedTouches(for: touch)?.map { $0.preciseLocation(in: self) } ?? [])
	}

	private func lose() {
		writer = nil
		sheet.lose()
		show()
		onEnd?()
	}

	private func end(_ touch: UITouch) {
		writer = nil
		sheet.go(point(touch))
		let gesture = sheet.end(width: bounds.width, height: bounds.height)
		show()
		if gesture != .none { onGesture?(gesture) }
		onEnd?()
	}

	/// - Parameter ahead: Where the pen will be at the next image, as iOS expects.
	private func show(ahead: [CGPoint] = []) {
		hint.isHidden = sheet.isWet
		let lines = UIBezierPath()
		for stroke in sheet.strokes {
			let points = stroke.points.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
			lines.move(to: points[0])
			// A dot is a line too short to be drawn without its round ends.
			if points.count == 1 { lines.addLine(to: CGPoint(x: points[0].x + 1, y: points[0].y)) }
			for point in points.dropFirst() { lines.addLine(to: point) }
		}
		for point in ahead { lines.addLine(to: point) }
		ink.path = lines.cgPath
	}
}

/// Reads the ink away from the thread that draws the pen, and gives its memory back once the page is gone and the last ink
/// read. Its reader is only used on its queue.
final class InkWork: @unchecked Sendable {
	private let queue = DispatchQueue(label: "ink", qos: .userInitiated)
	private var reader: InkReader?

	/// Reads the network before the first word asks for it.
	func open() {
		queue.async { [self] in
			do { reader = try Store.ink() } catch { fatalError("the ink cannot be read: \(error)") }
		}
	}

	func read(_ ink: Ink, _ words: InkWords, _ done: @escaping @MainActor @Sendable ([InkWord]) -> Void) {
		queue.async { [self] in
			guard let reader else { fatalError("the writing area is not open") }
			let found = reader.read(ink, words)
			DispatchQueue.main.async { done(found) }
		}
	}
}
