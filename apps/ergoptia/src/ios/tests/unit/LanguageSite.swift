// apps/ergoptia/src/ios/tests/unit/LanguageSite.swift

import Foundation

@testable import KeyboardCore

/// A site that holds what a test publishes, and signs it: who may sign is held by the shared cases.
final class LanguageSite: FileSite, FileChecks, @unchecked Sendable {
	private let checks = TestChecks()
	private let lock = NSLock()
	private var _files: [String: Data] = [:]
	private var _trouble: FileTrouble?
	private var _network = (isSaving: false, isMetered: false)
	private var _asked: [String] = []
	private var _meanwhile: (@Sendable (String) async -> Void)?
	/// Whether what is said of a transfer has the time to arrive before its end.
	private let isSlow: Bool
	private(set) var catalog = Data()
	private var entries: [[String: Any]] = []

	init(isSlow: Bool = false) { self.isSlow = isSlow }

	private func held<Value>(_ body: () -> Value) -> Value {
		lock.lock()
		defer { lock.unlock() }
		return body()
	}

	var trouble: FileTrouble? { get { held { _trouble } } set { held { _trouble = newValue } } }
	var there: (isSaving: Bool, isMetered: Bool) { get { held { _network } } set { held { _network = newValue } } }
	/// What was asked since the last time, the end of each address.
	var asked: [String] { held { defer { _asked = [] }; return _asked } }
	/// What happens while something is on its way.
	var meanwhile: (@Sendable (String) async -> Void)? { get { held { _meanwhile } } set { held { _meanwhile = newValue } } }

	func change(_ name: String, _ data: Data?) { held { _files[name] = data } }
	func file(_ name: String) -> Data? { held { _files[name] } }

	func read(_ address: String, most: Int, progress: @escaping @Sendable (Int) -> Void) async throws -> Data {
		let name = String(address.split(separator: "/").last ?? "")
		let (found, trouble) = held { () -> (Data?, FileTrouble?) in
			_asked.append(name)
			return (_files[name], _trouble)
		}
		await meanwhile?(name)
		if let trouble { throw trouble }
		guard let found else { throw FileTrouble.missing }
		progress(found.count / 2)
		// Told twice, as a network may.
		progress(found.count / 2)
		if isSlow { try await Task.sleep(nanoseconds: 50_000_000) }
		return found
	}

	func network() async -> (isSaving: Bool, isMetered: Bool) { there }

	func digest(_ bytes: Data) -> String { checks.digest(bytes) }
	func isSigned(_ record: Data, by signature: Data, key: String) -> Bool { signature.allSatisfy { $0 == 1 } }
	func inflated(_ stream: Data) throws -> Data { try checks.inflated(stream) }

	/// A packed file of these parts: what a deflate stream says without shortening it.
	static func packed(_ parts: [String]) -> Data {
		let content = Data(parts.map { String($0.utf8.count) }.joined(separator: " ").utf8) + [10] + Data(parts.joined().utf8)
		func small(_ number: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(truncatingIfNeeded: number >> (8 * $0)) }) }
		let block = Data([1]) + small(content.count, 2) + small(~content.count, 2) + content
		return Data([0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 3]) + block + small(0, 4) + small(content.count, 4)
	}

	/// A language of four words, the way the dictionaries are written.
	static func words(_ language: String, _ likely: String, refused: String = "darn\n") -> [String] {
		[
			"# words\n@format 1\n@language \(language)\n@frequent\n70\tworld\n@lexicon\nwo\tworlds\n@accents\n@completions\n@end\n",
			"# context\n@format 2\n@language \(language)\n@words\n75:hello \(likely)\n@pairs\nhello\t80:1\n@triples\n@classes\n000000\n@grammar\n00000000\n@end\n",
			refused
		]
	}

	/// Publishes files in the place of those of the same needs.
	@discardableResult
	func publish(
		_ sequence: Int, format: Int = 1, _ files: [(slot: String, day: String, parts: [String])], formatOfFiles: Int = 1
	) throws -> [String] {
		var names: [String] = []
		for file in files {
			let packed = LanguageSite.packed(file.parts)
			let digest = checks.digest(packed)
			let slot = file.slot.split(separator: ".").map(String.init)
			let name = "\(file.slot).\(formatOfFiles).\(digest.prefix(16)).gz"
			entries.removeAll { ($0["kind"] as? String, $0["language"] as? String) == (slot[0], slot[1]) }
			entries.append([
				"kind": slot[0], "language": slot[1], "format": formatOfFiles, "date": file.day, "release": "language-files-\(sequence)", "file": name,
				"bytes": packed.count, "unpacked": packed.count - 23, "sha256": digest, "content": digest
			])
			change(name, packed)
			names.append(name)
		}
		let list: [String: Any] = ["format": format, "sequence": sequence, "published": "2026-12-29T20:00:00Z", "files": entries]
		catalog = Data(Data(repeating: 1, count: 64).base64EncodedString().utf8) + [10] + (try JSONSerialization.data(withJSONObject: list))
		change("language-files.txt", catalog)
		return names
	}
}

/// The changes a page would have seen.
final class LanguagePages: @unchecked Sendable {
	private let lock = NSLock()
	private var seen: [LanguageFiles.Said] = []

	func add(_ said: LanguageFiles.Said) {
		lock.lock()
		seen.append(said)
		lock.unlock()
	}

	var all: [LanguageFiles.Said] {
		lock.lock()
		defer { lock.unlock() }
		return seen
	}
	var last: LanguageFiles.Said { all.last ?? .init() }
}
