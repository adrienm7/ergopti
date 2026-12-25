// tools/mutation/swift/shims/CryptoKit/CryptoKit.swift
//
// MODULE: CryptoKit
// DESCRIPTION:
// SHA-256 and SHA-1 with CryptoKit's public shape. They compute the real digest;
// Tests/ShimSelfTests checks both against FIPS 180-4 vectors.

import CDarwinShim
import Foundation

public protocol ErgoptiShimDigest: Sequence, Hashable, CustomStringConvertible, Sendable where Element == UInt8 {
	static var byteCount: Int { get }
	var bytes: [UInt8] { get }
}

public extension ErgoptiShimDigest {
	func makeIterator() -> IndexingIterator<[UInt8]> { bytes.makeIterator() }
	func withUnsafeBytes<Result>(_ body: (UnsafeRawBufferPointer) throws -> Result) rethrows -> Result {
		try bytes.withUnsafeBytes(body)
	}
	var underestimatedCount: Int { bytes.count }
	static func == <Bytes: DataProtocol>(left: Self, right: Bytes) -> Bool { left.bytes.elementsEqual(right) }
}

public struct SHA256Digest: ErgoptiShimDigest {
	public static let byteCount = 32
	public let bytes: [UInt8]
	public var description: String { "SHA256 digest: " + bytes.map { String(format: "%02x", $0) }.joined() }
}

public struct SHA256 {
	public typealias Digest = SHA256Digest
	public static let byteCount = 32
	private var context = ergopti_shim_sha()

	public init() { ergopti_shim_sha256_init(&context) }
	public mutating func update<Bytes: DataProtocol>(data: Bytes) {
		for region in data.regions { region.withUnsafeBytes { update(bufferPointer: $0) } }
	}
	public mutating func update(bufferPointer: UnsafeRawBufferPointer) {
		ergopti_shim_sha_update(&context, bufferPointer.baseAddress, bufferPointer.count)
	}
	public func finalize() -> SHA256Digest {
		var copy = context
		var bytes = [UInt8](repeating: 0, count: Self.byteCount)
		ergopti_shim_sha_final(&copy, &bytes)
		return SHA256Digest(bytes: bytes)
	}
	public static func hash<Bytes: DataProtocol>(data: Bytes) -> SHA256Digest {
		var hasher = SHA256()
		hasher.update(data: data)
		return hasher.finalize()
	}
}

public enum Insecure {
	public struct SHA1Digest: ErgoptiShimDigest {
		public static let byteCount = 20
		public let bytes: [UInt8]
		public var description: String { "SHA1 digest: " + bytes.map { String(format: "%02x", $0) }.joined() }
	}

	public struct SHA1 {
		public typealias Digest = SHA1Digest
		public static let byteCount = 20
		public static func hash<Bytes: DataProtocol>(data: Bytes) -> SHA1Digest {
			var context = ergopti_shim_sha()
			ergopti_shim_sha1_init(&context)
			for region in data.regions {
				region.withUnsafeBytes { ergopti_shim_sha_update(&context, $0.baseAddress, $0.count) }
			}
			var bytes = [UInt8](repeating: 0, count: byteCount)
			ergopti_shim_sha_final(&context, &bytes)
			return SHA1Digest(bytes: bytes)
		}
	}
}
