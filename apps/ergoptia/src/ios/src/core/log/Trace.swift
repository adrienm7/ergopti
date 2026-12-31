// apps/ergoptia/src/ios/src/core/log/Trace.swift

import Foundation

/// The detailed logs, while the user asks for them: each touch with its place, what it wrote, what was offered, corrected and
/// taken back. A private field leaves nothing, and what the user did not type is only counted. The main thread alone calls it.
public final class Trace {
	/// What wrote a text.
	enum By: String {
		case key, bar, correction, hotstring, slide, undo, other

		/// Whether the text itself may be kept: what a hotstring or a copy writes is only counted.
		var tells: Bool { self != .hotstring && self != .other }
	}

	/// What a finger did.
	public enum Did: String, Sendable {
		case key, hold, slide, drawn, palm, none
	}

	/// One finger, from its landing to its lifting.
	public final class Touch {
		let number: Int
		/// On the clock of the touches, in milliseconds.
		let landed: Int
		var up = 0
		/// How late the keyboard heard of the landing, in milliseconds.
		var late = 0
		var board = 0
		var key = ""
		var level = 0
		public var did = Did.none
		/// What its key took to write, then to offer words, in nanoseconds.
		var (text, offers) = (0, 0)
		/// Each place where it was: the milliseconds since it landed, x, y, the pressure and the size.
		private(set) var path: [[Double]] = []
		/// The keys it may have meant, each with the logarithm of its chance.
		var chances: [(key: String, chance: Double)] = []

		init(_ number: Int, landed: Int) { (self.number, self.landed) = (number, landed) }

		/// - Parameter seconds: On the clock of the touches.
		public func went(_ seconds: Double, x: Double, y: Double, pressure: Double, size: Double) {
			path.append([Double(Trace.milliseconds(seconds) - landed), x, y, pressure, size])
		}

		var line: LogLine {
			var line = LogLine("touch")
			for (name, value) in [("n", number), ("ms", landed), ("up", up), ("late", late), ("board", board)] { line.add(name, value) }
			line.add("key", key)
			line.add("level", level)
			line.add("did", did.rawValue)
			if text > 0 { line.add("us", [.whole(text / 1000), .whole(offers / 1000)]) }
			line.add("path", shown.map { point in .list(zip(point, [0, 1, 1, 3, 3]).map { .measure($0, decimals: $1) }) })
			if !chances.isEmpty { line.add("near", near) }
			return line
		}

		/// The first point, the last, and others evenly between them when there are too many.
		private var shown: [[Double]] {
			let most = Tuning.Logs.path
			return path.count <= most ? path : (0..<most).map { path[$0 * (path.count - 1) / (most - 1)] }
		}

		/// The likeliest keys, each with its share of all the chances.
		private var near: [LogLine.Item] {
			let sorted = chances.sorted { $0.chance > $1.chance }
			let most = sorted[0].chance
			let all = sorted.reduce(0) { $0 + exp($1.chance - most) }
			return sorted.prefix(Tuning.Logs.near).map { .list([.text($0.key), .measure(exp($0.chance - most) / all, decimals: 3)]) }
		}
	}

	private let add: (LogLine) -> Void
	private let clock: () -> Double
	/// What tells one count of the touches from the next, which begins at one again.
	private let run: Int
	/// Whether what is typed in this field may be kept, and whether the keys write in a page of ours meanwhile.
	private var isOpen = false
	public var isAside = false
	private var (touches, boards) = (0, 0)
	private var board = ""
	private var boardAt = 0
	private var offered = ""
	private var words = WordIds()
	/// The touch whose key does its work now.
	private var acting: Touch?
	private var began = 0.0

