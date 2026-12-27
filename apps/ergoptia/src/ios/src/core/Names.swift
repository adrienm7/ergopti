// apps/ergoptia/src/ios/src/core/Names.swift

import Foundation

/// The names iOS lends the keyboard, as words it knows: offered from their first letters, never called a mistake,
/// and never learned. They stay in memory while the setting is on, and are written nowhere.
public struct Names: Sendable {
	/// The letters from which a name is offered.
	private static let shortest = 2
	/// A shared address book may hold a whole company.
	private static let most = 20_000

	private struct Name {
		/// Its letters without case or accents.
		let key: String
		let text: String
		/// How many contacts bear it.
		let times: Int
	}

	/// In the order of their keys.
	private let all: [Name]

	/// - Parameter names: Whole names, each of whose words counts; numbers and initials are none.
	public init(_ names: [String] = []) {
		var times: [String: Int] = [:]
		for name in names.prefix(Names.most) {
			for word in name.unicodeScalars.split(whereSeparator: { !$0.isLetterOrDigit && $0 != "'" && $0 != "’" }) {
				let text = String(word).trimmingCharacters(in: .punctuationCharacters)
				if text.count >= Names.shortest, !text.unicodeScalars.contains(where: \.isDigit) { times[text, default: 0] += 1 }
			}
		}
		all = times.map { Name(key: Names.key($0.key), text: $0.key, times: $0.value) }.sorted {
			$0.key != $1.key ? $0.key < $1.key : $0.times != $1.times ? $0.times > $1.times : $0.text < $1.text
		}
	}

	private static func key(_ text: String) -> String {
		text.replacingOccurrences(of: "'", with: "’").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
	}

	/// The names whose key is not before this one, as long as they begin like it.
	private func starting(_ key: String) -> ArraySlice<Name> {
		var low = 0
		var high = all.count
		while low < high {
			let middle = (low + high) / 2
			if all[middle].key < key { low = middle + 1 } else { high = middle }
		}
		return all[low...].prefix { $0.key.hasPrefix(key) }
	}

	/// Every name, those that most contacts bear first among the same letters.
	var texts: [String] { all.map(\.text) }

	/// Whether this is a name, whatever its case and its accents.
	func has(_ word: String) -> Bool {
		let key = Names.key(word)
		return !key.isEmpty && starting(key).first?.key == key
	}

	/// The names that begin like this, those that most contacts bear first, then the shortest.
	func suggest(_ typed: String) -> [String] {
		guard !all.isEmpty, typed.count >= Names.shortest else { return [] }
		return starting(Names.key(typed)).filter { !$0.text.isSame(as: typed) }.sorted {
			if $0.times != $1.times { return $0.times > $1.times }
			return $0.text.count != $1.text.count ? $0.text.count < $1.text.count : $0.text < $1.text
		}.map(\.text)
	}
}
