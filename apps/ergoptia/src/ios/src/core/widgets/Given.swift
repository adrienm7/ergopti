// apps/ergoptia/src/ios/src/core/widgets/Given.swift

import Foundation

/// What the widgets of the home screen need besides the typing statistics. They ask for it when they are drawn; the
/// keyboard gives it when it closes, and keeps nothing that no widget shows any more.
public struct Wanted: Codable, Equatable, Sendable {
	public enum Need: String, Codable, CaseIterable, Sendable { case keys, languages, clips, emojis, learned }

	/// How long an ask stands: iOS draws each widget again every day, and tells nobody that one was taken away.
	private static let longest: TimeInterval = 7 * 86_400
	/// How soon it is worth writing again.
	private static let fresh: TimeInterval = 3600

	public let needs: Set<Need>
	public let at: Date

	/// - Parameter widgets: Those on the screens of the phone, by their names; none once they are gone.
	public init(_ widgets: Set<String>, catalog: WidgetCatalog, now: Date) {
		needs = Set(catalog.rows.filter { widgets.contains($0.id) }.flatMap { $0.reads.compactMap { Need(rawValue: $0.rawValue) } })
		at = now
	}

	/// Whether no widget said it again for too long.
	public func isOver(_ now: Date) -> Bool { now.timeIntervalSince(at) >= Wanted.longest }

	/// Whether this one says no more than the last one written.
	public func isKnown(by last: Wanted?) -> Bool {
		guard let last else { return false }
		return last.needs == needs && at.timeIntervalSince(last.at) < Wanted.fresh && last.at <= at
	}
}

extension Set<Wanted.Need> {
	/// What is counted while the user types; the rest is read when the keyboard closes.
	public var counted: Set<Tally.Kind> { Set<Tally.Kind>(compactMap { Tally.Kind(rawValue: $0.rawValue) }) }
}

/// What the keyboard gave the widgets, each part nil unless one of them asked for it.
public struct Given: Codable, Equatable, Sendable {
	/// A pinned copy (`Given.Clip.all`).
	public struct Clip: Codable, Equatable, Sendable {
		let name, text: String
	}

	public private(set) var tally: Tally?
	public private(set) var clips: [Clip]?
	public private(set) var emojis: [String]?
	public private(set) var learned: Int?

	/// - Parameters:
	///   - needs: What is asked for now: anything else is forgotten, even if it was counted meanwhile.
	///   - tally: The totals of this opening, begun from those of the last one.
	public init(_ needs: Set<Wanted.Need>, tally: Tally?, clips: [Clip], emojis: [String], learned: Int, most: Int) {
		var tally = tally
		self.tally = needs.counted.isEmpty ? nil : tally?.saved(needs.counted)
		self.clips = needs.contains(.clips) ? Array(clips.prefix(most)) : nil
		self.emojis = needs.contains(.emojis) ? Array(emojis.prefix(most)) : nil
		self.learned = needs.contains(.learned) ? learned : nil
	}

	/// Those of the example.
	init(tally: Tally?, clips: [Clip]?, emojis: [String]?, learned: Int?) { (self.tally, self.clips, self.emojis, self.learned) = (tally, clips, emojis, learned) }
}
