// apps/ergoptia/src/ios/src/core/AddedHotstrings.swift

import ErgoptiHotstrings

/// The hotstrings added over the keys. Without full access iOS lets the keyboard write in its own folder alone: they are
/// written from there at once, and wait for the app, which takes them among its own when it can see them.
public struct AddedHotstrings: Codable, Equatable, Sendable {
	private struct Addition: Codable, Equatable, Sendable {
		let entry: Exchange.Entry
		/// The abbreviations it takes the place of.
		let replaced: [String]
		/// When it was added, in seconds since a fixed day; two of them never share it.
		let at: Double
	}

	private var all: [Addition] = []

	public init() {}

	public var isEmpty: Bool { all.isEmpty }
	/// When the last one was added.
	var last: Double? { all.last?.at }

	public mutating func add(_ entry: Exchange.Entry, inPlaceOf replaced: [Exchange.Entry], now: Double) {
		all.append(Addition(entry: entry, replaced: replaced.map(\.trigger), at: max(now, last.map(\.nextUp) ?? now)))
	}

	/// Those the app has not taken yet.
	func since(_ taken: Double?) -> AddedHotstrings {
		var left = self
		if let taken { left.all.removeAll { $0.at <= taken } }
		return left
	}

	/// The hotstrings of the app with these.
	func added(to own: [Exchange.Entry]) -> [Exchange.Entry] {
		all.reduce(into: own) { own, one in
			own.removeAll { $0.trigger.isSame(as: one.entry.trigger) || one.replaced.contains($0.trigger) }
			own.append(one.entry)
		}
	}
}

extension Settings {
	/// Those the app has not taken among its own yet.
	public func left(of added: AddedHotstrings) -> AddedHotstrings { added.since(saved.addedTaken) }

	/// Writes with those added over the keys too, for the keyboard.
	public mutating func follow(_ added: AddedHotstrings) { hotstrings = left(of: added).added(to: hotstrings) }

	/// Takes them for good, for the app: from then on, one that the user removes stays removed.
	/// - Returns: Whether there was one to take.
	public mutating func take(_ added: AddedHotstrings) -> Bool {
		guard let last = left(of: added).last else { return false }
		follow(added)
		saved.addedTaken = last
		return true
	}
}
