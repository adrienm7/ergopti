// apps/ergoptia/src/ios/src/core/Trackpad.swift

/// A finger that slides moves the cursor: letter by letter along a line, faster when it hurries, then line by line
/// (Trackpad.java). Lengths are in points, times in ms.
public struct Trackpad {
	/// What a slide asks for, below 0 to the left or up.
	public enum Step: Equatable {
		case letters(Int)
		case lines(Int)
	}

	private static let (letter, first) = (Double(Tuning.Keyboard.letterDp), Double(Tuning.Keyboard.firstDp))
	private static let line = Double(Tuning.Keyboard.lineDp)
	private static let (calm, hurried) = (Tuning.Keyboard.calmSpeed, Tuning.Keyboard.hurriedSpeed)

	private var x, y: Double
	private var since: Int
	/// Whether it also changes of line and follows the speed of the finger.
	private let isFar: Bool
	/// Whether it moved the cursor: the finger is no tap any more.
	public private(set) var hasMoved = false

	public init(x: Double, y: Double, time: Int, isFar: Bool) { (self.x, self.y, since, self.isFar) = (x, y, time, isFar) }

	/// The finger is here now.
	/// - Returns: Nil while it did not go far enough.
	public mutating func slide(x: Double, y: Double, time: Int) -> Step? {
		let along = x - self.x
		let letters = hasMoved || abs(along) > Trackpad.first ? Int(along / Trackpad.letter) : 0
		let lines = letters == 0 && isFar ? Int((y - self.y) / Trackpad.line) : 0
		if letters == 0, lines == 0 { return nil }
		defer { (hasMoved, since) = (true, time) }
		// What the finger drifts on one side is forgotten as soon as it goes on along the other.
		if lines != 0 {
			(self.x, self.y) = (x, self.y + Double(lines) * Trackpad.line)
			return .lines(lines)
		}
		(self.x, self.y) = (self.x + Double(letters) * Trackpad.letter, y)
		return .letters(isFar ? letters * Trackpad.times(Double(abs(letters)) * Trackpad.letter, in: time - since) : letters)
	}

	/// How many letters one step is worth, for a finger that went so far in so many milliseconds.
	private static func times(_ far: Double, in time: Int) -> Int {
		time <= 0 ? 1 : min(Tuning.Keyboard.mostLetters, 1 + Int(max(0, far / Double(time) - calm) / hurried))
	}
}
