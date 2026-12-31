// apps/ergoptia/src/ios/src/core/log/KeyboardLog.swift

import Foundation

/// The log of the keyboard, with the levels, the pairs and the line of the computers (the logger's SPEC.md). A line holds no
/// typed text, no name and no path: what an error of iOS says stays in the log of the device. Lines are written together,
/// away from the keys, and nothing wakes the device while there is none.
public final class KeyboardLog: @unchecked Sendable {
	/// The eight ways to log.
	public enum Variant: String, CaseIterable, Sendable {
		case debug = "DEBUG"
		case trace = "TRACE"
		case done = "DONE"
		case info = "INFO"
		case start = "START"
		case success = "SUCCESS"
		case warn = "WARNING"
		case error = "ERROR"

		/// Whether only the detailed logs keep it.
		public var isFine: Bool { [.debug, .trace, .done].contains(self) }
	}

	/// Lines kept back because they say the same as the one before; the rule and its cases are those of the computers.
	struct Repeats {
		private static let same = Double(Tuning.Logs.sameMs) / 1000
		private var last = ""
		private var variant = Variant.info
		private var at = 0.0
		private var held = 0

		/// What to write for this line: itself, after what tells of those held back; or nothing.
		mutating func lines(_ variant: Variant, _ module: String, _ text: String, at now: Double) -> [String] {
			let line = "[\(variant.rawValue)] [\(module)] \(text)"
			if line == last, now - at < Repeats.same {
				held += 1
				return []
			}
			let told = end()
			(last, self.variant, at) = (line, variant, now)
			return [told, line].compactMap { $0 }
		}

		/// What tells of the lines held back, or nil.
		mutating func end() -> String? {
			guard held > 0 else { return nil }
			defer { held = 0 }
			return "[\(variant.rawValue)] [logger] ↑ \(held) identical \(held > 1 ? "lines" : "line") suppressed"
		}
	}

	private let files: LogFiles
	private let hand = DispatchQueue(label: "logs", qos: .utility)
	/// Told that the files refuse what is written, which only the log of the device can keep.
	private let failed: @Sendable (Error) -> Void
	// What follows belongs to the hand alone.
	private var repeats = Repeats()
	private var waiting: [LogFiles.Kind: (lines: [LogLine], first: Date)] = [:]
	private var isAsked = false

	public init(folder: URL, failed: @escaping @Sendable (Error) -> Void) {
		files = LogFiles(folder: folder)
		self.failed = failed
	}

	/// Writes a line in the plain log.
	public func say(_ variant: Variant, _ module: String, _ text: String, now: Date = Date()) {
		let uptime = ProcessInfo.processInfo.systemUptime
		hand.async { [self] in
			for line in repeats.lines(variant, module, text, at: uptime) { keep(line, now) }
			// An error may be the last thing this process says.
			if variant == .error { save() }
		}
	}

	private func keep(_ text: String, _ now: Date) {
		var line = LogLine("log")
		line.add("line", "\(LogFiles.stamp(now)) \(text)")
		keep(line, .plain, now)
	}

	/// Keeps a line of either log until enough of them are there.
	public func add(_ line: LogLine, _ kind: LogFiles.Kind, now: Date = Date()) {
		hand.async { [self] in keep(line, kind, now) }
	}

	private func keep(_ line: LogLine, _ kind: LogFiles.Kind, _ now: Date) {
		waiting[kind, default: ([], now)].lines.append(line)
		if waiting[kind]!.lines.count >= Tuning.Logs.batch { return save() }
		guard !isAsked else { return }
		isAsked = true
		hand.asyncAfter(deadline: .now() + .milliseconds(Tuning.Logs.waitMs)) { [self] in save() }
	}

	private func save() {
		isAsked = false
		let kept = waiting
		waiting = [:]
		for (kind, batch) in kept {
			// A full disk loses them.
			do { try files.add(batch.lines.map(\.written).joined(), kind, batch.first) } catch { failed(error) }
		}
	}

	/// Writes what waits as soon as possible: iOS may end the keyboard once it left the screen.
	public func flush() { hand.async { [self] in save() } }

	/// Writes what waits, and answers once it is done.
	private func saveAll() {
		if let told = repeats.end() { keep(told, Date()) }
		save()
	}

	/// Puts all the logs in one file.
	/// - Parameter header: Its first line, or nil for what follows the logs of another process.
	public func gather(header: LogLine?, into file: URL) throws {
		try hand.sync {
			saveAll()
			try files.gather(header: header, into: file)
		}
	}

	/// Writes what waits before the process ends.
	public func wait() { hand.sync { saveAll() } }

	/// How many bytes the logs take, and whether some of them are detailed.
	public func taken() throws -> (size: Int, isDetailed: Bool) {
		let (plain, detailed) = (try size(.plain), try size(.detailed))
		return (plain + detailed, detailed > 0)
	}

	/// Erases the logs; what waited to be written goes with them.
	public func forget() {
		hand.async { [self] in
			waiting = [:]
			do { try files.forget() } catch { failed(error) }
		}
	}

	func size(_ kind: LogFiles.Kind) throws -> Int { try hand.sync { try files.size(kind) } }
}

extension LogLine {
	/// The first line of a file of logs: what it comes from, for who reads it far from the device.
	/// - Parameter screen: The width and the height of the screen in pixels, and how many of them make a point.
	public static func header(
		version: String, release: String, device: String, screen: (width: Int, height: Int, scale: Int), _ settings: Settings, now: Date
	) -> LogLine {
		var line = LogLine("header")
		line.add("format", Tuning.Logs.format)
		line.add("made", LogFiles.stamp(now))
		line.add("system", "ios")
		line.add("release", release)
		line.add("version", version)
		line.add("device", device)
		line.add("screen", [.whole(screen.width), .whole(screen.height), .whole(screen.scale)])
		line.add("settings", settings.told.map { ($0.id, $0.value.item) })
		return line
	}
}

extension SettingsCatalog.Value {
	fileprivate var item: LogLine.Item {
		switch self {
		case .flag(let flag): return .flag(flag)
		case .number(let number): return .whole(number)
		case .text(let text): return .text(text)
		}
	}
}
