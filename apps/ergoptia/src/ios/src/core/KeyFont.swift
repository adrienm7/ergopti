// apps/ergoptia/src/ios/src/core/KeyFont.swift

import Foundation

/// The font of the keys, by the value of its setting: that of the phone, one of its styles, one the application carries,
/// one of the phone by its name, or a file of the user.
public enum KeyFont: Equatable, Sendable {
	/// A font that the application carries.
	public struct Carried: Decodable, Equatable, Sendable {
		public let id: String
		/// What it is for, and who drew it.
		public let help, credit, license: String
		/// The name iOS selects it by.
		public let postscript: String
	}

	/// The fonts both phones offer, by the name that Android gives them.
	public enum Style: String, Sendable {
		case plain = "sans-serif"
		case narrow = "sans-serif-condensed"
		case serif, monospace, casual
	}

	case style(Style)
	case carried(Carried)
	/// The name of a family.
	case phone(String)
	case own

	/// The value of a font of a file.
	public static let ownId = "file"
	private static let phonePrefix = "phone:"

	/// The value of a font of the phone.
	public static func id(ofPhone family: String) -> String { phonePrefix + family }

	/// A font that this version does not know, as one of a later one, is that of the phone.
	public init(_ id: String, carried: [Carried]) {
		if let style = Style(rawValue: id) {
			self = .style(style)
		} else if id == KeyFont.ownId {
			self = .own
		} else if id.hasPrefix(KeyFont.phonePrefix) {
			self = .phone(String(id.dropFirst(KeyFont.phonePrefix.count)))
		} else {
			self = carried.first { $0.id == id }.map(KeyFont.carried) ?? .style(.plain)
		}
	}

	/// The fonts of the shared catalog.
	public static func catalog(json: Data) throws -> [Carried] {
		struct File: Decodable { let fonts: [Carried] }
		return try JSONDecoder().decode(File.self, from: json).fonts
	}
}
