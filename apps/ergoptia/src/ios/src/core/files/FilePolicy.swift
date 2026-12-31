// apps/ergoptia/src/ios/src/core/files/FilePolicy.swift

import Foundation

/// What both phones hold to for the files of the languages (language_files.json, which the build completes with the key and
/// the addresses). language-files.md, with the touch keyboard, says how it all fits together.
public struct FilePolicy: Decodable, Sendable {
	public struct Catalog: Decodable, Sendable {
		let format: Int
		let recordHeader: String
		public let file: String
		public let mostBytes: Int
	}

	public struct Kind: Decodable, Sendable {
		let id: String
		/// The version this application reads.
		let format: Int
		/// Whether there is one file for each language, or one for all.
		let byLanguage: Bool
		let mostUnpacked: Int
		/// What a file holds, in order.
		let parts: [String]
	}

	public struct Look: Decodable, Sendable {
		public let everySeconds: Int
		let retrySeconds: [Int]
		/// How long the application waits before each new try, while it is on the screen.
		public let openRetrySeconds: [Int]
	}

	public struct Transfer: Decodable, Sendable {
		/// How long to wait for the next bytes, and for a whole file.
		public let silenceSeconds, longestSeconds: Double
	}

	/// What a text of the catalog must be, whole.
	struct Shapes: Decodable, Sendable {
		let language, digest, moment, day, number: String
	}

	public let catalog: Catalog
	let release: String
	/// How many digits of its digest the name of a file keeps.
	let nameDigits: Int
	let shapes: Shapes
	public let kinds: [Kind]
	public let look: Look
	public let transfer: Transfer
	public let address: String
	/// The address of a file of a release: « {tag} » and « {asset} » stand for both.
	let releases: String
	let signatureBytes: Int
	/// The public key, SPKI in base64.
	let key: String

	public init(json: Data) throws {
		let decoder = JSONDecoder()
		decoder.keyDecodingStrategy = .convertFromSnakeCase
		self = try decoder.decode(FilePolicy.self, from: json)
	}

	func kind(_ id: String) -> Kind? { kinds.first { $0.id == id } }

	/// Whether this application reads a file.
	func reads(_ file: FileName) -> Bool { kind(file.kind)?.format == file.format }
}

/// What only the system gives: the core stays without it, so that its tests run on Linux too.
public protocol FileChecks: Sendable {
	/// The SHA-256 of some bytes, in small hexadecimal letters.
	func digest(_ bytes: Data) -> String
	/// Whether a signature ECDSA P-256 « r||s » is that of a record.
	/// - Parameter key: SPKI in base64.
	func isSigned(_ record: Data, by signature: Data, key: String) -> Bool
	/// What a deflate stream holds.
	func inflated(_ stream: Data) throws -> Data
}
