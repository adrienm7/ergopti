// apps/ergoptia/src/ios/src/core/KeyboardModel.swift

import ErgoptiDictionary
import Foundation

/// A layer the user opens for one key, or keeps.
public enum LayerState: Sendable {
	case off, once, locked

	public var isOn: Bool { self != .off }
}

/// What the screen shows.
public enum Page: Sendable {
	case letters, signs, numbers, emojis, clips
}

/// What a field asks of the keyboard.
public enum FieldKind: Equatable, Sendable {
	case text
	/// An address: no capital, no word of the dictionary.
	case address
	/// Digits only, with the sign the field takes besides.
	case numbers(sign: String?)
}

/// What a key asks of the screen, when it does more than write.
public enum KeyAction: Equatable, Sendable {
	case nextKeyboard, hide, settings, layouts, copy, cut, paste
	/// Moves the cursor by characters.
	case move(Int)
	/// Moves the cursor by a line.
	case moveLine(Int)
	case deleteForward
	case deleteWordForward
}

/// The state of the keyboard between two touches: its page, its layers, its
/// keys. Every touch goes through here; the screen draws what this says.
public final class KeyboardModel {
	/// The quickest second press on Shift that keeps it.
	private static let lockSeconds = 0.35
	private static let wordJump = 40
	/// From this width a screen counts as open, in points: an iPad, or a phone on its side.
	public static let wide = 580.0

	public private(set) var settings: Settings
	public let typist: Typist
	public private(set) var board: Board
	/// Whether a key leads to the emojis, so that the bar need not.
	public var keysHaveEmojis: Bool { board.keys.contains { $0.kind == .emoji } }
	public private(set) var page = Page.letters
	public private(set) var shift = LayerState.off
	public private(set) var altgr = LayerState.off
	public private(set) var field = FieldKind.text
	private let boards: [String: [Board.Column]]
	private weak var target: TextTarget?
	private var isSplit = false
	private var needsGlobe = false
	private var shiftPressed: Double?

	/// - Parameter boards: The column keyboards of boards.json.
	public init(settings: Settings, typist: Typist, boards: [String: [Board.Column]], target: TextTarget) {
		self.settings = settings
		self.typist = typist
		self.boards = boards
		self.target = target
		board = Board.signs()
		configure()
		place()
	}

	private func configure() {
		typist.options.correction = settings.choice("correct")
		typist.options.tips = settings.number("tips")
		typist.options.hasSpaceAfterTip = settings.flag("tipSpace")
		typist.options.hasSpaceAfterStar = settings.flag("starSpace")
		typist.options.correctsBeforeEnter = settings.flag("correctSend")
		typist.options.pointsOnDoubleSpace = settings.flag("point")
		typist.options.undoes = settings.flag("undo")
		typist.options.learns = settings.flag("learn")
		typist.options.offersNext = settings.flag("learnNext")
		typist.options.taker = settings.choice("learnTake")
		typist.options.sums = settings.flag("sums")
		typist.options.recases = settings.flag("shiftCase")
	}

	// ======= Places =======

	/// The board of the page shown.
	private func place() {
		switch page {
		case .signs: board = Board.signs()
		case .numbers:
			if case .numbers(let sign) = field { board = Board.numberPad(sign: sign, isCalculator: settings.text("padOrder") == "calculator") }
		case .letters, .emojis, .clips:
			board = letters()
			if settings.flag("digitsBelow") { board.sinkDigits() }
		}
	}

