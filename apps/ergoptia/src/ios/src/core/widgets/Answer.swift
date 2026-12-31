// apps/ergoptia/src/ios/src/core/widgets/Answer.swift

/// The numbers of a widget that has some, under the names of the shared cases.
enum Answer: Encodable {
	struct SpeedDay: Encodable {
		let speed: Int
		let change: Int?
		let from: Int
		let series: [Int?]
		let best: Int
	}

	struct Trend: Encodable {
		let speed: Int
		let change: Int?
		let series, periods: [Int?]
	}

	struct Goal: Encodable {
		let words, goal, percent, left: Int
		let week: [Bool?]
		let today: Int
	}

	struct Streak: Encodable {
		let days, record: Int
		let week: [Bool?]
		let today: Int
	}

	struct Best: Encodable {
		let speed: Int
		let date: String
	}

	struct Accuracy: Encodable {
		let accuracy, erased: Int
		let series: [Int?]
		let today: Int
		let first: String
	}

	struct Saved: Encodable {
		let saved, minutes: Int
		/// In the order of `Statistics.Helper`.
		let parts, shares: [Int]
	}

	struct LastDays: Encodable {
		let value: Int
		let series: [Int]
		let first: String
		let total: Int
	}

	/// Each: now, before, and the change.
	struct Compare: Encodable {
		let speed, words, accuracy: [Int?]
	}

	/// A number and its day, one after the other in the cases.
	struct Record: Encodable {
		let value: Int
		let date: String

		func encode(to encoder: Encoder) throws {
			var list = encoder.unkeyedContainer()
			try list.encode(value)
			try list.encode(date)
		}
	}

	struct Records: Encodable {
		let speed, words: Record?
		let streak: Int
	}

	struct Number: Encodable {
		let metric: String
		let value: Int
	}

	struct Dashboard: Encodable {
		let speed: Int?
		let words, percent, goal: Int
		let accuracy: Int?
		let streak, saved: Int
	}

	/// A key and its share of all, in thousandths.
	struct Top: Encodable {
		let code: String
		let share: Int

		func encode(to encoder: Encoder) throws {
			var list = encoder.unkeyedContainer()
			try list.encode(code)
			try list.encode(share)
		}
	}

	struct Heat: Encodable {
		/// In thousandths of the most used key.
		let heat: [String: Int]
		let top: [Top]
	}

	struct Hands: Encodable {
		let hands, fingers: [Int]
	}

	struct Busiest: Encodable {
		let best: Int
		let series: [Int]
	}

	struct Year: Encodable {
		let days: Int
		let from, levels: String
	}

	struct Ranked: Encodable {
		let names: [String]
		let shares: [Int]
		let rest: Int
	}

	case speedDay(SpeedDay), trend(Trend), goal(Goal), streak(Streak), best(Best), accuracy(Accuracy), saved(Saved), lastDays(LastDays)
	case compare(Compare), records(Records), number(Number), dashboard(Dashboard), heat(Heat), hands(Hands), busiest(Busiest), year(Year)
	case ranked(Ranked)

	private var content: any Encodable {
		switch self {
		case .speedDay(let of): return of
		case .trend(let of): return of
		case .goal(let of): return of
		case .streak(let of): return of
		case .best(let of): return of
		case .accuracy(let of): return of
		case .saved(let of): return of
		case .lastDays(let of): return of
		case .compare(let of): return of
		case .records(let of): return of
		case .number(let of): return of
		case .dashboard(let of): return of
		case .heat(let of): return of
		case .hands(let of): return of
		case .busiest(let of): return of
		case .year(let of): return of
		case .ranked(let of): return of
		}
	}

	func encode(to encoder: Encoder) throws { try content.encode(to: encoder) }
}
