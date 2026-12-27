// apps/ergoptia/src/ios/src/core/KeyboardModel.swift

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

	public private(set) var settings: Settings
	public let typist: Typist
	public private(set) var board: Board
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
		typist.options.correction = settings.choice("correction")
		typist.options.tips = settings.number("tips")
		typist.options.hasSpaceAfterTip = settings.flag("tip_space")
		typist.options.pointsOnDoubleSpace = settings.flag("double_space")
		typist.options.undoes = settings.flag("undo")
		typist.options.learns = settings.flag("learn")
	}

	// ======= Places =======

	/// The board of the page shown.
	private func place() {
		switch page {
		case .signs: board = Board.signs()
		case .numbers:
			if case .numbers(let sign) = field { board = Board.numberPad(sign: sign, isCalculator: settings.text("pad_order") == "calculator") }
		case .letters, .emojis, .clips: board = letters()
		}
	}

	private func letters() -> Board {
		var shape = Board.Shape()
		shape.hasDigits = settings.flag("digits")
		shape.last = settings.choice("last_column")
		shape.middle = settings.choice("middle_key")
		shape.before = settings.text("before")
		shape.beyond = settings.text("beyond")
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
		let isStart = settings.flag("auto_capital") && field == .text && KeyboardModel.startsSentence(target?.before ?? "")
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
			// Only a letter as the key shows it says where the finger aimed.
			typist.type(value, touch: value == key.code.flatMap { typist.layout.value($0, []) } ? touch : nil)
		case .space: typist.type(typist.layout.value("Space", level ?? self.level) ?? " ")
		case .star: typist.type(Hotstrings.magic)
		case .tab: typist.type("\t")
		case .enter: typist.enter()
		case .back: typist.back()
		case .word: typist.backWord()
		case .shift:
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

	/// Writes a text of the emoji or clipboard page.
	public func write(_ text: String) {
		typist.moved()
		target?.insert(text)
	}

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

	/// The share of a key, around its center, that always types it.
	private static let core: Float = 0.6
	/// How far from its edge a likely key still counts, in key units.
	private static let reach: Float = 0.3
	/// How much a certain letter pulls, in squared key units.
	private static let pull: Float = 0.5

	/// The key a finger meant: the one it is on, or a likely letter beside it when it fell near the edge.
	/// - Parameter likely: The share of each letter to come.
	public func key(atX x: Float, y: Float, likely: [String: Float]) -> Key? {
		func distance(_ key: Key) -> Float {
			let dx = (x - key.x - key.width / 2) / key.width
			let dy = (y - key.y - key.height / 2) / key.height
			return dx * dx + dy * dy
		}
		func isIn(_ key: Key, _ slack: Float) -> Bool {
			x >= key.x - slack && x < key.x + key.width + slack && y >= key.y - slack && y < key.y + key.height + slack
		}
		let on = board.keys.first { isIn($0, 0) }
		if let on {
			let edge = (1 - KeyboardModel.core) / 2
			if isIn(on, -edge * min(on.width, on.height)) || on.kind != .character { return on }
		}
		let strength = Float(settings.number("aim")) / 100
		let near = board.keys.filter { isIn($0, KeyboardModel.reach) && (on == nil || $0.kind == .character) }
		return near.min { cost($0) < cost($1) } ?? on

		func cost(_ key: Key) -> Float {
			let letter = key.code.flatMap { typist.layout.value($0, []) } ?? ""
			return distance(key) - KeyboardModel.pull * strength * (likely[letter] ?? 0)
		}
	}
}
