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
	case letters, signs, numbers, emojis, clips, layouts

	/// Whether a list takes the place of the keys.
	public var isList: Bool { self == .emojis || self == .clips || self == .layouts }
}

/// What a field asks of the keyboard.
public enum FieldKind: Equatable, Sendable {
	case text
	/// The address of a site: no capital, no word of the dictionary.
	case address
	/// A search of ours: the same, without the keys of an address.
	case search
	/// An e-mail address: the same, and those typed before are offered.
	case mail
	/// Digits only, with the sign the field takes besides.
	case numbers(sign: String?)
}

/// How a field wants what is typed in it.
public struct FieldManners: Equatable, Sendable {
	/// Whether it asks for no correction, as one of code does.
	public var isCode = false
	/// Whether its sentences begin with a capital.
	public var hasCapitals = true
	/// Whether it looks for something: that is no sentence.
	public var isSearch = false
	/// What Enter does there.
	public var enter = EnterKey.line

	public init() {}
}

/// What a key asks of the screen, when it does more than write.
public enum KeyAction: Equatable, Sendable {
	case nextKeyboard, hide, settings, copy, cut, paste
	/// Reads the text aloud.
	case speak
	/// Puts the keyboard at one side for one hand, or back across the screen.
	case stand
	/// Opens the block that edits the text, or puts it away.
	case edit
	/// The halves of the keyboard part, or join.
	case hands
	/// Moves the cursor by characters.
	case move(Int)
	/// Moves the cursor by a line.
	case moveLine(Int)
	case deleteForward
	case deleteWordForward
	/// Types with the layout used before this one, or with the one left the longest ago.
	case lastLayout, nextLayout
	/// Gives the keyboard this place on the screen.
	case mode(KeyboardMode)
}

/// The state of the keyboard between two touches: its page, its layers, its
/// keys. Every touch goes through here; the screen draws what this says.
public final class KeyboardModel {
	/// The quickest second press on Shift that keeps it.
	private static let lockSeconds = Tuning.Keyboard.lockSeconds
	private static let wordJump = Tuning.Keyboard.wordJump
	/// From this width a screen counts as open, in points: an iPad, or a phone on its side.
	public static let wide = Double(Tuning.Keyboard.wide)

	public private(set) var settings: Settings
	public let typist: Typist
	public private(set) var board: Board {
		didSet { boardVersion += 1 }
	}
	/// What stands over the letters of the board, by the code of each.
	private var overs: [String: String] = [:]
	/// Changes with the board: who follows its keys need not look at each of them after each letter.
	public private(set) var boardVersion = 0
	/// Whether a key leads to the emojis, so that the bar need not.
	public var keysHaveEmojis: Bool { board.keys.contains { $0.kind == .emoji } }
	public private(set) var page = Page.letters
	public private(set) var shift = LayerState.off
	public private(set) var altgr = LayerState.off
	public private(set) var field = FieldKind.text
	public private(set) var manners = FieldManners()
	/// Where the fingers fall, for who lets the keys follow them.
	public let aims: Aims?
	/// The side the keyboard stands at and how the screen is held, for each of which the fingers have their habits.
	public var standing = "" {
		didSet { if standing != oldValue { nameAims() } }
	}
	/// What Enter says it does.
	public var enter: EnterKey { settings.flag("enterSign") ? manners.enter : .line }
	/// How Backspace held or slid from goes.
	public private(set) var eraser: Eraser
	/// The steps of the user, when the help to aim follows them; nil while nobody reads the sensor.
	public var walk: Walk?
	private let boards: [String: [Board.Column]]
	private weak var target: TextTarget?
	private var isSplit = false
	/// Whether a narrow keyboard stands in two halves, for the thumbs.
	private var isParted = false
	/// How many columns share a narrow width while its halves are together.
	private var narrowColumns = 0.0
	private var isWide = false
	/// The way the keyboard is shown, which says what sizes it has.
	public var mode: Mode { isSplit ? .split : isWide ? .whole : .narrow }
	private var needsGlobe = false
	private var shiftPressed: Double?
	/// The big keys of the layout, or nil for the usual ones.
	private(set) var bigKeys: BigKeys?
	/// The same while they are on the screen.
	public var big: BigKeys? { page == .signs || page == .numbers ? nil : bigKeys }
	/// Where each thumb goes on them.
	public var thumbs = Thumbs()
	/// Whether the left hand types: the big keys are then as in a mirror.
	private var isLeftHanded = false
	private let pause: Pause
	/// What the big keys tell besides what a press does.
	public weak var screen: BigKeysScreen? {
		didSet { bigKeys?.screen = screen }
	}

	/// - Parameters:
	///   - boards: The column keyboards of boards.json.
	///   - pause: Ends a letter written with signals, and moves the light of the scanning.
	///   - touches: What was learned of where the fingers fall.
	public init(
		settings: Settings, typist: Typist, boards: [String: [Board.Column]], target: TextTarget, pause: Pause = NoPause(), touches: Data? = nil
	) throws {
		aims = settings.flag("aims") ? try Aims(kept: touches) : nil
		self.pause = pause
		self.settings = settings
		self.typist = typist
		self.boards = boards
		self.target = target
		eraser = Eraser(settings)
		board = Board.signs()
		configure()
		enlarge()
		place()
		nameAims()
	}