	private func letters() -> Board {
		var shape = Board.Shape()
		shape.hasDigits = settings.flag("digits")
		shape.last = settings.choice("last")
		shape.middle = settings.choice("middle")
		shape.before = settings.text("before")
		shape.beyond = settings.text("beyond")
		shape.zero = settings.text("zero")
		shape.center = settings.text("center")
		shape.needsGlobe = needsGlobe
		shape.row = settings.text(isSplit ? "split_row" : "row")
		func drawn(_ gap: Float) -> Board {
			shape.gap = gap
			switch settings.text("shape") {
			case "compact": return Board.compact(typist.layout, shape)
			case "iso": return Board.full(typist.layout, shape, isAnsi: false)
			case "ansi": return Board.full(typist.layout, shape, isAnsi: true)
			case let id:
				guard let columns = boards[id] else { preconditionFailure("no board \(id)") }
				return Board.columns(typist.layout, columns, shape)
			}
		}
		guard isSplit else { return drawn(0) }
		// The setting is the share of the width left free: the keys then stand on what remains.
		let share = Float(settings.number("split_gap")) / 100
		return drawn(drawn(0).width * share / (1 - share))
	}

	/// The screen became wide or narrow: a wide one may cut the keyboard in two.
	public func setWide(_ isWide: Bool) {
		let isSplit = isWide && settings.flag("split")
		if isSplit != self.isSplit {
			self.isSplit = isSplit
			place()
		}
	}

	/// Whether the user can change keyboards only through a key of ours.
	public func setNeedsGlobe(_ needsGlobe: Bool) {
		guard needsGlobe != self.needsGlobe else { return }
		self.needsGlobe = needsGlobe
		place()
	}

	/// Another field: its page, and what may be written there.
	public func start(_ field: FieldKind) {
		self.field = field
		if case .numbers = field { page = .numbers } else { page = .letters }
		typist.options.takesWords = field == .text
		typist.startField()
		(shift, altgr) = (.off, .off)
		place()
		capitalize()
	}

	public func show(_ page: Page) {
		self.page = page
		place()
	}

	// ======= Layers =======

	private var level: Layout.Level {
		var level: Layout.Level = []
		if shift.isOn { level.insert(.shift) }
		if altgr.isOn { level.insert(.altgr) }
		return level
	}

	/// Opens Shift at the start of a sentence, unless the user chose a layer.
	public func capitalize() {
		guard shift != .locked, !altgr.isOn, typist.deadKey == nil else { return }
		let isStart = settings.flag("caps") && field == .text && KeyboardModel.startsSentence(target?.before ?? "")
		shift = isStart ? .once : .off
	}

	static func startsSentence(_ before: String) -> Bool {
		var text = Substring(before)
		while text.last == " " || text.last == "\u{00A0}" { text.removeLast() }
		guard let last = text.last else { return true }
		if last == "\n" { return true }
		return text.count < before.count && ".!?…".contains(last)
	}

	private func used() {
		if shift == .once { shift = .off }
		if altgr == .once { altgr = .off }
		capitalize()
	}

	/// What a key writes now, or on a layer.
	public func value(_ key: Key, on level: Layout.Level? = nil) -> String? {
		if let text = key.text { return text }
		guard let code = key.code else { return nil }
		let value = typist.layout.value(code, level ?? self.level)
		return typist.layout.value(value, after: typist.deadKey) ?? value
	}

	/// What is drawn on a key that writes, or nil for those drawn with a sign.
	public func drawn(_ key: Key, on level: Layout.Level? = nil) -> String? {
		if let label = key.label { return label }
		guard key.kind == .character || key.kind == .text else { return nil }
		return key.text ?? typist.layout.drawn(value(key, on: level))
	}

	// ======= Touches =======

	/// The height of a row for the width of a key, as drawn: distances are measured in widths.
	public var ratio: Float = 1
	/// The part of a key, from its middle, that a finger aiming at it seldom leaves.
	private static let aimed: Float = 0.3

	private func scaled(_ touch: (x: Float, y: Float)) -> (x: Float, y: Float) { (touch.x, touch.y * ratio) }

	/// Where a finger fell when it was near the edge of a key, and may have been for the one beside.
	private func edge(_ key: Key, _ touch: (x: Float, y: Float)?) -> (x: Float, y: Float)? {
		guard let touch else { return nil }
		let isAimed = abs(touch.x - key.x - key.width / 2) <= KeyboardModel.aimed * key.width
			&& abs(touch.y - key.y - key.height / 2) <= KeyboardModel.aimed * key.height
		return isAimed ? nil : scaled(touch)
	}

