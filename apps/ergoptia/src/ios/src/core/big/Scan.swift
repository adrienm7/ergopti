// apps/ergoptia/src/ios/src/core/big/Scan.swift

/// Writing with one button: the suggestions then each row of keys light up in turn, and a press chooses; then the keys of
/// that row do the same. The button is the whole keyboard (Scan.java).
public final class Scan {
	/// A row whose keys went by so many times was chosen by mistake.
	private static let turns = Tuning.Scan.turns
	/// The light rests after the rows went by this many times: a phone put down spends nothing. A press wakes it.
	private static let rest = Tuning.Scan.rest

	/// What a press chooses.
	public enum Target: Hashable, Sendable {
		/// A word of the bar, by its place.
		case tip(Int)
		/// A key of the board, by its place.
		case key(Int)
	}

	private let step: Int
	private let pause: Pause
	/// The rows, the suggestions first when there are some.
	private let find: () -> [[Target]]
	/// The light moved.
	private let lit: () -> Void
	private var rows: [[Target]] = []
	private var row = 0
	private var key = 0
	private var turns = 0
	private var isInside = false
	public private(set) var isRunning = false

	/// - Parameter step: How long each row and each key stays lit, in milliseconds.
	init(step: Int, pause: Pause, rows: @escaping () -> [[Target]], lit: @escaping () -> Void) {
		(self.step, self.pause, find, self.lit) = (step, pause, rows, lit)
	}

	/// Begins again from the first row.
	public func start() {
		stop()
		rows = find()
		if rows.isEmpty { return }
		isRunning = true
		(row, key, turns, isInside) = (0, 0, 0, false)
		wait()
	}

	public func stop() {
		pause.stop()
		isRunning = false
		lit()
	}

	private func wait() {
		pause.wait(step) { [weak self] in self?.next() }
		lit()
	}

	private func next() {
		var now = (isInside ? key : row) + 1
		if now == (isInside ? rows[row].count : rows.count) {
			now = 0
			turns += 1
			if isInside, turns == Scan.turns { return start() }
			if turns == Scan.rest { return stop() }
		}
		if isInside { key = now } else { row = now }
		wait()
	}

	/// The button. What it chooses is written before the light starts again: `start` then finds the new suggestions.
	/// - Returns: What was chosen, or nil.
	public func press() -> Target? {
		if !isRunning {
			start()
			return nil
		}
		pause.stop()
		if !isInside, rows[row].count > 1 {
			(isInside, key, turns) = (true, 0, 0)
			wait()
			return nil
		}
		let chosen = rows[row][isInside ? key : 0]
		stop()
		return chosen
	}

	/// Whether this one is lit.
	public func lights(_ target: Target) -> Bool {
		guard isRunning else { return false }
		return isInside ? rows[row][key] == target : rows[row].contains(target)
	}
}
