// apps/ergoptia/src/ios/src/core/files/FileCatalog.swift

import Foundation

/// What the name of a file says: « words.fr.1.fa3a81aa3cf82729.gz ».
public struct FileName: Equatable, Sendable {
	/// The language of a file that serves them all.
	static let all = "all"
	static let packed = ".gz"
	private static let shape = "([a-z-]+)\\.([a-z0-9-]+)\\.([1-9][0-9]{0,5})\\.([0-9a-f]{16})\\.gz"

	public let kind: String
	public let language: String
	let format: Int

	init(kind: String, language: String, format: Int) { (self.kind, self.language, self.format) = (kind, language, format) }

	/// Nil for a file that is not one of these: nothing else is ever removed.
	init?(_ name: String) {
		guard name.isShaped(FileName.shape) else { return nil }
		let parts = name.split(separator: ".")
		guard let format = Int(parts[2]) else { return nil }
		self.init(kind: String(parts[0]), language: String(parts[1]), format: format)
	}

	/// What the file is for: « words.fr », « layouts.all ».
	public var slot: String { "\(kind).\(language)" }
}

extension String {
	/// Whether a pattern holds the whole of it.
	func isShaped(_ pattern: String) -> Bool { range(of: "\\A(?:\(pattern))\\z", options: .regularExpression) != nil }
}

/// The signed list of the files of the languages, which live apart from the application: what they are, where they lie, and
/// their digests. language-file-catalog.cjs is its reference. The signature is checked before the rest is read, and what this
/// version does not know is stepped over.
public struct FileCatalog: Sendable {
	/// What a catalog is worth. Only the last one changes anything.
	public enum Verdict: String, Sendable {
		case oversized, unsigned, malformed
		case unknownFormat = "unknown_format"
		case older, same, newer
	}

	/// A file of the list.
	public struct Entry: Equatable, Sendable {
		public let name: FileName
		/// What comes next is empty for a file that this version does not read.
		public let file: String
		let release: String
		public let date: String
		let digest: String
		public let bytes: Int
		let unpacked: Int

		public var slot: String { name.slot }
	}

	private struct Head: Decodable {
		let format: Int
	}

	private struct List: Decodable {
		let sequence: Int
		let published: String
		let files: [File]
	}

	private struct File: Decodable {
		let kind: String
		let language: String
		let format: Int
		let date: Loose<String>?
		let release: Loose<String>?
		let file: Loose<String>?
		let bytes: Loose<Int>?
		let unpacked: Loose<Int>?
		let sha256: Loose<String>?
	}

	/// A value that may be of another type in a file to come: that is wrong only for a file this version reads.
	private struct Loose<Value: Decodable>: Decodable {
		let value: Value?

		init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(Value.self) }
	}

	private struct Malformed: Error {}

	/// Enough of a digest to tell two contents apart in the name of a file.
	private static let named = 16
	private static let moment = "20[0-9]{2}-[01][0-9]-[0-3][0-9]T[0-2][0-9]:[0-5][0-9]:[0-5][0-9]Z"
	private static let day = "20[0-9]{2}-[01][0-9]-[0-3][0-9]"
	private static let language = "[a-z]{2,3}(?:-[a-z0-9]{2,8})*"
	private static let number = "[1-9][0-9]{0,9}"
	private static let most = Int(Int32.max)

	let sequence: Int
	let files: [Entry]

	init(sequence: Int, files: [Entry]) { (self.sequence, self.files) = (sequence, files) }

	/// Reads what answered at the address of the catalog.
	/// - Parameter known: The sequence of the catalog already held, 0 without one.
	/// - Returns: The catalog when it is newer.
	public static func open(_ text: Data, policy: FilePolicy, checks: FileChecks, known: Int) -> (verdict: Verdict, catalog: FileCatalog?) {
		if text.count > policy.catalog.mostBytes { return (.oversized, nil) }
		guard let line = text.firstIndex(of: UInt8(ascii: "\n")) else { return (.unsigned, nil) }
		let json = Data(text[text.index(after: line)...])
		let record = [policy.catalog.recordHeader, policy.catalog.file, String(json.count), checks.digest(json)].map { $0 + "\n" }.joined()
		guard let signature = Data(base64Encoded: Data(text[..<line])), signature.count == policy.signatureBytes,
			checks.isSigned(Data(record.utf8), by: signature, key: policy.key)
		else { return (.unsigned, nil) }
		do {
			let format = try JSONDecoder().decode(Head.self, from: json).format
			guard isCount(format, most) else { throw Malformed() }
			if format != policy.catalog.format { return (.unknownFormat, nil) }
			let read = try FileCatalog(json: json, policy: policy)
			if read.sequence <= known { return (read.sequence < known ? .older : .same, nil) }
			return (.newer, read)
		} catch { return (.malformed, nil) }
	}

	private static func isCount(_ value: Int, _ most: Int) -> Bool { value > 0 && value <= most }

	/// Reads the list, once its signature is known to be good.
	init(json: Data, policy: FilePolicy) throws {
		let list = try JSONDecoder().decode(List.self, from: json)
		guard FileCatalog.isCount(list.sequence, FileCatalog.most), list.published.isShaped(FileCatalog.moment) else { throw Malformed() }
		sequence = list.sequence
		files = try list.files.map { try FileCatalog.entry($0, policy) }
		guard Set(files.map { "\($0.slot).\($0.name.format)" }).count == files.count else { throw Malformed() }
	}

	private static func entry(_ file: File, _ policy: FilePolicy) throws -> Entry {
		guard !file.kind.isEmpty, !file.language.isEmpty, isCount(file.format, most) else { throw Malformed() }
		let name = FileName(kind: file.kind, language: file.language, format: file.format)
		guard let kind = policy.kind(name.kind), kind.format == name.format else {
			return Entry(name: name, file: "", release: "", date: "", digest: "", bytes: 0, unpacked: 0)
		}
		guard kind.byLanguage != (name.language == FileName.all), name.language.isShaped(language),
			let digest = file.sha256?.value, digest.isShaped("[0-9a-f]{64}"),
			let path = file.file?.value, path == "\(name.slot).\(name.format).\(digest.prefix(named))\(FileName.packed)",
			let release = file.release?.value, release.hasPrefix(policy.release), String(release.dropFirst(policy.release.count)).isShaped(number),
			let date = file.date?.value, date.isShaped(day),
			let bytes = file.bytes?.value, isCount(bytes, kind.mostUnpacked),
			let unpacked = file.unpacked?.value, isCount(unpacked, kind.mostUnpacked)
		else { throw Malformed() }
		return Entry(name: name, file: path, release: release, date: date, digest: digest, bytes: bytes, unpacked: unpacked)
	}
}

extension FilePolicy {
	/// The address of a file is made here: a list can send no phone to another site.
	public func address(of entry: FileCatalog.Entry) -> String {
		releases.replacingOccurrences(of: "{tag}", with: entry.release).replacingOccurrences(of: "{asset}", with: entry.file)
	}
}
