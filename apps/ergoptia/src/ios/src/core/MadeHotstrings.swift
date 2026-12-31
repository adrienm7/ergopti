// apps/ergoptia/src/ios/src/core/MadeHotstrings.swift

import Foundation

/// The hotstrings made over the keys. iOS lets a keyboard without full access write nowhere but in its own folder: they
/// stay there until the app, which reads them only with full access, takes them among those of the settings.
public struct MadeHotstrings: Codable, Equatable, Sendable {
	private struct One: Codable, Equatable, Sendable {
		let own: Settings.Own
		let date: Date
	}

	private var all: [One] = []

	public init() {}

	public var owns: [Settings.Own] { all.map(\.own) }
	/// When the last one was made; nil without any.
	var last: Date? { all.map(\.date).max() }

	/// Keeps one; that of the same abbreviation gives its place.
	public mutating func add(_ own: Settings.Own, at date: Date) {
		remove(own.trigger)
		all.append(One(own: own, date: date))
	}

	public mutating func remove(_ trigger: String) { all.removeAll { $0.own.trigger == trigger } }

	/// The one made here that writes a text, for who holds its offer.
	public func trigger(writing output: String) -> String? { all.last { $0.own.output == output }?.own.trigger }

	/// Those the app has not taken yet.
	/// - Parameter date: When the last one it took was made.
	public func left(since date: Date?) -> Self {
		var left = self
		if let date { left.all.removeAll { $0.date <= date } }
		return left
	}
}
