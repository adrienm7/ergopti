// packages/features/dictionary/src/ios/engine/Stray.swift

/// A touch that wrote no letter while a word was typed: on Shift, Enter, Backspace or another key beside the letters.
/// The word may lack the letter beside that key.
public struct Stray: Sendable {
	/// How far from a letter a touch may fall for it, squared, in key widths.
	static let reach: Float = 1

	/// How many characters of the word stood before the letter that is missing, those erased left out.
	let at: Int
	/// Where the finger fell, in the unit of the keys.
	let x, y: Float
	/// The characters Backspace took away, none for another key.
	let erased: Units

	public init(at: Int, x: Float, y: Float, erased: Units = []) {
		precondition(at >= 0, "a touch before the word: \(at)")
		(self.at, self.x, self.y, self.erased) = (at, x, y, erased)
	}
}
