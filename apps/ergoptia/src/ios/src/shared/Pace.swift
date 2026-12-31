// apps/ergoptia/src/ios/src/shared/Pace.swift

import Foundation

/// How long the keyboard takes for what it does at each key, in the log that the simulator job keeps: of a debug
/// build, and of a release build made for the measures (MEASURED), which nobody receives.
@MainActor
enum Pace {
	enum Work: String, CaseIterable {
		/// From a finger that lifts to the text written and the next offers found; then the picture.
		case key, drawing
	}

	#if DEBUG || MEASURED
		private static var times: [Work: [Double]] = [:]
		/// A test ends the application without closing the keyboard: the keys typed so far are said now and then.
		private static let often = 5
		/// What waits for the keys to be drawn, once.
		private static var drawn: (() -> Void)?
	#endif

	/// Does something, and notes how long it took.
	@discardableResult
	static func measure<Result>(_ work: Work, _ act: () -> Result) -> Result {
		#if DEBUG || MEASURED
			let started = ProcessInfo.processInfo.systemUptime
			defer {
				times[work, default: []].append(ProcessInfo.processInfo.systemUptime - started)
				if work == .key, times[work]?.count == often { log() }
				if work == .drawing, let said = drawn {
					drawn = nil
					said()
				}
			}
		#endif
		return act()
	}

	/// Does this once the next drawing ends.
	static func onceDrawn(_ act: @escaping () -> Void) {
		#if DEBUG || MEASURED
			drawn = act
		#endif
	}

	/// Says the median and the slowest of each work since the last time.
	static func log() {
		#if DEBUG || MEASURED
			for work in Work.allCases {
				guard let sorted = times[work]?.sorted(), let slowest = sorted.last else { continue }
				func milliseconds(_ seconds: Double) -> String { String(format: "%.1f", seconds * 1000) }
				let median = milliseconds(sorted[sorted.count / 2])
				Store.log.notice(
					"pace of \(work.rawValue, privacy: .public): \(median, privacy: .public) ms, at most \(milliseconds(slowest), privacy: .public) ms, \(sorted.count) times")
			}
			times = [:]
		#endif
	}
}
