// apps/ergoptia/src/ios/src/core/OwnLayouts.swift

import Foundation

/// A layout of the user, brought or made in the page of the Lab: checked before it is kept, as OwnLayouts.java does.
public struct OwnLayout: Sendable {
	private static let name = "name"

	public let name: String
	/// In the shape of the library (phone_layout.js).
	public let json: Data
	/// The signs of the long presses the user chose: key → signs parted by spaces.
	public let held: [String: String]
	/// The one it takes the place of, or nil for a new one.
	public let id: String?
	/// Whether it is to be used at once.
	public let isUsed: Bool

	/// - Parameters:
	///   - message: What the page says: the layout, its long presses, and for « add » the rest.
	///   - least: How many keys it needs.
	///   - from: The layout it was made from, which the page does not say.
	public init(_ message: AppPages.Message, least: Int, from: String? = nil) throws {
		let values = try message.values()
		guard var layout = values["layout"] as? [String: Any], let held = values["held"] as? [String: String] else {
			throw KeyboardDataError(message.name)
		}
		layout[Layout.origin] = from
		try self.init(layout, held: held, id: values["id"] as? String, isUsed: values["use"] as? Bool ?? false, least: least)
	}

	/// A layout, as it is, under another name.
	/// - Parameter from: The one it is made from.
	public init(copy layout: Layout, named name: String, from: String?, held: [String: String], least: Int) throws {
		var written = layout.written
		written[OwnLayout.name] = name
		written[Layout.origin] = from
		try self.init(written, held: held, least: least)
	}

	private init(_ layout: [String: Any], held: [String: String], id: String? = nil, isUsed: Bool = false, least: Int) throws {
		name = (layout[OwnLayout.name] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
		guard !name.isEmpty else { throw KeyboardDataError(Texts.OwnLayouts.nameless) }
		json = try JSONSerialization.data(withJSONObject: layout.merging([OwnLayout.name: name]) { $1 }, options: .sortedKeys)
		do {
			let read = try Layout(id: Backup.ownLayout, json: json)
			guard read.rows.count >= least else { throw KeyboardDataError(Texts.OwnLayouts.few.with("least", least)) }
		} catch let error as DecodingError { throw KeyboardDataError("\(error)") }
		(self.held, self.id, self.isUsed) = (held, id, isUsed)
	}

	/// The names a JSON file gives and what each holds.
	static func object(_ json: Data) throws -> [String: Any] {
		guard let object = try JSONSerialization.jsonObject(with: json) as? [String: Any] else { throw KeyboardDataError("no object in the file") }
		return object
	}

	/// The file of a layout under another name.
	public static func renamed(_ json: Data, to name: String) throws -> Data {
		var layout = try object(json)
		layout[OwnLayout.name] = name.trimmingCharacters(in: .whitespacesAndNewlines)
		return try JSONSerialization.data(withJSONObject: layout, options: .sortedKeys)
	}

	/// A name for a new file: that of the layout in plain letters, and a sign of its own when these do not say it all.
	/// - Parameter isTaken: Whether a file has this name.
	public static func free(_ name: String, isTaken: (String) -> Bool) -> String {
		let folded = String(String.UnicodeScalarView(
			name.decomposedStringWithCanonicalMapping.lowercased().unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark }))
		let plain = folded.replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
			.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
		let isWhole = !plain.isEmpty && folded.unicodeScalars.allSatisfy { $0.isASCII || !$0.isLetterOrDigit }
		// The hash of Java, which Android names its file with.
		let sign = name.utf16.reduce(Int32(0)) { $0 &* 31 &+ Int32($1) }
		let first = "\(Backup.ownLayout)\(plain)\(isWhole ? "" : "-\(String(UInt32(bitPattern: sign), radix: 16))")"
		guard isTaken(first) else { return first }
		return (2...).lazy.map { "\(first)-\($0)" }.first { !isTaken($0) }!
	}

	/// The name of a copy, which no other layout of the user has.
	public static func copied(_ name: String, isTaken: (String) -> Bool) -> String {
		let first = Texts.OwnLayouts.copied.with("name", name)
		guard isTaken(first) else { return first }
		return (2...).lazy.map { Texts.OwnLayouts.copiedAgain.with("name", name).with("number", $0) }.first { !isTaken($0) }!
	}
}

/// A layout tried in the page that changes it, before it is kept. The application writes it apart from the layouts, for a
/// moment it makes longer while the page is there: the keyboard types with it until then, and only then.
public struct Trial: Codable, Sendable {
	private static let start = "trial-"

	/// One of its own for each trial: the keyboard reads the layout again when it changes.
	let id: String
	private let layout: Data
	private let held: [String: String]
	private var until: Date

	public init(_ layout: OwnLayout, number: Int, until: Date) {
		(id, self.layout, held, self.until) = ("\(Trial.start)\(number)", layout.json, layout.held, until)
	}

	public func isOn(at now: Date) -> Bool { now < until }

	public func lasting(until: Date) -> Trial {
		var longer = self
		longer.until = until
		return longer
	}

	/// The layout tried under this id, or nil when it is another.
	public func layout(_ id: String) throws -> Layout? { id == self.id ? try Layout(id: id, json: layout) : nil }

	/// The settings as they are while it is tried: nothing writes them.
	public func settings(_ settings: Settings) -> Settings {
		var settings = settings
		settings.try(id, held: held)
		return settings
	}
}