	/// Makes the big keys of the layout, when it has some.
	private func enlarge() {
		bigKeysLeave()
		bigKeys = typist.layout.big.map { board in
			BigKeys(
				board, settings, typist: typist, target: target, pause: pause, screen: screen, rows: { [weak self] in self?.scanned ?? [] },
				layer: { [weak self] in self?.shift ?? .off }, used: { [weak self] in self?.used() },
				write: { [weak self] in self?.write(made: $0) })
		}
	}

	private func configure() {
		typist.options.correction = settings.choice("correct")
		typist.options.tips = settings.number("tips")
		typist.options.hasSpaceAfterTip = settings.flag("tipSpace")
		typist.options.hasSpaceAfterStar = settings.flag("starSpace")
		typist.options.wraps = settings.flag("wrap") ? typist.wraps.groups.filter { settings.flag("wrap_\($0)") } : []
		typist.options.correctsBeforeEnter = settings.flag("correctSend")
		typist.options.pointsOnDoubleSpace = settings.flag("point")
		typist.options.undoes = settings.flag("undo")
		typist.options.expandsCode = settings.flag("hotCode")
		typist.hotstrings.links = settings.number("hotLinks")
		typist.options.teaches = settings.flag("lessons")
		(typist.options.tiesUnits, typist.options.tiesSigns) = (settings.flag("unitSpace"), settings.flag("frenchSpace"))
		typist.options.trustsSlow = settings.flag("trustSlow")
		typist.options.changesSelection = settings.flag("selected")
		typist.options.offersWhole = settings.flag("wordsWhole")
		typist.options.erasesDrawn = settings.flag("glideBack")
		typist.options.learns = settings.flag("learn")
		typist.options.offersNext = settings.flag("learnNext")
		typist.options.taker = settings.choice("learnTake")
		typist.options.sums = settings.flag("sums")
		typist.options.recases = settings.flag("shiftCase")
		(typist.options.knowsAddresses, typist.options.learnsAddresses) = (settings.flag("mail"), settings.flag("mailLearn"))
	}

	/// Changes a setting over the keys, and notes it among those the keyboard keeps for itself.
	public func choose(_ value: SettingsCatalog.Value?, for id: String, in choices: inout Settings.Choices) {
		settings.choose(value, for: id, in: &choices)
	}

	// ======= Places =======

	/// The board of the page shown.
	private func place() {
		// Out of sight, no light moves.
		if big == nil { bigKeys?.scan?.stop() }
		switch page {
		case .signs: board = Board.signs()
		case .numbers:
			guard case .numbers(let sign) = field else { return }
			var pad = Board.Pad()
			(pad.sign, pad.sides, pad.needsGlobe) = (sign, settings.choice("padSides"), needsGlobe)
			pad.isCalculator = settings.text("padOrder") == "calculator"
			board = Board.numberPad(pad)
		case .letters, .emojis, .clips, .layouts:
			if let bigKeys {
				let wide = Float(keysWidth) / bigKeys.board.column(Float(keysWidth))
				let gap = bigKeys.board.isHalved && keysWidth > 0 ? wide - bigKeys.board.columns : 0
				board = Board.big(bigKeys.board, gap: gap, isMirrored: isLeftHanded, needsGlobe: needsGlobe)
				return
			}
			board = letters()
			if settings.flag("digitsBelow") { board.sinkDigits() }
			if settings.flag("fieldKeys"), let first = FieldKeys.first(field) { board.putFieldKeys(first) }
			overs = Over.of(board.keys, digits: settings.flag(Over.digits), signs: settings.flag(Over.signs))
		}
		board.free(Float(settings.number("backGap")) / 100)
	}

	private func letters() -> Board {
		var shape = Board.Shape()
		/// The name of a setting that each way to show the keyboard has for itself.
		func own(_ id: String) -> String { id + mode.rawValue }
		shape.hasDigits = settings.flag(own("digits")) && !settings.flag(Over.digits)
		shape.last = settings.choice(own("last"))
		shape.middle = settings.choice(own("middle"))
		shape.before = settings.text(own("before"))
		shape.beyond = settings.text(own("beyond"))
		shape.zero = settings.text(own("zero"))
		shape.center = settings.text("center")
		shape.needsGlobe = needsGlobe
		shape.row = settings.text(isSplit ? "split_row" : isWide ? "whole_row" : "row")
		func drawn(_ gap: Float) -> Board {
			shape.gap = gap
			switch settings.text(own("shape")) {
			case "compact": return Board.compact(typist.layout, shape)
			case "iso": return Board.full(typist.layout, shape, isAnsi: false)
			case "ansi": return Board.full(typist.layout, shape, isAnsi: true)
			case let id:
				guard let columns = boards[id] else { preconditionFailure("no board \(id)") }
				return Board.columns(typist.layout, columns, shape)
			}
		}
		guard isSplit else {
			// Nothing stands between the halves of a narrow keyboard.
			shape.center = ""
			let whole = drawn(0)
			if isWide { return whole }
			narrowColumns = Double(whole.width)
			let gap = isParted ? KeyboardMode.gap(settings, width: keysWidth, columns: narrowColumns) : 0
			return gap > 0 ? drawn(Float(gap)) : whole
		}
		let center = Board.centerWidth(shape.center)
		if center > 0 {
			// The margins of these keys are a length, whatever the width of the screen: the first board tells how many keys share
			// the rest. On a narrower screen they give way before the keys get too small.
			let width = Double(drawn(center).width)
			let apart = min(centerMargin, max(0, (keysWidth - width * KeyboardModel.leastKey) / 2))
			if apart <= 0 { return drawn(center) }
			shape.centerMargin = Float(apart * width / (keysWidth - 2 * apart))
			return drawn(center + 2 * shape.centerMargin)
		}
		// The setting is the share of the width left free: the keys then stand on what remains.
		let share = Float(settings.number("split_gap")) / 100
		return drawn(drawn(0).width * share / (1 - share))
	}

