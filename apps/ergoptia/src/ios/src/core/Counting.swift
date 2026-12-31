// apps/ergoptia/src/ios/src/core/Counting.swift

import Foundation

/// What the settings say of the counting, for the widgets: they read this alone, and leave the rest of the settings, with
/// all they need, to the app and the keyboard.
public struct Counting: Equatable, Sendable {
	/// The switch of the shared pages.
	private static let id = "stats"

	private struct Saved: Decodable {
		struct Values: Decodable {
			let stats: Bool?
		}

		let values: Values
		let forgottenStatistics: Date?
	}

	private struct Catalog: Decodable {
		struct Page: Decodable {
			let rows: [Row]
		}

		struct Row: Decodable {
			let id: String
			let isOn: Bool?

			private enum Keys: String, CodingKey { case id, `default` }

			init(from decoder: Decoder) throws {
				let row = try decoder.container(keyedBy: Keys.self)
				id = try row.decode(String.self, forKey: .id)
				isOn = id == Counting.id ? try row.decode(Bool.self, forKey: .default) : nil
			}
		}

		let pages: [Page]
	}

	/// Whether the keyboard counts what is typed.
	public let isOn: Bool
	/// When the user last asked to erase the figures.
	public let erased: Date?

	/// - Parameters:
	///   - saved: What the app wrote of the settings, nil before the first change.
	///   - catalog: The settings as the app carries them, with their defaults.
	public init(saved: Data?, catalog: () throws -> Data) throws {
		let saved = try saved.map { try JSONDecoder().decode(Saved.self, from: $0) }
		erased = saved?.forgottenStatistics
		if let own = saved?.values.stats {
			isOn = own
			return
		}
		let rows = try JSONDecoder().decode(Catalog.self, from: catalog()).pages.flatMap(\.rows)
		guard let usual = rows.first(where: { $0.id == Counting.id })?.isOn else { throw KeyboardDataError("no setting \(Counting.id)") }
		isOn = usual
	}
}
