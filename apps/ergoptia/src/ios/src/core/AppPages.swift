// apps/ergoptia/src/ios/src/core/AppPages.swift

import Foundation

/// The rules between the application and a page of the computers it shows: those of the touch-keyboard package
/// (app_pages.json, app_pages_vectors.json), which AppPage.java follows too.
public struct AppPages: Decodable, Sendable {
	private struct File: Decodable, Sendable {
		let ending: String
		let mime: String
	}

	/// What a page says: its name, then what only the one who asked for it can read.
	public struct Message: Sendable {
		private struct Head: Decodable {
			let v: Int
			let `do`: String
		}

		public let name: String
		public let data: Data

		fileprivate init?(_ text: String, version: Int) {
			data = Data(text.utf8)
			guard let head = try? JSONDecoder().decode(Head.self, from: data), head.v == version,
				head.do.range(of: "^[a-z][a-z_]*$", options: .regularExpression) != nil
			else { return nil }
			name = head.do
		}

		/// What goes with it.
		public func read<Content: Decodable>(_ type: Content.Type) throws -> Content { try JSONDecoder().decode(type, from: data) }

		/// What goes with it, whatever it is.
		public func values() throws -> [String: Any] { try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:] }
	}

	/// The scheme the pages are read through: no network answers it, the application alone does.
	public static let scheme = "page"
	static let origin = "\(scheme)://app/"
	private static let start = "index.html"
	/// The part of an address after the name of the page; it cannot go up.
	private static let path = "^([A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+)*\\.[a-z0-9]+$"

	private let version: Int
	public let policy: String
	private let largest: Int
	private let waitMs: Double
	/// After how many stops of its engine a page is given up.
	public let crashes: Int
	/// How many keys a layout of the user needs.
	public let leastKeys: Int
	private let trialMs: Double
	private let languages: [String]
	private let files: [File]

	private enum CodingKeys: String, CodingKey {
		case version, policy, largest, crashes, languages, files
		case waitMs = "wait_ms"
		case leastKeys = "least_keys"
		case trialMs = "trial_ms"
	}

	public init(json: Data) throws { self = try JSONDecoder().decode(AppPages.self, from: json) }

	/// How long a page has to say that it is ready.
	public var wait: TimeInterval { waitMs / 1000 }
	/// How long a layout is lent without news of the page that tries it.
	public var trial: TimeInterval { trialMs / 1000 }

	public func address(_ page: String, language: String?) -> URL {
		URL(string: "\(AppPages.origin)\(page)/\(AppPages.start)?lang=\(self.language(language))")!
	}

	/// The language of the texts, for that of the phone.
	func language(_ phone: String?) -> String { languages.first { $0 == phone } ?? languages[0] }

	/// The file of a page an address asks for, or nil: nothing else is given.
	public func file(_ page: String, _ address: String) -> String? {
		let whole = String(address.prefix { $0 != "?" && $0 != "#" })
		let from = "\(AppPages.origin)\(page)/"
		guard whole.hasPrefix(from) else { return nil }
		let path = String(whole.dropFirst(from.count))
		return path.range(of: AppPages.path, options: .regularExpression) != nil && mime(path) != nil ? path : nil
	}

	/// What a file is, or nil for a kind no page is made of.
	public func mime(_ file: String) -> String? {
		let ending = file.split(separator: ".").last.map(String.init)
		return files.first { $0.ending == ending }?.mime
	}

	/// What a page says, or nil when it is not a message of this version.
	public func message(_ text: String) -> Message? { text.utf16.count > largest ? nil : Message(text, version: version) }

	/// What the application says.
	public func say(_ name: String, _ data: [String: Any]) throws -> String {
		let all = data.merging(["v": version, "do": name]) { $1 }
		return String(decoding: try JSONSerialization.data(withJSONObject: all, options: .sortedKeys), as: UTF8.self)
	}
}
