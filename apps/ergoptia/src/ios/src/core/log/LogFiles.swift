// apps/ergoptia/src/ios/src/core/log/LogFiles.swift

import Foundation

/// The files of the logs: some for each day, which go once they are too old or too large together. A batch is a stream
/// added to the end of its file: nothing is ever written again, and a file that the end of the process cut keeps all its
/// batches but the last.
public struct LogFiles: Sendable {
	public enum Kind: String, CaseIterable, Sendable {
		/// Starts, errors and times: always written.
		case plain = "log"
		/// What was typed and where: only while the user asked for it.
		case detailed = "trace"

		/// The most its files take together, in bytes.
		var most: Int { self == .plain ? Tuning.Logs.plainBytes : Tuning.Logs.detailedBytes }
	}

	static let ending = ".jsonl.gz"

	/// A file as the rules see it.
	struct Part: Equatable {
		let name: String
		let size: Int

		/// « 2026-12-31 », which sorts as the days do.
		var day: String { String(name.split(separator: "-", maxSplits: 1)[1].prefix(LogFiles.dayLength)) }
		var number: Int { Int(name.dropLast(LogFiles.ending.count).split(separator: "-").last!)! }

		/// « log-2026-12-31-000.jsonl.gz ».
		static func name(_ kind: Kind, day: String, _ number: Int) -> String {
			let digits = String(number)
			return "\(kind.rawValue)-\(day)-\(String(repeating: "0", count: max(0, 3 - digits.count)))\(digits)\(LogFiles.ending)"
		}
	}

	private static let dayLength = "yyyy-MM-dd".count

	let folder: URL

	public init(folder: URL) { self.folder = folder }

	/// The file of this day that takes so many more bytes: the last one, or a new one when that one is full.
	static func next(_ parts: [Part], _ kind: Kind, day: String, more: Int) -> String {
		guard let last = parts.last(where: { $0.day == day }) else { return Part.name(kind, day: day, 0) }
		return Part.name(kind, day: day, last.size + more > kind.most / Tuning.Logs.parts ? last.number + 1 : last.number)
	}

	/// The files that go: those of too many days ago, then the oldest until the others fit; the newest one always stays.
	/// - Parameter first: The first day that stays.
	static func gone(_ parts: [Part], _ kind: Kind, since first: String) -> [Part] {
		var all = parts.reduce(0) { $0 + $1.size }
		return parts.filter { part in
			guard part.day < first || (all > kind.most && part != parts.last) else { return false }
			all -= part.size
			return true
		}
	}

	/// The files of a kind, the oldest first; none before the first line.
	private func parts(_ kind: Kind) throws -> [Part] {
		guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
		return try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("\(kind.rawValue)-") }.sorted().map {
			let facts = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent($0).path)
			return Part(name: $0, size: (facts[.size] as? NSNumber)?.intValue ?? 0)
		}
	}

	/// Adds lines to the file of the day.
	func add(_ lines: String, _ kind: Kind, _ now: Date) throws {
		let batch = try Gzip.stream(Data(lines.utf8))
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		let file = folder.appendingPathComponent(LogFiles.next(try parts(kind), kind, day: LogFiles.day(now), more: batch.count))
		guard FileManager.default.fileExists(atPath: file.path) else {
			// Readable while the phone is locked once it was opened: a keyboard is asked there too.
			#if os(iOS)
				try batch.write(to: file, options: .completeFileProtectionUntilFirstUserAuthentication)
			#else
				try batch.write(to: file)
			#endif
			return try tidy(now)
		}
		let end = try FileHandle(forWritingTo: file)
		defer { try? end.close() }
		try end.seekToEnd()
		try end.write(contentsOf: batch)
	}

	/// Erases what is too old or too much.
	func tidy(_ now: Date) throws {
		let first = LogFiles.day(LogFiles.calendar.date(byAdding: .day, value: -Tuning.Logs.days, to: now)!)
		for kind in Kind.allCases {
			for part in LogFiles.gone(try parts(kind), kind, since: first) {
				try FileManager.default.removeItem(at: folder.appendingPathComponent(part.name))
			}
		}
	}

	/// Erases everything.
	func forget() throws {
		if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
	}

	func size(_ kind: Kind) throws -> Int { try parts(kind).reduce(0) { $0 + $1.size } }

	/// Puts the header and every file in one. A keyboard may hold little memory: no more than one file is ever read at once.
	func gather(header: LogLine?, into file: URL) throws {
		try (header.map { try Gzip.stream(Data($0.written.utf8)) } ?? Data()).write(to: file)
		let end = try FileHandle(forWritingTo: file)
		defer { try? end.close() }
		try end.seekToEnd()
		for kind in Kind.allCases {
			for part in try parts(kind) {
				try end.write(contentsOf: Data(contentsOf: folder.appendingPathComponent(part.name), options: .mappedIfSafe))
			}
		}
	}

	// ======= Days =======

	/// The days and the hours of the phone, always in the numbers a computer reads.
	static var calendar: Calendar {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = .current
		return calendar
	}

	static func day(_ date: Date) -> String { String(stamp(date).prefix(dayLength)) }

	/// « 2026-12-31 10:00:00:000 », as the logs of the computers.
	public static func stamp(_ date: Date) -> String {
		let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
		func two(_ number: Int?) -> String { String(number! + 100).suffix(2).description }
		let milliseconds = String(parts.nanosecond! / 1_000_000 + 1000).suffix(3)
		return "\(parts.year!)-\(two(parts.month))-\(two(parts.day)) \(two(parts.hour)):\(two(parts.minute)):\(two(parts.second)):\(milliseconds)"
	}
}
