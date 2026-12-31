// apps/ergoptia/src/ios/src/core/files/SystemChecks.swift

#if canImport(CryptoKit)
	import CryptoKit
	import Foundation

	/// The digests and the signatures as iOS checks them.
	public struct SystemChecks: FileChecks {
		public init() {}

		public func digest(_ bytes: Data) -> String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }

		public func isSigned(_ record: Data, by signature: Data, key: String) -> Bool {
			guard let spki = Data(base64Encoded: key), let key = try? P256.Signing.PublicKey(derRepresentation: spki),
				let signature = try? P256.Signing.ECDSASignature(rawRepresentation: signature)
			else { return false }
			return key.isValidSignature(signature, for: record)
		}

		public func inflated(_ stream: Data) throws -> Data { try (stream as NSData).decompressed(using: .zlib) as Data }
	}
#endif
