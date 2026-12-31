// apps/ergoptia/src/ios/src/core/OwnFile.swift

import ErgoptiHotstrings

extension Exchange {
	/// The keys and characters between braces in a text of a computer.
	static let outputs = Outputs(
		keys: Dictionary(uniqueKeysWithValues: zip(Tuning.Exchange.keyNames, Tuning.Exchange.keyTexts)),
		mostTimes: Tuning.Exchange.mostTimes, codeDigits: Tuning.Exchange.codeDigits)

	/// The file of a computer, as its bytes.
	/// - Throws: `PersonalFile.Damaged` when it is not whole.
	public init(file: some Collection<UInt8>) throws {
		try self.init(
			String(decoding: file, as: UTF8.self), usual: Tuning.Exchange.usualPriority, most: Tuning.Exchange.mostPriority,
			outputs: Exchange.outputs)
	}

	/// The file a phone gives to a computer.
	public static func file(_ entries: [Entry]) -> String { write(entries, header: Tuning.Exchange.header) }
}

extension Exchange.Left {
	/// What it is and why it stays on the computer, for the user.
	public var said: String {
		let text: String
		switch why {
		case .action: text = Texts.Own.leftAction
		case .key: text = Texts.Own.leftKey
		case .template: text = Texts.Own.leftTemplate
		case .off: text = Texts.Own.leftOff
		case .empty: text = Texts.Own.leftEmpty
		case .twice: text = Texts.Own.leftTwice
		case .line: text = Texts.Own.leftLine
		}
		return text.with("name", name)
	}
}
