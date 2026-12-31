// apps/ergoptia/src/ios/src/core/Told.swift

import Foundation

/// What a widget knows of the figures of the keyboard. A widget reads the copy the keyboard gives the app, and nobody
/// can ask iOS whether the keyboard may still write it: what is not known is said, and never shown as a zero.
public enum Told: Equatable, Sendable {
	/// The signature gave the app and its keyboard no folder in common.
	case apart
	/// The user turned the counting off.
	case off
	/// The keyboard never gave a figure: it needs full access for it, then to be closed once.
	case never
	/// The user erased the figures, and none came since.
	case erased
	/// The copy is there and does not open.
	case unreadable
	/// The keyboard gave figures without one day in them.
	case nothing
	/// Figures of an earlier day: nothing was typed since, or the keyboard may no longer tell.
	case old(Statistics, since: Date)
	/// Figures the keyboard gave today.
	case fresh(Statistics)

	/// The copy of the keyboard, as it was found.
	public enum Copy {
		case missing
		case damaged
		case read(Statistics, written: Date)
	}

	/// - Parameters:
	///   - copy: nil without a folder in common.
	///   - counts: Whether the keyboard counts, as the settings say.
	///   - erased: When the user last asked to erase the figures.
	public init(_ copy: Copy?, counts: Bool, erased: Date?, now: Date) {
		guard let copy else { self = .apart; return }
		guard counts else { self = .off; return }
		switch copy {
		case .missing: self = erased == nil ? .never : .erased
		case .damaged: self = .unreadable
		case let .read(statistics, written):
			if let erased, written <= erased {
				self = .erased
			} else if statistics.days.isEmpty {
				self = .nothing
			} else {
				// A clock set back leaves a copy of later: it is the last one there is.
				self = written < Statistics.bounds(of: now).from ? .old(statistics, since: written) : .fresh(statistics)
			}
		}
	}

	/// When « today » becomes another day, and what is told of it changes without any news.
	public static func dayEnds(after now: Date) -> Date { Statistics.bounds(of: now).to }

	/// The figures it may show, whatever their day.
	public var statistics: Statistics? {
		switch self {
		case let .old(statistics, _), let .fresh(statistics): return statistics
		case .apart, .off, .never, .erased, .unreadable, .nothing: return nil
		}
	}

	/// Whether « today » may be shown: a day the keyboard said nothing of is not a day without typing.
	public var knowsToday: Bool {
		if case .fresh = self { return true }
		return false
	}
}