	/// The keys that write one character, in key widths, for what is measured from them.
	public var neighbours: [KeyNeighbours.Key] {
		func single(_ value: String?) -> UInt16? { value?.utf16.count == 1 ? value!.utf16.first : nil }
		return board.keys.compactMap { key in
			let value = key.kind == .space ? " " : key.text ?? key.code.flatMap { typist.layout.value($0, []) }
			guard let letter = single(value) else { return nil }
			// « ; » after its space, on the key of « , ».
			let shifted = key.code.flatMap { typist.layout.value($0, .shift) }
			let sign = shifted.flatMap { Layout.deadKey($0) == nil ? $0.unicodeScalars.last : nil }.flatMap { $0.isLetter ? nil : single(String($0)) }
			return KeyNeighbours.Key(letter: letter, left: key.x, top: key.y * ratio, width: key.width, height: key.height * ratio)
				.typing(sign.map { [$0] } ?? [])
		}
	}

	/// A key was pressed.
	/// - Parameters:
	///   - level: The layer a slide or a long press opened for this key.
	///   - touch: Where the finger fell, in key units.
	///   - time: In seconds, to tell a double press.
	/// - Returns: What the screen has left to do.
	public func press(_ key: Key, on level: Layout.Level? = nil, touch: (x: Float, y: Float)? = nil, time: Double) -> KeyAction? {
		switch key.kind {
		case .character, .text:
			guard let value = key.text ?? key.code.flatMap({ typist.layout.value($0, level ?? self.level) }) else { return nil }
			// Only what the key writes alone or with Shift says where the finger aimed.
			let isOwn = [[], .shift].contains(level ?? self.level)
			typist.type(value, touch: isOwn ? touch.map(scaled) : nil)
		case .space: typist.type(typist.layout.value("Space", level ?? self.level) ?? " ")
		case .star: typist.type(Hotstrings.magic)
		case .tab: typist.type("\t")
		case .enter: typist.enter()
		case .back: typist.back(edge: edge(key, touch))
		case .word: typist.backWord()
		case .shift:
			if shift == .off, typist.recase(isHeld: false) { return nil }
			if let edge = edge(key, touch) { typist.slip(x: edge.x, y: edge.y) }
			let isDouble = shiftPressed.map { time - $0 < KeyboardModel.lockSeconds } ?? false
			shift = shift == .locked ? .off : isDouble ? .locked : shift == .once ? .off : .once
			shiftPressed = time
			return nil
		case .caps:
			shift = shift == .locked ? .off : .locked
			return nil
		case .alt:
			altgr = altgr == .off ? .once : altgr == .once ? .locked : .off
			return nil
		case .page:
			show(page == .letters ? .signs : .letters)
			return nil
		case .emoji:
			show(page == .emojis ? .letters : .emojis)
			return nil
		case .clips:
			show(page == .clips ? .letters : .clips)
			return nil
		case .hands:
			isSplit.toggle()
			place()
			return nil
		case .undo:
			typist.undo()
		case .globe: return .nextKeyboard
		case .hide: return .hide
		case .settings: return .settings
		case .layouts: return .layouts
		case .copy: return .copy
		case .cut: return .cut
		case .paste: return .paste
		case .left: return .move(-1)
		case .right: return .move(1)
		case .wordLeft: return .move(-wordLength(target?.before.reversed().map { $0 } ?? []))
		case .wordRight: return .move(wordLength(Array(target?.after ?? "")))
		case .up: return .moveLine(-1)
		case .down: return .moveLine(1)
		case .delete: return .deleteForward
		case .deleteWord: return .deleteWordForward
		}
		used()
		return nil
	}

	/// The characters up to the end of the next word.
	private func wordLength(_ text: [Character]) -> Int {
		func isWord(_ c: Character) -> Bool { c.isLetter || c.isNumber }
		let spaces = text.prefix { !isWord($0) }.count
		return min(KeyboardModel.wordJump, spaces + text.dropFirst(spaces).prefix(while: isWord).count)
	}

