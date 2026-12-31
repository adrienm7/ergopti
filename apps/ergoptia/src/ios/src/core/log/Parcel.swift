// apps/ergoptia/src/ios/src/core/log/Parcel.swift

import Foundation

/// A file the keyboard hands to the app. Without full access iOS lets the keyboard write in no folder the app reads: it
/// types the file in a field of the app, piece after piece, as text. The app asks with a code that only the two know, so
/// that no other app gets anything, whatever it writes in its fields.
public struct Parcel: Sendable {
	/// How many bytes a piece carries: more in one text, and a keyboard that must stay under 60 MB would hold them twice.
	static let pieceSize = Tuning.Logs.pieceBytes
	/// What the text of an order begins with, so that a keyboard looks for no order in the texts of the user.
	private static let mark = "ergopti-logs-"
	/// How long an order stands, in seconds.
	private static let life = Double(Tuning.Logs.orderSeconds)

	/// What the app asks, in a file the keyboard reads and in the field.
	public struct Order: Codable, Equatable, Sendable {
		public let code: String
		let made: Date

		public init(now: Date = Date()) {
			// Random numbers no other app can foresee.
			code = mark + UUID().uuidString
			made = now
		}

		/// Whether the text of a field is this order, asked a moment ago.
		public func stands(in text: String, now: Date = Date()) -> Bool {
			text == code && (0..<life).contains(now.timeIntervalSince(made))
		}
	}

	/// Whether a text may be an order: only then is it worth reading the one of the app.
	public static func mayBeOrder(_ text: String) -> Bool { text.hasPrefix(mark) }

	/// The texts that carry a file, one after the other, each made when it is asked.
	public static func pieces(of data: Data, for order: Order) -> LazyMapSequence<Range<Int>, String> {
		let count = max(1, (data.count + pieceSize - 1) / pieceSize)
		return (0..<count).lazy.map { index in
			let part = data.dropFirst(index * pieceSize).prefix(pieceSize)
			return "\(order.code) \(index)/\(count) \(Gzip.checksum(part)) \(part.base64EncodedString())"
		}
	}

	private let code: String
	private var parts: [Int: Data] = [:]
	private var count: Int?

	public init(for order: Order) { code = order.code }

	/// How much of it came, from 0 to 1.
	public var share: Double { count.map { Double(parts.count) / Double($0) } ?? 0 }

	/// Takes a text that came in the field.
	/// - Returns: Whether it was a piece of this file.
	public mutating func take(_ text: String) -> Bool {
		let words = text.split(separator: " ", omittingEmptySubsequences: false)
		guard words.count == 4, words[0] == code else { return false }
		let place = words[1].split(separator: "/").compactMap { Int($0) }
		guard place.count == 2, place[1] > 0, (0..<place[1]).contains(place[0]), count == nil || count == place[1],
			let part = Data(base64Encoded: String(words[3])), Gzip.checksum(part) == UInt32(words[2])
		else { return false }
		count = place[1]
		parts[place[0]] = part
		return true
	}

	/// The file once every piece is there; nil before.
	public var whole: Data? {
		guard let count, parts.count == count else { return nil }
		return (0..<count).reduce(into: Data()) { $0 += parts[$1]! }
	}
}
