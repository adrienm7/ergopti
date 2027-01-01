// apps/ergoptia/src/ios/src/core/Handwriting.swift

import ErgoptiDictionary
import ErgoptiHandwriting
import Foundation

public typealias Ink = ErgoptiHandwriting.Ink
public typealias InkGesture = ErgoptiHandwriting.Gesture
public typealias InkWord = ErgoptiHandwriting.Reader.Word

/// The words of a language as the reader of ink walks them, with what may be elided before each.
struct InkTree: Tree, Sendable {
	let words: WordTree
	private let elided: WordTree?

	init(_ words: WordTree) { (self.words, elided) = (words, nil) }

	/// - Parameter elisions: What loses its vowel before a word of this tree: « c », « qu ».
	init(_ words: WordTree, after elisions: [String]) throws {
		self.words = words
		// What follows may be the best word there is.
		let promise = words.best[0]
		elided = elisions.isEmpty || promise == 0 ? nil
			: try WordTree(elisions.map { Units($0.utf16) + [Letters.apostrophe] }, score: promise)
	}

	func children(_ node: Int) -> Int { Int(words.children[node]) }
	func letter(_ node: Int) -> UInt16 { words.letters[node] }
	func score(_ node: Int) -> Int { Int(words.scores[node]) }
	func best(_ node: Int) -> Int { Int(words.best[node]) }
	var heads: (any Tree)? { elided.map { InkTree($0) } }
}

/// What a word written by hand may be: in small letters, as it was written, what tells it costs, and how many letters of it are
/// elided.
struct InkReading {
	let word: String
	let text: String
	let cost: Float
	let elided: Int

	/// The readings of a word, each once whatever its capitals: the first ones are the likeliest.
	static func all(_ readings: [Reader.Reading]) -> [InkReading] {
		var seen = Set<String>()
		return readings.compactMap { reading in
			let word = Casing.lower(reading.text)
			return seen.insert(word).inserted ? InkReading(word: word, text: reading.text, cost: reading.cost, elided: reading.elided) : nil
		}
	}
}

/// The words that the ink of a moment may be: those of the languages, and those of the user then.
public struct InkWords: Sendable {
	let trees: [InkTree]
}

/// Reads the ink of the writing area. One queue alone asks it: it takes no part in the drawing of the pen.
public final class InkReader {
	/// How many readings of a word are looked for: the text before chooses among them.
	private static let most = Tuning.Handwriting.readings
	/// The least height of a small letter, in points: what is smaller is a dot or a comma.
	private static let least = Tuning.Handwriting.least
	private let reader: Reader

	/// - Parameter model: handwriting.bin.
	public init(_ model: Data) throws { reader = try Reader(model: [UInt8](model)) }

	public func read(_ ink: Ink, _ words: InkWords) -> [InkWord] {
		reader.read(ink, least: Double(InkReader.least), most: InkReader.most, in: words.trees)
	}
}

/// What is written on the area and not read yet. A palm writes nothing, and once a pen wrote, no finger does.
public struct InkSheet: Sendable {
	/// Points nearer than this to the one before tell nothing, in points.
	private static let near = Float(Tuning.Handwriting.near)
	public private(set) var strokes: [Ink.Stroke] = []
	/// Whether the last stroke goes on.
	public private(set) var isWriting = false
	private var hasPen = false

	public init() {}

	public var isWet: Bool { !strokes.isEmpty }

	/// Something touches the area.
	/// - Returns: Whether it writes. The hand rests there before the pen, which then takes its place.
	public mutating func begin(isPen: Bool, _ point: Ink.Point) -> Bool {
		if isPen, isWriting, strokes.last?.pen == false { lose() }
		if isWriting || (hasPen && !isPen) { return false }
		hasPen = hasPen || isPen
		isWriting = true
		strokes.append(Ink.Stroke(pen: isPen, first: point))
		return true
	}

	public mutating func go(_ point: Ink.Point) {
		guard isWriting, let last = strokes.last?.points.last else { return }
		let (x, y) = (point.x - last.x, point.y - last.y)
		if (x * x + y * y).squareRoot() >= InkSheet.near { strokes[strokes.count - 1].add(point) }
	}

	/// It was a palm, or iOS took the touch back.
	public mutating func lose() {
		if isWriting { strokes.removeLast() }
		isWriting = false
	}

	/// The stroke is over.
	/// - Parameters:
	///   - width: The width of the area.
	///   - height: Its height.
	/// - Returns: What it orders when it stands alone, after which the area is white again. Over other ink, it takes away what
	///   it strikes out.
	public mutating func end(width: Double, height: Double) -> InkGesture {
		guard isWriting, let last = strokes.last else { return .none }
		isWriting = false
		let gesture = InkGesture(last, width: width, height: height)
		if strokes.count == 1 {
			if gesture != .none { dry() }
			return gesture
		}
		if gesture == .erase {
			let over = InkSheet.box(last)
			let boxes = strokes.dropLast().map(InkSheet.box)
			// The accents and the dots over what it crosses go too.
			let isUnder = boxes.map { over.x.contains(($0.x.lowerBound + $0.x.upperBound) / 2) }
			// It crosses nothing: it is writing.
			if zip(boxes, isUnder).contains(where: { $1 && $0.y.overlaps(over.y) }) {
				strokes = zip(strokes, isUnder).filter { !$1 }.map(\.0)
			}
		}
		return .none
	}

	private static func box(_ stroke: Ink.Stroke) -> (x: ClosedRange<Float>, y: ClosedRange<Float>) {
		let (xs, ys) = (stroke.points.map(\.x), stroke.points.map(\.y))
		return (xs.min()!...xs.max()!, ys.min()!...ys.max()!)
	}

	/// Gives what is written, and leaves the area white.
	public mutating func take() -> Ink {
		defer { dry() }
		return Ink(strokes: strokes)
	}

	public mutating func dry() { (strokes, isWriting) = ([], false) }
}

/// What is written goes to the field it was written for, in order; what is asked meanwhile comes after it.
public final class InkTurns {
	/// Changes with the field.
	private var field = 0
	/// Each ink that is being read: its field, and what was asked after it and before the next one.
	private var reading: [(field: Int, then: [() -> Void])] = []

	public init() {}

	/// Another field, or none.
	public func leave() { field += 1 }

	/// An ink went to the reader.
	public func send() { reading.append((field, [])) }

	/// Does this once what was written before it is read: at once when nothing is.
	public func after(_ act: @escaping () -> Void) {
		if reading.isEmpty { act() } else { reading[reading.count - 1].then.append(act) }
	}

	/// The first of these inks was read.
	/// - Parameter write: Writes it; left out when its field is gone.
	public func come(_ write: () -> Void) {
		let turn = reading.removeFirst()
		guard turn.field == field else { return }
		write()
		for act in turn.then { act() }
	}
}