	/// The characters to remove after the cursor for a word.
	public var nextWord: Int { wordLength(Array(target?.after ?? "")) }

	public func take(_ tip: Tip) {
		typist.take(tip)
		used()
	}

	/// Shift was held: changes the case of the word at the cursor.
	/// - Returns: Whether it did.
	public func holdShift() -> Bool { shift == .off && typist.recase(isHeld: true) }

	/// Whether a finger that slides over the letters may draw a word now.
	public var canDraw: Bool { page == .letters && !altgr.isOn && typist.canDraw }

	/// A finger drew a word over the keys.
	/// - Parameters:
	///   - trace: Where it went, in key units.
	///   - ratio: The height of a key for its width.
	/// - Returns: Whether a word was recognized.
	public func draw(_ trace: [(x: Float, y: Float)], ratio: Float) throws -> Bool {
		var keys: [String: SIMD2<Float>] = [:]
		for key in board.keys where key.kind == .character {
			guard let letter = key.code.flatMap({ typist.layout.value($0, []) }), letter.first?.isLetter == true else { continue }
			keys[letter] = SIMD2(key.x + key.width / 2, (key.y + key.height / 2) * ratio)
		}
		let shift = shift
		let isWritten = try typist.draw(trace.map { SIMD2($0.x, $0.y * ratio) }, keys: keys) { word in
			shift == .locked ? Casing.upper(word) : shift == .once ? Casing.title(word) : word
		}
		if isWritten { used() }
		return isWritten
	}

	/// Writes a text of the emoji or clipboard page.
	public func write(_ text: String) {
		typist.moved()
		target?.insert(text)
	}

	/// Whether a key writes nothing by itself: it waits for the next letter.
	public func isDead(_ key: Key) -> Bool { key.kind == .character && Layout.deadKey(value(key)) != nil }

	/// Whether a key shows its layer as open.
	public func isActive(_ key: Key) -> Bool {
		switch key.kind {
		case .shift: return shift.isOn
		case .caps: return shift == .locked
		case .alt: return altgr.isOn
		default: return false
		}
	}

	// ======= Aim =======

	/// The middle of a key that no prediction can take, in key widths from its center.
	private static let heart: Float = 0.25
	/// The chance given to a letter no word expects, and that of a sign, which no word tells anything about.
	private static let rare: Float = 0.001
	private static let sign: Float = 0.03
	/// How far from its key a touch still counts, in key widths.
	private static let farthest: Float = 0.7

	/// The key a finger meant: in the heart of a key it is always that key; near an edge, the likelier letter wins.
	/// - Parameters:
	///   - likely: The share of each letter to come.
	///   - ratio: The height of a key in widths of a key.
	public func key(atX x: Float, y: Float, likely: [String: Float], ratio: Float = 1) -> Key? {
		func outside(_ key: Key) -> Float {
			let dx = max(0, max(key.x - x, x - key.x - key.width))
			let dy = max(0, max(key.y - y, y - key.y - key.height)) * ratio
			return dx * dx + dy * dy
		}
		func fromCenter(_ key: Key) -> Float {
			let dx = x - key.x - key.width / 2
			let dy = (y - key.y - key.height / 2) * ratio
			return dx * dx + dy * dy
		}
		guard let near = board.keys.min(by: { outside($0) < outside($1) }),
			outside(near) < KeyboardModel.farthest * KeyboardModel.farthest
		else { return nil }
		let spread = Float(settings.number("reach")) / 100
		if near.kind != .character || spread == 0 || likely.isEmpty { return near }
		if fromCenter(near) < KeyboardModel.heart * KeyboardModel.heart { return near }
		func chance(_ key: Key) -> Float {
			guard let value = value(key), value.count == 1, value.first!.isLetter else { return KeyboardModel.sign }
			return KeyboardModel.rare + (likely[Casing.lower(value)] ?? 0)
		}
		func score(_ key: Key) -> Float { log(chance(key)) - fromCenter(key) / (2 * spread * spread) }
		return board.keys.filter { $0.kind == .character }.max { score($0) < score($1) } ?? near
	}
}
