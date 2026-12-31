// apps/ergoptia/src/ios/src/core/files/FreshWords.swift

import Foundation

/// What the pages say of the files of the languages, in the words both phones share (fresh_words.json).
public struct FreshWords: Decodable, Sendable {
	/// Why a file is not there yet.
	public enum Wait: Equatable, Sendable {
		case network, damaged, full, blocked, unpublished, needsApp, notCarried, soon
		/// The phone spares data; how many bytes would come, none for the catalog.
		case saver(Int?)
	}

	private struct Waits: Decodable {
		let network, saver, saverCatalog, free, damaged, full, blocked, unpublished, needsApp, notCarried, soon: String
	}

	private struct Check: Decodable {
		let name, running, done, never: String
	}

	private struct Ios: Decodable {
		let complete, keyboard, voice, noFolder, emojis: String
	}

	private struct Setup: Decodable {
		let languages: String
	}

	private let coming: String
	private let waits: Waits
	private let check: Check
	private let dated: String
	private let layouts: String
	private let privacy: String
	private let ios: Ios
	private let setup: Setup

	public init(json: Data) throws {
		let decoder = JSONDecoder()
		decoder.keyDecodingStrategy = .convertFromSnakeCase
		self = try decoder.decode(FreshWords.self, from: json)
	}

	public var button: String { check.name }

	public func text(_ wait: Wait) -> String {
		switch wait {
		case .network: waits.network
		case .damaged: waits.damaged
		case .full: waits.full
		case .blocked: waits.blocked
		case .unpublished: waits.unpublished
		case .needsApp: waits.needsApp
		case .notCarried: waits.notCarried
		case .soon: waits.soon
		case .saver(nil): waits.saverCatalog
		case .saver(let bytes?): waits.saver.replacingOccurrences(of: "{size}", with: FreshWords.size(bytes))
		}
	}

	/// How far a file is, or what it waits for; nil once it serves.
	/// - Parameter serves: Whether a file serves already.
	public func status(_ slot: String, _ said: LanguageFiles.Said, serves: Bool) -> String? {
		if let running = said.running, running.slot == slot {
			return coming.replacingOccurrences(of: "{size}", with: FreshWords.size(running.bytes))
				.replacingOccurrences(of: "{percent}", with: String(running.percent))
		}
		return serves ? nil : text(said.missing[slot] ?? said.wrong ?? .soon)
	}

	/// What the button says under its name: what goes on, what went wrong, or when it last looked.
	public func looked(_ said: LanguageFiles.Said) -> String {
		if said.isBusy { return check.running }
		if let wrong = said.wrong { return text(wrong) }
		if said.isNewerWaiting { return waits.free }
		return said.looked.map { check.done.replacingOccurrences(of: "{date}", with: FreshWords.day(Date(timeIntervalSince1970: Double($0)))) } ?? check.never
	}

	/// Of which day the words are, the oldest of the languages chosen; nil when none came yet.
	public func day(of languages: [String], _ said: LanguageFiles.Said) -> String? {
		let reader = DateFormatter()
		(reader.locale, reader.dateFormat, reader.timeZone) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd", .current)
		return languages.compactMap { said.dates["words.\($0)"] }.min().flatMap(reader.date)
			.map { dated.replacingOccurrences(of: "{date}", with: FreshWords.day($0)) }
	}

	/// What the list of the layouts says while the rarer ones are not there.
	public func layoutsCome(_ status: String) -> String { layouts.replacingOccurrences(of: "{status}", with: status) }

	/// What the page of the emojis, in the keyboard, says while their names are not there.
	public func emojisWait(_ app: String) -> String { ios.emojis.replacingOccurrences(of: "{app}", with: app) }

	/// The title of the languages the user writes.
	public var languages: String { setup.languages }

	/// What leaves the phone for these files, and by which of the two programs: nothing when the application carries them.
	public func whatLeaves(isComplete: Bool) -> String {
		"\(isComplete ? ios.complete : "\(privacy) \(ios.keyboard)") \(ios.voice)"
	}
	/// What to say when the keyboard cannot read the folder of the application.
	public var noFolder: String { ios.noFolder }

	private static let (kilo, mega) = (1e3, 1e6)

	static func size(_ bytes: Int) -> String {
		let isSmall = Double(bytes) < mega / 2
		let number = String(format: isSmall ? "%.0f" : "%.1f", Double(bytes) / (isSmall ? kilo : mega)).replacingOccurrences(of: ".", with: ",")
		return "\(number) \(isSmall ? "Ko" : "Mo")"
	}

	private static func day(_ date: Date) -> String {
		let writer = DateFormatter()
		(writer.locale, writer.dateFormat) = (Locale(identifier: "fr_FR"), "d MMMM yyyy")
		return writer.string(from: date)
	}
}