	/// The fingers have their habits for each layout, on each screen, for one hand or both.
	private func nameAims() {
		aims?.move(to: "\(typist.layout.id)/\(mode.rawValue)/\(standing)")
		follow()
	}

	/// The words are judged from where the areas went: who follows the keys looks at them again.
	private func follow() {
		guard let aims, aims.turn != followed else { return }
		followed = aims.turn
		boardVersion += 1
	}

	private var followed = 0

	/// How far the area of a key went to where the fingers fall.
	private func aim(_ key: Key) -> (x: Float, y: Float) { aims?.shift(key) ?? (x: 0, y: 0) }

	/// The screen became wide or narrow, or the keyboard changed its mode.
	/// - Parameter isCut: Whether it stands in two halves; nil when the old switch of the wide screens says it.
	public func setWide(_ isWide: Bool, isCut: Bool? = nil) {
		let (before, wasParted) = (mode, isParted)
		self.isWide = isWide
		isSplit = isWide && (isCut ?? settings.flag("split"))
		isParted = !isWide && isCut == true
		if mode != before || isParted != wasParted {
			place()
			nameAims()
		}
	}

	/// The least width of a key before the margins of those between the hands give way, in points.
	private static let leastKey = Double(Tuning.Keyboard.keyLeast)
	/// The width of all the keys, and what stays free beside those between the hands, in points.
	private var keysWidth = 0.0
	private var centerMargin = 0.0

	/// Tells the width of all the keys and the margins of those between the hands, in points.
	public func setWidth(_ width: Double, centerMargin margin: Double) {
		guard (width, margin) != (keysWidth, centerMargin) else { return }
		(keysWidth, centerMargin) = (width, margin)
		if isSplit || isParted || bigKeys?.board.isHalved == true { place() }
	}

	/// Whether two halves fit in this width, in points, with keys a finger hits; a wide screen always has the room.
	public func parts(in width: Double) -> Bool {
		if width >= KeyboardModel.wide { return true }
		if bigKeys != nil { return false }
		let keys = Sizes(settings, .narrow, isLying: false).keys(in: width, isPad: false)
		return KeyboardMode.gap(settings, width: keys.width, columns: narrowColumns) > 0
	}

	/// Whether the keys are narrower than a finger hits well.
	public var hasSmallKeys: Bool { KeyboardMode.isSmall(width: keysWidth, columns: Double(board.width)) }

	/// Tells which hand types.
	public func setHand(isLeft: Bool) {
		guard isLeft != isLeftHanded else { return }
		isLeftHanded = isLeft
		if bigKeys != nil { place() }
	}

	/// Whether the big keys are as in a mirror.
	public var isMirrored: Bool { isLeftHanded && bigKeys?.board.isHalved == false }

	/// Whether the user can change keyboards only through a key of ours.
	public func setNeedsGlobe(_ needsGlobe: Bool) {
		guard needsGlobe != self.needsGlobe else { return }
		self.needsGlobe = needsGlobe
		place()
	}

	/// Types with another layout from now on.
	public func use(_ layout: Layout) {
		typist.layout = layout
		enlarge()
		(shift, altgr) = (.off, .off)
		show(.letters)
		capitalize()
	}

	/// Another field: its page, and what may be written there.
	public func start(_ field: FieldKind, _ manners: FieldManners = FieldManners()) {
		(self.field, self.manners) = (field, manners)
		// What the field before held is settled by what that one was.
		typist.leave()
		// A space of ours would be wrong in a code.
		typist.options.takesSpaces = field == .text && !manners.isCode
		typist.options.isProse = !manners.isCode
		typist.options.isSearch = manners.isSearch
		typist.options.isAddress = field == .mail
		if case .numbers = field, settings.flag("pad") { page = .numbers } else { page = .letters }
		typist.options.takesWords = field == .text
		typist.startField()
		bigKeys?.clear()
		if case .numbers = field { aims?.start(learns: false) } else { aims?.start(learns: true) }
		follow()
		(shift, altgr) = (.off, .off)
		place()
		capitalize()
	}

	/// Leaves the text as it is typed, or not any more. It lasts as long as the keyboard is open: nobody should wonder
	/// tomorrow why nothing is corrected.
	public func leaveAlone(_ isQuiet: Bool) {
		guard isQuiet != typist.options.isQuiet else { return }
		typist.options.isQuiet = isQuiet
		typist.moved()
		capitalize()
	}

	/// Whether the text is left as it is typed.
	public var isQuiet: Bool { typist.options.isQuiet }

