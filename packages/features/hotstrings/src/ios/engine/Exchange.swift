// packages/features/hotstrings/src/ios/engine/Exchange.swift

/// What a phone takes from the personal hotstrings of a computer, and gives back to it.
public struct Exchange: Sendable {
	/// How a hotstring is recognized: the same numbers as in the files of the shipped ones.
	public enum Flag {
		public static let (word, immediate, asWritten, sameCase, final) = (1, 2, 4, 8, 16)
	}

	private static let magic = "★"

	/// A hotstring a phone can write.
	public struct Entry: Hashable, Codable, Sendable {
		public let trigger, output: String
		public let flags: Int

		/// What tells it from another: « é » in one sign is not « é » in two, which Swift holds equal.
		var key: [UInt8] { Array(trigger.utf8) }

		/// - Parameter flags: How it goes; when nothing says it, a word, which does not wait for its end when it closes with
		///   the magic key.
		public init(trigger: String, output: String, flags: Int? = nil) {
			self.trigger = trigger
			self.output = output
			self.flags = flags ?? (trigger.hasSuffix(Exchange.magic) ? Flag.word | Flag.immediate : Flag.word)
		}

		/// One kept before the phone knew how it goes says nothing of it.
		public init(from decoder: Decoder) throws {
			let kept = try decoder.container(keyedBy: CodingKeys.self)
			self.init(
				trigger: try kept.decode(String.self, forKey: .trigger), output: try kept.decode(String.self, forKey: .output),
				flags: try kept.decodeIfPresent(Int.self, forKey: .flags))
		}

		public var isFinal: Bool { flags & Flag.final != 0 }

		/// The same once the user changed it; one that is not renamed keeps how it goes. The spaces around what was given go,
		/// unless they were there before.
		/// - Returns: Nil when a text is missing.
		public func changed(trigger givenTrigger: String, output givenOutput: String, isFinal: Bool) -> Entry? {
			let trigger = givenTrigger == self.trigger ? givenTrigger : Scalars(givenTrigger).trimmed.text
			let output = givenOutput == self.output ? givenOutput : Scalars(givenOutput).trimmed.text
			if trigger.isEmpty || output.isEmpty { return nil }
			let isRenamed = Array(trigger.utf8) != key
			let way = isRenamed
				? flags & (Flag.asWritten | Flag.sameCase) | Entry(trigger: trigger, output: output).flags : flags
			return Entry(trigger: trigger, output: output, flags: isFinal ? way | Flag.final : way & ~Flag.final)
		}
	}

	/// Why a phone leaves something of the file.
	public enum Why: String, CaseIterable, Sendable {
		/// It runs an action of the computer, or one of its workflows.
		case action
		/// It presses a key that writes nothing.
		case key
		/// Its text is worked out when it is written, or chosen among several.
		case template
		/// It is turned off on the computer.
		case off
		/// Its text is empty.
		case empty
		/// Another one of the file has the same abbreviation, and wins.
		case twice
		/// The line says nothing readable.
		case line
	}

	/// What a phone leaves, named to the user: an abbreviation, or the number of a line.
	public struct Left: Equatable, Sendable {
		public let name: String
		public let why: Why
	}

	public private(set) var entries: [Entry] = []
	public private(set) var left: [Left] = []

	/// Reads the file of a computer whole.
	/// - Parameters:
	///   - usual: The priority of a hotstring that says none.
	///   - most: The highest priority.
	/// - Throws: `PersonalFile.Damaged` when the file is not whole: nothing may change.
	public init(_ text: String, usual: Int, most: Int, outputs: Outputs) throws {
		let file = try PersonalFile(text, usual: usual, most: most)
		var kept: [(row: PersonalFile.Row, output: String)] = []
		/// Where each abbreviation stands; compared by its bytes, as « é » in one sign is not « é » in two.
		var places: [[UInt8]: Int] = [:]
		for row in file.rows {
			let output = outputs.typed(row.output)
			if let why = Exchange.why(row, output) {
				left.append(Left(name: row.trigger, why: why))
			} else if let output, let place = places[Array(row.trigger.utf8)] {
				// At equal priorities the first one wins, as when it is typed on the computer.
				if row.priority > kept[place].row.priority { kept[place] = (row, output) }
				left.append(Left(name: row.trigger, why: .twice))
			} else if let output {
				places[Array(row.trigger.utf8)] = kept.count
				kept.append((row, output))
			}
		}
		entries = kept.map { Entry(trigger: $0.row.trigger, output: $0.output, flags: Exchange.flags($0.row)) }
		left += file.unreadable.map { Left(name: String($0), why: .line) }
	}

	private static func why(_ row: PersonalFile.Row, _ output: String?) -> Why? {
		if row.values["enabled"] == .flag(false) { return .off }
		if row.values["action"] != nil { return .action }
		if row.values["alternatives"] != nil || row.values["pick"] != nil { return .template }
		// Without a brace, a template is the text itself.
		if row.is("template"), row.output.contains(where: { $0 == "{" || $0 == "}" }) { return .template }
		if row.output.isEmpty || row.trigger.isEmpty { return .empty }
		return output == nil ? .key : nil
	}

	private static func flags(_ row: PersonalFile.Row) -> Int {
		(row.is("is_word") ? Flag.word : 0) | (row.is("auto_expand") ? Flag.immediate : 0)
			| (row.is("is_case_sensitive_strict") ? Flag.sameCase : row.is("is_case_sensitive") ? Flag.asWritten : 0)
			| (row.is("final_result") ? Flag.final : 0)
	}

	/// Writes a file the computers read.
	/// - Parameter header: What opens the file: the section the computer puts them in.
	public static func write(_ entries: [Entry], header: String) -> String {
		var file = header
		for entry in entries {
			let flags = [
				("is_word", Flag.word), ("auto_expand", Flag.immediate), ("is_case_sensitive", Flag.asWritten | Flag.sameCase),
				("final_result", Flag.final), ("is_case_sensitive_strict", Flag.sameCase),
			].map { ", \($0) = \(entry.flags & $1 != 0)" }.joined()
			file += "\(quoted(entry.trigger)) = { output = \(quoted(Outputs.written(entry.output)))\(flags) }\n"
		}
		return file
	}

	private static func quoted(_ text: String) -> String {
		var quoted = "\""
		for c in text.unicodeScalars {
			switch c {
			case "\"", "\\": quoted += "\\\(c)"
			case "\n": quoted += "\\n"
			case "\t": quoted += "\\t"
			case _ where c < " " || c == "\u{7F}":
				let digits = String(c.value, radix: 16, uppercase: true)
				quoted += "\\u" + String(repeating: "0", count: 4 - digits.count) + digits
			default: quoted.unicodeScalars.append(c)
			}
		}
		return quoted + "\""
	}
}