	/// - Parameters:
	///   - clock: That of the touches, in seconds.
	///   - add: Takes each line.
	public init(clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }, add: @escaping (LogLine) -> Void) {
		(self.clock, self.add) = (clock, add)
		run = Trace.milliseconds(clock())
	}

	private static func milliseconds(_ seconds: Double) -> Int { Int((seconds * 1000).rounded()) }

	private var isKept: Bool { isOpen && !isAside }

	/// A line that says when something happened.
	private func moment(_ kind: String) -> LogLine {
		var line = LogLine(kind)
		line.add("ms", Trace.milliseconds(clock()))
		return line
	}

	// ======= The field =======

	/// Whether a text may be kept in this field: not in one of a password, of an address, of digits, nor a private one.
	static func takes(learns: Bool, isSecret: Bool, isPlain: Bool, isNumbers: Bool, isOurs: Bool) -> Bool {
		learns && isPlain && !isSecret && !isNumbers && !isOurs
	}

	/// Another field begins. A line ties the clock of the touches to the calendar.
	public func start(_ field: FieldKind, _ manners: FieldManners, isSecret: Bool, now: Date = Date()) {
		var isNumbers = false
		if case .numbers = field { isNumbers = true }
		isOpen = Trace.takes(learns: true, isSecret: isSecret, isPlain: field == .text && !manners.isCode, isNumbers: isNumbers, isOurs: field == .search)
		(acting, offered) = (nil, "")
		words.forget()
		guard isKept else { return }
		var line = moment("session")
		line.add("at", LogFiles.stamp(now))
		line.add("run", run)
		line.add("field", manners.isSearch ? "search" : "text")
		line.add("enter", manners.enter.rawValue)
		add(line)
	}

	/// The field is left: nothing is kept until another one is known.
	public func leave() { (isOpen, acting) = (false, nil) }

	// ======= What happens there =======

	/// Begins to follow a finger; nil in a field that keeps nothing.
	/// - Parameter seconds: When it landed, on the clock of the touches.
	public func lands(_ seconds: Double, on key: Key, level: Int, board: Int, chances: [(key: String, chance: Double)]) -> Touch? {
		guard isKept else { return nil }
		touches += 1
		let touch = Touch(touches, landed: Trace.milliseconds(seconds))
		touch.late = Trace.milliseconds(clock()) - touch.landed
		(touch.key, touch.level, touch.board, touch.chances) = (key.traced, level, board, chances)
		return touch
	}

	/// The keys as they stand: said when they change, and now and then, since the oldest files go.
	/// - Parameters:
	///   - id: The layout, the mode and the hand.
	///   - frame: The width and the height of the view, where its keys begin, and the width and the height of one.
	///   - keys: Each with the sign it writes.
	/// - Returns: Its number, 0 where nothing is kept.
	public func board(_ id: String, frame: [Double], keys: () -> [(key: Key, sign: String)]) -> Int {
		guard isKept else { return 0 }
		let (now, ms) = ("\(id) \(frame)", Trace.milliseconds(clock()))
		if now == board, ms - boardAt < Tuning.Logs.boardMs { return boards }
		(board, boardAt, boards) = (now, ms, boards + 1)
		add(Trace.board(boards, id, frame: frame, keys: keys().map { ($0.key.traced, $0.sign, [$0.key.x, $0.key.y, $0.key.width, $0.key.height].map(Double.init)) }))
		return boards
	}

	static func board(_ number: Int, _ id: String, frame: [Double], keys: [(key: String, sign: String, place: [Double])]) -> LogLine {
		var line = LogLine("board")
		line.add("board", number)
		line.add("id", id)
		line.add("frame", frame.map { .measure($0, decimals: 1) })
		line.add("keys", keys.map { .list([.text($0.key), .text($0.sign)] + $0.place.map { .measure($0, decimals: 3) }) })
		return line
	}

	/// Does the work of a key: what is written meanwhile is its own.
	public func acts(_ touch: Touch?, _ work: () -> Void) {
		guard let touch else { return work() }
		(acting, began) = (touch, clock())
		work()
		touch.text = Int((clock() - began) * 1_000_000_000) - touch.offers
		acting = nil
	}

	/// Finds the words of the bar, whose time is told apart from that of the key.
	public func offers(_ find: () -> [Tip]) -> [Tip] {
		let from = clock()
		let tips = find()
		acting?.offers += Int((clock() - from) * 1_000_000_000)
		guard isKept else { return tips }
		let told = tips.compactMap { tip in tip.traced.map { ($0, tip.label) } }
		let now = told.map { "\($0.0)\($0.1)\n" }.joined()
		if now == offered { return tips }
		offered = now
		var line = moment("offer")
		Trace.offer(&line, told.map { ($0.0, $0.1, nil) })
		add(line)
		return tips
	}

	static func offer(_ line: inout LogLine, _ tips: [(kind: String, text: String, score: Int?)]) {
		line.add("tips", tips.map { .list([.text($0.kind), .text($0.text)] + ($0.score.map { [.whole($0)] } ?? [])) })
	}

	/// The finger left the screen.
	public func lifts(_ touch: Touch, _ seconds: Double) {
		touch.up = Trace.milliseconds(seconds) - touch.landed
		if isKept { add(touch.line) }
	}

	/// A text written before the cursor, in the place of so many characters.
	func writes(_ by: By, gone: Int, _ text: String) {
		guard isKept, gone > 0 || !text.isEmpty else { return }
		var line = moment("write")
		if let acting { line.add("touch", acting.number) }
		if by.tells { tell(words.write(gone, text), &line) } else { words.forget() }
		Trace.write(&line, by, gone: gone, text)
		add(line)
	}

	static func write(_ line: inout LogLine, _ by: By, gone: Int, _ text: String) {
		line.add("by", by.rawValue)
		line.add("gone", gone)
		if by.tells { line.add("text", text) } else { line.add("length", text.unicodeScalars.count) }
	}

	/// A word the keyboard changed.
	func mends(_ typed: String, _ good: String) { judged("mend", typed, good) }

	/// A change the user took back.
	func refuses(_ typed: String, _ good: String) { judged("refuse", typed, good) }

	private func judged(_ kind: String, _ typed: String, _ good: String) {
		guard isKept else { return }
		var line = moment(kind)
		line.add("typed", typed)
		line.add("good", good)
		add(line)
	}

	/// One character erased.
	func erases() {
		guard isKept else { return }
		var line = moment("erase")
		tell(words.erase(), &line)
		add(line)
	}

	/// The word it belongs to, when it is known.
	private func tell(_ word: Int, _ line: inout LogLine) { if word > 0 { line.add("word", word) } }

	// ======= What it costs =======

	private var drawings: [Double] = []
	private var slow = 0

	/// Draws the keys, and counts how long it took.
	/// - Parameter turn: How long the screen gives to one picture, in seconds.
	public func draws(turn: Double, _ work: () -> Void) {
		let from = clock()
		work()
		let took = clock() - from
		drawings.append(took)
		if took > turn { slow += 1 }
	}

	/// The keys leave the screen: says what they cost since they came.
	/// - Parameter kilobytes: What the process holds in memory; nil when iOS does not say.
	public func hides(_ kilobytes: Int?) {
		leave()
		if !drawings.isEmpty {
			var line = moment("frames")
			let microseconds = drawings.map { Int($0 * 1_000_000) }
			line.add("n", microseconds.count)
			line.add("slow", slow)
			line.add("mean", microseconds.reduce(0, +) / microseconds.count)
			line.add("worst", microseconds.max()!)
			add(line)
			(drawings, slow) = ([], 0)
		}
		guard let kilobytes else { return }
		var line = moment("memory")
		line.add("native", kilobytes)
		add(line)
	}
}

extension LogLine {
	/// A step of the opening of the keyboard.
	/// - Parameters:
	///   - from: The seconds since the first one began.
	///   - took: In seconds.
	public static func phase(_ name: String, from: Double, took: Double) -> LogLine {
		var line = LogLine("phase")
		line.add("name", name)
		line.add("from", Int(from * 1_000_000))
		line.add("us", Int(took * 1_000_000))
		return line
	}
}

extension Key {
	/// How the logs call it.
	var traced: String { code ?? kind.rawValue }
}

extension Tip {
	/// How the logs call what it offers; nil for what is not told: a name, a copy, an address or what is no text.
	fileprivate var traced: String? {
		switch kind {
		case .word, .drawn, .instead: return "word"
		case .correction: return "correction"
		case .keep: return "typed"
		case .emoji: return "emoji"
		case .hotstring, .name, .address, .sum, .copied, .saved, .lesson, .changed, .pad, .signals: return nil
		}
	}
}
