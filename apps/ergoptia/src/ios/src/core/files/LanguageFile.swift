// apps/ergoptia/src/ios/src/core/files/LanguageFile.swift

import ErgoptiDictionary
import Foundation

/// What a file of the languages holds: the length of each of its parts on a first line, then the parts, all packed. The
/// application unpacks it once, and writes what the keyboard opens at once: iOS gives a keyboard too little memory to do it.
public enum LanguageFile {
	/// Raised when what is made of a file changes: the application then makes it again, without a download.
	public static let version = 1 // system-api: what this application alone makes of a file
	/// The part of the words that the keyboard maps, and the one that draws them; made of the list and of the words in context.
	public static let image = "words"
	public static let tree = "tree"
	private static let words = "words"
	private static let (list, context) = ("list", "context")

	/// The header of a packed file, and the sum and the size after it.
	private static let (head, foot) = (10, 8)
	/// « gzip, deflate, no option », as the generator writes it.
	private static let start: [UInt8] = [0x1F, 0x8B, 8, 0]

	private static func damaged(_ what: String) -> KeyboardDataError { KeyboardDataError("language file: \(what)") }

	/// The parts of a file, by their name.
	static func parts(_ file: Data, _ kind: FilePolicy.Kind, _ checks: FileChecks) throws -> [String: Data] {
		let file = Data(file)
		guard file.count > head + foot, file.starts(with: start) else { throw damaged("not packed as expected") }
		let size = file.suffix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
		guard size <= kind.mostUnpacked else { throw damaged("larger than allowed") }
		let content = try checks.inflated(file[head..<(file.count - foot)])
		guard content.count == size, let line = content.firstIndex(of: UInt8(ascii: "\n")) else { throw damaged("cut short") }
		let lengths = String(decoding: content[..<line], as: UTF8.self).split(separator: " ").map { Int($0) ?? -1 }
		var from = content.index(after: line)
		guard lengths.count == kind.parts.count, lengths.allSatisfy({ $0 >= 0 }), lengths.reduce(from, +) == content.endIndex else {
			throw damaged("its parts are not those expected")
		}
		return Dictionary(uniqueKeysWithValues: zip(kind.parts, lengths).map { name, length in
			defer { from += length }
			return (name, content[from..<(from + length)])
		})
	}

	/// What the keyboard opens of a file, by the name each part has on the phone.
	/// - Parameter charset: The content of charset.txt.
	public static func prepared(_ file: Data, _ name: FileName, _ policy: FilePolicy, _ checks: FileChecks, charset: String) throws -> [String: Data] {
		guard let kind = policy.kind(name.kind) else { throw damaged("of a kind this version does not know") }
		var parts = try parts(file, kind, checks)
		if kind.id == words, let dictionary = parts.removeValue(forKey: list), let context = parts.removeValue(forKey: context) {
			let image = try VocabularyImage.build(dictionary: [UInt8](dictionary), context: [UInt8](context), letters: Letters(charset))
			parts[Self.image] = Data(image)
			parts[tree] = Data(WordTree.build(try Vocabulary(WordFile(image))))
		}
		return parts
	}

	/// The folder of what was made from a file.
	public static func folder(of file: String) -> String { "\(file).\(version)" }

	/// Which file a folder was made from; nil when it is none of these, or when another version made it.
	public static func file(of folder: String) -> String? {
		let end = ".\(version)"
		guard folder.hasSuffix(end) else { return nil }
		let file = String(folder.dropLast(end.count))
		return FileName(file) == nil ? nil : file
	}
}