	/// Whether something is changed by itself in this field, so that the user may ask for the contrary.
	public var takesQuiet: Bool { field == .text && !manners.isCode && (page == .letters || page == .signs) }

	/// After what ends a visit to the signs, the letters come back by themselves.
	private func leaveSigns() { if page == .signs, settings.flag("lettersBack") { show(.letters) } }

	public func show(_ page: Page) {
		self.page = page
		place()
	}

	// ======= Layers =======

	var level: Layout.Level {
		var level: Layout.Level = []
		if shift.isOn { level.insert(.shift) }
		if altgr.isOn { level.insert(.altgr) }
		return level
	}

	/// Opens Shift at the start of a sentence, unless the user chose a layer.
	public func capitalize() {
		defer { isShiftAsked = false }
		guard shift != .locked, !altgr.isOn, typist.deadKey == nil else { return }
		let isWanted = settings.flag("caps") && field == .text && manners.hasCapitals && !typist.options.isSearch && !isQuiet
		let before = target?.before ?? ""
		// The item before decides for the next one, when the user wants it so.
		let item = settings.flag("listCase") ? typist.rules.isItemCapital(before) : nil
		let opens = item ?? typist.capitals.opens(typist.line, isStart: KeyboardModel.startsSentence(before))
		shift = isWanted && opens ? .once : .off
	}

	/// Whether a sentence starts at the end of a text, as Android tells its keyboards: what opens after the spaces and what
	/// closes before them say nothing. `Capitals` then has the last word.
	static func startsSentence(_ before: String) -> Bool {
		func without(_ signs: String, _ text: Substring) -> Substring {
			text.prefix(text.count - text.reversed().prefix(while: signs.contains).count)
		}
		let opened = without("\"'([{", Substring(before))
		let left = without(" \t\u{00A0}\u{202F}", opened)
		guard let last = left.last, last != "\n" else { return true }
		return left.count < opened.count && without("\"')]}", left).last.map(".!?…".contains) ?? false
	}

	/// Whether the user asked for Shift, rather than the start of a sentence.
	private var isShiftAsked = false

	/// The layer whose key is held now, what it was before, and whether a key was typed on it.
	private var held: (kind: KeyKind, before: LayerState, isUsed: Bool)?

	/// Whether the layer of a key lasts while that key is held, instead of one letter.
	public func isHeld(_ key: Key) -> Bool { settings.flag("momentary") && (key.kind == .shift || key.kind == .alt) }

	/// A finger went down on the key of a layer: it is open until the finger leaves.
	public func hold(_ kind: KeyKind) {
		held = (kind, kind == .shift ? shift : altgr, false)
		if kind == .shift { shift = .locked } else { altgr = .locked }
	}

	/// The finger left the key of a layer.
	/// - Returns: Whether something was typed meanwhile. If not, the key was only pressed, and does what it does then.
	public func release(_ kind: KeyKind) -> Bool {
		guard let held, held.kind == kind else { return false }
		self.held = nil
		let state = held.isUsed ? .off : held.before
		if kind == .shift { shift = state } else { altgr = state }
		if held.isUsed { capitalize() }
		return held.isUsed
	}

	func used() {
		held?.isUsed = true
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
		let value = value(key, on: level)
		return key.text ?? value.flatMap { bigKeys?.drawn($0) } ?? typist.layout.drawn(value)
	}

	/// What stands over a letter, or nil: nothing over the big keys, nor on the layer of AltGr.
	public func over(_ key: Key) -> String? {
		guard key.kind == .character, let code = key.code, bigKeys == nil, !level.contains(.altgr) else { return nil }
		return overs[code]
	}

	/// The sign a trace writes instead of a word, when the finger only went up from its key.
	public func rises(_ key: Key, _ trace: [(x: Float, y: Float)]) -> String? {
		guard let over = over(key), let code = key.code, Over.rises(code, trace) else { return nil }
		return over
	}

	/// What a slide on this key writes, or nil when the user wants none.
	public func slide(_ key: Key, isUp: Bool) -> Over.Slide? {
		let over = over(key)
		guard over != nil || settings.flag("swipe") else { return nil }
		return Over.slide(isUp: isUp, hasOver: over != nil, hasAltgr: value(key, on: .altgr) != nil)
	}

	/// How often each sign of a long press was taken, which counts only once the user asks for it.
	public var heldUses = HeldUses()

	/// What a long press offers over a key: what it writes now, then its other signs; one alone when there is nothing to
	/// choose. Each is what `pick` writes, and `drawn(_:)` says how it is shown.
	public func signs(over key: Key) -> [String] {
		guard let now = value(key) else { return [] }
		let signs: [String]
		if key.kind == .character, let code = key.code {
			signs = Held.signs(typist.layout, code: code, now: now, own: settings.held(typist.layout.id)[code], accents: settings.letterAccents)
		} else {
			signs = FieldKeys.choices(now)
		}
		let sorted = settings.flag("heldByUse") ? heldUses.sorted(signs) : signs
		// What the key shows is what the finger finds first.
		guard let over = over(key), let first = sorted.first else { return sorted }
		return [first, over] + sorted.dropFirst().filter { $0 != over }
	}

	/// How a sign a long press offers is shown.
	public func drawn(_ sign: String) -> String { typist.layout.drawn(sign) }

	/// Writes a sign that a long press offered.
	public func pick(_ sign: String) {
		if settings.flag("heldByUse"), settings.flag("learn") { heldUses.use(sign) }
		typist.type(sign)
		used()
	}

	// ======= Touches =======

	/// The height of a row for the width of a key, as drawn: distances are measured in widths.
	public var ratio: Float = 1
	/// The part of a key, from its middle, that a finger aiming at it seldom leaves.
	private static let aimed = Float(Tuning.Keyboard.aimed)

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
		if let big { return big.board.neighbours(board.keys, in: typist.layout, isMirrored: isMirrored) }
		func single(_ value: String?) -> UInt16? { value?.utf16.count == 1 ? value!.utf16.first : nil }
		return board.keys.compactMap { key in
			let value = key.kind == .space ? " " : key.text ?? key.code.flatMap { typist.layout.value($0, []) }
			guard let letter = single(value) else { return nil }
			// « ; » after its space, on the key of « , ».
			let shifted = key.code.flatMap { typist.layout.value($0, .shift) }
			let sign = shifted.flatMap { Layout.deadKey($0) == nil ? $0.unicodeScalars.last : nil }.flatMap { $0.isLetter ? nil : single(String($0)) }
			let aim = aim(key)
			return KeyNeighbours.Key(letter: letter, left: key.x, top: key.y * ratio, width: key.width, height: key.height * ratio)
				.typing(sign.map { [$0] } ?? []).aimed(right: aim.x, below: aim.y * ratio)
		}
	}

	/// A key was pressed.
	/// - Parameters:
	///   - level: The layer a slide or a long press opened for this key.
	///   - touch: Where the finger fell, in key units.
	///   - time: In seconds, to tell a double press.
	/// - Returns: What the screen has left to do.
	public func press(_ key: Key, on level: Layout.Level? = nil, touch: (x: Float, y: Float)? = nil, time: Double) -> KeyAction? {
		if let bigKeys {
			if key.kind == .character, big != nil {
				press(key, .side(nil), on: level, time: time)
				return nil
			}
			if key.kind == .back {
				switch bigKeys.back() {
				case .signal:
					typist.counter?.key(erases: true)
					return nil
				case .letter:
					typist.counter?.key(erases: true)
					used()
					return nil
				case .nothing: thumbs[isLeftHanded].drop()
				}
			} else if !KeyboardModel.layers.contains(key.kind) {
				bigKeys.end()
			}
		}
		let correction = typist.options.correction
		// The words of the keys were chosen among all: nothing corrects them.
		if bigKeys?.isGuessing == true { typist.options.correction = .off }
		defer { typist.options.correction = correction }
		guard let action = instead(key) else { return work(key, on: level, touch: touch, time: time) }
		// The layer stays open until something is written: several characters may go, one press after the other.
		held?.isUsed = true
		let layers = (shift, altgr, isShiftAsked)
		let left = act(action, time: time)
		if !KeyboardModel.writing.contains(action) { (shift, altgr, isShiftAsked) = layers }
		return left
	}

	// ======= Actions =======

	/// The actions that end a layer, as a letter does.
	private static let writing = Set(["enter", "newline", "tab", "lock"])
	static let nothing = "none"

	/// What a key that writes nothing does on the layer that is open, instead of its usual work; or nil.
	private func instead(_ key: Key) -> String? {
		guard !page.isList, typist.deadKey == nil, key.kind != .character, key.kind != .text else { return nil }
		let isShifted = held?.kind == .shift || (shift == .once && isShiftAsked) || (shift == .locked && held == nil && settings.flag("layersLocked"))
		guard altgr.isOn || isShifted else { return nil }
		let id = "on_\(altgr.isOn ? "alt" : "shift")_\(key.kind.rawValue)"
		guard settings.has(id), settings.text(id) != KeyboardModel.nothing else { return nil }
		return settings.text(id)
	}

	/// The key whose sign a key shows now.
	public func shown(_ key: Key) -> KeyKind { instead(key).flatMap(KeyboardModel.kind) ?? key.kind }

	/// The key that does an action, or nil for those without a key.
	private static func kind(_ action: String) -> KeyKind? {
		switch action {
		case "newline": return .enter
		case "lock": return .caps
		case "lineup": return .up
		case "linedown": return .down
		// iOS gives a keyboard the text alone.
		case "paste_plain": return .paste
		default: return KeyKind(rawValue: action)
		}
	}

	/// What a move of one or several fingers does, or nil.
	public func action(_ move: Move, fingers: Int) -> String? {
		let id = "gesture_\(fingers)_\(move.rawValue)"
		guard settings.has(id), settings.text(id) != KeyboardModel.nothing else { return nil }
		return settings.text(id)
	}

	/// Whether two fingers or more do something together: the keys then wait to know what they are.
	public private(set) lazy var hasGestures = (2...3).contains { fingers in Move.allCases.contains { action($0, fingers: fingers) != nil } }

	/// Does an action of a gesture or of a layer.
	/// - Returns: What the screen has left to do.
	public func act(_ action: String, time: Double) -> KeyAction? {
		switch action {
		case "lastlayout": return .lastLayout
		case "nextlayout": return .nextLayout
		case "keysleft": return .mode(.left)
		case "keysright": return .mode(.right)
		case "keyswide": return .mode(.standard)
		case "deletestart", "deleteend":
			typist.eraseLine(toEnd: action == "deleteend")
			capitalize()
			return nil
		default:
			if let edit = LineEdit(rawValue: action) {
				if let target, edit.run(in: target) {
					typist.moved()
					capitalize()
				}
				return nil
			}
			if let jump = Jump(rawValue: action) { return .move(jump.characters(before: target?.before ?? "", after: target?.after ?? "")) }
			guard let kind = KeyboardModel.kind(action) else { preconditionFailure("no action \(action)") }
			return work(Key(kind: kind), time: time)
		}
	}

	private static let apostrophes = Set(["'", "’"])

	/// The usual work of a key, and what it tells of where the fingers fall.
	private func work(_ key: Key, on level: Layout.Level? = nil, touch: (x: Float, y: Float)? = nil, time: Double) -> KeyAction? {
		let action = write(key, on: level, touch: touch, time: time)
		guard let aims else { return action }
		if let word = typist.corrected {
			let keys = board.keys.filter { $0.kind == .character }.reduce(into: [String: Key]()) { keys, key in
				if let value = key.code.flatMap({ typist.layout.value($0, []) }), keys[value] == nil { keys[value] = key }
			}
			aims.mend(word.typed, into: word.good, keys: keys)
		} else if key.kind != .back, target?.before.unicodeScalars.last?.isLetterOrDigit != true {
			aims.settle()
		}
		return action
	}

	private func write(_ key: Key, on level: Layout.Level? = nil, touch: (x: Float, y: Float)? = nil, time: Double) -> KeyAction? {
		switch key.kind {
		case .character, .text:
			guard let value = key.text ?? key.code.flatMap({ typist.layout.value($0, level ?? self.level) }) else { return nil }
			// Only what the key writes alone or with Shift says where the finger aimed.
			let isOwn = [[], .shift].contains(level ?? self.level)
			if isOwn, let touch, typist.deadKey == nil { aims?.touch(key, value, x: touch.x, y: touch.y) }
			typist.type(value, touch: isOwn ? touch.map(scaled) : nil, time: time)
			if KeyboardModel.apostrophes.contains(value) { leaveSigns() }
		case .space:
			typist.type(typist.layout.value("Space", level ?? self.level) ?? " ")
			leaveSigns()
		case .star: typist.type(Hotstrings.magic)
		case .tab: typist.type("\t")
		case .enter: typist.enter()
		case .back:
			let before = target?.before.count
			typist.back(edge: edge(key, touch))
			if !typist.hasUndone, target?.before.count == before.map({ $0 - 1 }) { aims?.erase() }
		case .word: typist.backWord()
		case .shift:
			if shift == .off, typist.recase(isHeld: false) { return nil }
			if let edge = edge(key, touch) { typist.slip(x: edge.x, y: edge.y) }
			let isDouble = shiftPressed.map { time - $0 < KeyboardModel.lockSeconds } ?? false
			shift = shift == .locked ? .off : isDouble ? .locked : shift == .once ? .off : .once
			shiftPressed = time
			isShiftAsked = shift == .once
			return nil
		case .caps:
			shift = shift == .locked ? .off : .locked
			return nil
		case .quiet:
			leaveAlone(!isQuiet)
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
			return .hands
		case .undo:
			typist.undo()
		case .redo:
			typist.redo()
		case .speak: return .speak
		case .globe: return .nextKeyboard
		case .hide: return .hide
		case .settings: return .settings
		case .stand: return .stand
		case .edit: return .edit
		case .layouts:
			show(page == .layouts ? .letters : .layouts)
			return nil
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

	/// A finger lands on Backspace, which is about to remove a letter.
	public func landOnBack() { eraser.lands(target?.before ?? "") }

	/// A finger slides on Backspace: to the left each step removes a word, back to the right it gives the words back.
	/// - Parameter count: How many words its place stands for; none gives back the letter that the key took too.
	public func eraseWords(_ count: Int) {
		guard let target else { return }
		typist.moved()
		eraser.slides(count, in: target)
	}

	/// The finger left Backspace: what it removed is gone.
	public func endErasing() {
		typist.slides(over: eraser.ends())
		capitalize()
	}

	/// What a field of numbers is offered: the way back to its digits, and the number just copied, out of its message.
	/// - Parameter copied: The text just copied, or nil.
	public func numberTips(copied: String?) -> [Tip] {
		guard case .numbers = field else { return [] }
		var tips: [Tip] = []
		if page != .numbers, settings.flag("pad") { tips.append(Tip(label: "Pavé numérique", kind: .pad, removed: "")) }
		if let number = copied.flatMap({ Clips.code(in: $0) ?? Clips.number($0) }) { tips.append(Tip(label: number, kind: .copied(number), removed: "")) }
		return tips
	}

	/// Whether a word is being written: what was copied is offered only between two words.
	public var isInWord: Bool { target?.before.last.map { !$0.isWhitespace } ?? false }

	/// What the bar offers over the letters: what the big keys wait for, else what the text tells.
	public func tips() -> [Tip] {
		guard let bigKeys else { return typist.tips() }
		let waiting = bigKeys.offers
		if !waiting.isEmpty { return waiting.map { Tip(label: $0, kind: .signals, removed: "") } }
		let (words, shown) = bigKeys.guessed
		if words.isEmpty { return typist.tips() }
		// The first one is written already.
		return words.prefix(max(1, typist.options.tips)).enumerated().map { Tip(label: $1, kind: $0 == 0 ? .correction : .word, removed: shown) }
	}

	public func take(_ tip: Tip) {
		if tip.kind == .signals { return }
		if tip.kind == .pad { return show(.numbers) }
		typist.take(tip)
		used()
	}

	/// Shift was held: changes the case of the word at the cursor.
	/// - Returns: Whether it did.
	public func holdShift() -> Bool { shift == .off && typist.recase(isHeld: true) }

	/// Whether a finger that slides over the letters may draw a word now.
	public var canDraw: Bool { page == .letters && bigKeys == nil && !altgr.isOn && typist.canDraw }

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

	/// The language of the sentence, which Space says when the user wants it; nil when nothing tells it.
	public var language: Language? {
		guard settings.flag("languageCue"), field == .text, page == .letters, let words = typist.words else { return nil }
		return words.language(target?.before ?? "").flatMap(Language.init(code:))
	}

	// ======= Big keys =======

	/// The keys that open a layer: what waits goes on after them.
	private static let layers = Set([KeyKind.shift, .caps, .alt])
	/// How far from its key a touch still counts on a board of big keys, in points.
	private static let bigReach = Float(Tuning.Keyboard.bigReach)

	/// Writes a letter that signals made, as a capital under Shift.
	private func write(made text: String) {
		typist.type(shift.isOn ? Casing.upper(text) : text)
		used()
	}

	/// Fingers did something on a big key.
	/// - Parameter level: The layer that a long press opened for this key.
	public func press(_ key: Key, _ gesture: BigGesture, on level: Layout.Level? = nil, time: Double) {
		guard let big, let own = key.code else { return }
		let level = level ?? self.level
		var value = big.board.value(own, level, in: typist.layout)
		var touch: (x: Float, y: Float)?
		switch gesture {
		case .stroke(let stroke, let milliseconds):
			if Signal.isOne(value) {
				value = value.map { big.held($0, milliseconds) }
				break
			}
			let (code, slid) = big.board.meant(key, stroke, level, in: typist.layout, turns: thumbs[isLeftHanded], isMirrored: isMirrored)
			if let slid, !level.contains(.altgr), typist.options.learns {
				thumbs[isLeftHanded].slid(slid.side, away: slid.away)
			} else {
				thumbs[isLeftHanded].settle()
			}
			value = big.board.value(code, level, in: typist.layout).map { stroke.isCapital ? Casing.upper($0) : $0 }
			touch = big.board.fell(own, stroke)
		case .certain(let letter): value = letter
		case .side(let side?): value = big.board.value(big.board.side(key, side, isMirrored: isMirrored), level, in: typist.layout)
		case .side(nil): value = value.map { big.held($0, 0) }
		case .landed: break
		case .drew(let line):
			if let value { big.draws(value, line) }
			return
		case .looped(let loop): value = value.map { Loops.ended($0, loop) }
		case .lifted: value = value.map(Loops.lifted)
		}
		guard let value else { return }
		if !Signal.isOne(value) { big.end() }
		switch big.takes(value, time: time) {
		case .signal: return
		// The word may change with each key: it counts for one letter, as on Android.
		case .letter: typist.counter?.key()
		case .nothing: typist.type(value, touch: touch)
		}
		used()
	}

	/// The keys that fingers pressed together make one signal.
	public func press(together keys: [Key]) {
		big?.together(keys.compactMap { value($0) })
	}

	/// The letters of a key that a long press tells apart, none on one that has a single one.
	public func certain(_ key: Key) -> [String] {
		guard big != nil, let value = value(key), Group.isOne(value) else { return [] }
		return Group.letters(value)
	}

	/// What a big key writes on one of its sides, as it is drawn; nil where nothing is.
	public func drawn(_ key: Key, side: Int) -> (text: String, isSeldom: Bool)? {
		guard let big else { return nil }
		let code = big.board.side(key, side, isMirrored: isMirrored)
		return big.board.value(code, level, in: typist.layout).map {
			(typist.layout.drawn($0), big.board.isSeldom(code) && !level.contains(.altgr))
		}
	}

	/// The side that a finger on a big key means now, or nil for the key itself.
	public func side(_ key: Key, _ stroke: Stroke) -> Int? {
		big.flatMap {
			$0.board.meant(key, stroke, level, in: typist.layout, turns: thumbs[isLeftHanded], isMirrored: isMirrored).slid?.side
		}
	}

	/// What a screen reader says of a key whose value is no text, or nil.
	public func spoken(_ key: Key) -> String? { value(key).flatMap { big?.spoken($0) } }

	/// The big key under a point, or the nearest one a finger may have meant.
	/// - Parameters:
	///   - area: Where each key is drawn.
	///   - unit: The size of one column and one row, in points.
	public func key(at point: SIMD2<Float>, area: (Key) -> Area, unit: SIMD2<Float>) -> Key? {
		guard let big else { return nil }
		let near = board.keys.map { (key: $0, away: big.board.distance($0, area($0), unit: unit, isMirrored: isMirrored, to: point)) }
			.min { $0.away < $1.away }
		return near.flatMap { $0.away <= KeyboardModel.bigReach ? $0.key : nil }
	}

	/// What the bar shows: the light goes over no other.
	public var offered: [Tip] = []

	/// What the light goes over: what the bar offers, then the keys, row after row.
	private var scanned: [[Scan.Target]] {
		let offers = offered.indices.map { Scan.Target.tip($0) }
		let rows = Dictionary(grouping: board.keys.indices) { board.keys[$0].y }.sorted { $0.key < $1.key }.map(\.value)
		return (offers.isEmpty ? [] : [offers]) + rows.map { $0.sorted { board.keys[$0].x < board.keys[$1].x }.map { .key($0) } }
	}

	/// A finger is on the big keys, or the last one left them.
	public func bigKeysTouched(_ isTouched: Bool) { bigKeys?.touched(isTouched) }

	/// The keyboard goes away: what waits is let go, and no light moves.
	public func bigKeysLeave() {
		bigKeys?.clear()
		bigKeys?.scan?.stop()
	}

	/// What the one button chose, which the screen does before the light starts again: it then finds the new offers.
	public enum Chosen: Equatable, Sendable {
		case tip(Tip)
		/// A key, which did its work, with what the screen has left to do.
		case key(KeyAction?)
	}

	/// The one button was pressed.
	/// - Returns: What it chose, or nil when it only went into a row or woke the light.
	public func pressScan(time: Double) -> Chosen? {
		guard let chosen = big?.scan?.press() else { return nil }
		switch chosen {
		case .tip(let place): return .tip(offered[place])
		case .key(let place): return .key(press(board.keys[place], time: time))
		}
	}

	/// Whether the light is on this key.
	public func isLit(_ key: Key) -> Bool {
		guard let scan = big?.scan, scan.isRunning, let place = board.keys.firstIndex(where: { $0.x == key.x && $0.y == key.y }) else { return false }
		return scan.lights(.key(place))
	}

	// ======= Aim =======

	/// The middle of a key that no prediction can take, in key widths from its center.
	private static let heart = Float(Tuning.Keyboard.heart)
	/// The chance given to a letter no word expects, and that of a sign, which no word tells anything about.
	private static let rare = Float(Tuning.Keyboard.rare)
	private static let sign = Float(Tuning.Keyboard.sign)
	/// How far from its key a touch still counts, in key widths.
	private static let farthest = Float(Tuning.Keyboard.farthest)

	/// How far a likely letter reaches, as a share of a key.
	private func reach(at time: Double) -> Float {
		let usual = settings.number("reach")
		return Float(walk?.reach(usual, at: time) ?? usual) / 100
	}

	/// The key a finger meant: in the heart of a key it is always that key; near an edge, the likelier letter wins.
	/// - Parameters:
	///   - likely: The share of each letter to come.
	///   - ratio: The height of a key in widths of a key.
	///   - time: In seconds, to tell whether the user walks.
	public func key(atX x: Float, y: Float, likely: [String: Float], ratio: Float = 1, time: Double = 0) -> Key? {
		let isFreed = board.keys.contains { $0.freed > 0 && x < $0.x && x >= $0.x - $0.freed && y >= $0.y && y < $0.y + $0.height }
		if isFreed { return nil }
		/// How far from the area of a key: over 0 outside; inside, the less the nearer to its middle. Two areas that overlap share.
		func outside(_ key: Key) -> Float {
			let aim = aim(key)
			let (left, top) = (key.x + aim.x, key.y + aim.y)
			let dx = max(0, max(left - x, x - left - key.width))
			let dy = max(0, max(top - y, y - top - key.height)) * ratio
			if dx > 0 || dy > 0 { return dx * dx + dy * dy }
			let (inX, inY) = (2 * (x - left) / key.width - 1, 2 * (y - top) / key.height - 1)
			return inX * inX + inY * inY - 2
		}
		func fromMiddle(_ key: Key, _ aim: (x: Float, y: Float)) -> Float {
			let dx = x - key.x - key.width / 2 - aim.x
			let dy = (y - key.y - key.height / 2 - aim.y) * ratio
			return dx * dx + dy * dy
		}
		func fromCenter(_ key: Key) -> Float { fromMiddle(key, aim(key)) }
		// The drawn middle of a key stays its own, wherever the areas go.
		if aims?.isReady == true, let drawn = board.keys.first(where: { fromMiddle($0, (0, 0)) < KeyboardModel.heart * KeyboardModel.heart }) {
			return drawn
		}
		guard let near = board.keys.min(by: { outside($0) < outside($1) }),
			outside(near) < KeyboardModel.farthest * KeyboardModel.farthest
		else { return nil }
		let spread = reach(at: time)
		if near.kind != .character || spread == 0 || likely.isEmpty { return near }
		if fromCenter(near) < KeyboardModel.heart * KeyboardModel.heart { return near }
		func chance(_ key: Key) -> Float {
			guard let value = value(key), value.count == 1, value.first!.isLetter else { return KeyboardModel.sign }
			return KeyboardModel.rare + (likely[Casing.lower(value)] ?? 0)
		}
		func score(_ key: Key) -> Float { log(chance(key)) - fromCenter(key) / (2 * spread * spread) }
		return board.keys.filter { $0.kind == .character }.max { score($0) < score($1) }
	}
}
