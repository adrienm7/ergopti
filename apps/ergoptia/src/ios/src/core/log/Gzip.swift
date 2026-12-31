// apps/ergoptia/src/ios/src/core/log/Gzip.swift

import Foundation

/// The format of the files of logs, whose streams follow each other in one file: a batch is added without touching what is
/// there. iOS gives the compression alone, without what a gzip file has around it.
enum Gzip {
	/// The first bytes of a stream: the format, its compression, no name, no date, and an unknown system.
	private static let head: [UInt8] = [0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 0xFF]
	/// The most a block that is not compressed holds.
	private static let mostStored = Int(UInt16.max)

	static func stream(_ data: Data) throws -> Data {
		var out = Data(head)
		out += try deflated(data)
		for number in [checksum(data), UInt32(truncatingIfNeeded: data.count)] {
			out += (0..<4).map { UInt8(truncatingIfNeeded: number >> (8 * $0)) }
		}
		return out
	}

	private static func deflated(_ data: Data) throws -> Data {
		#if canImport(Darwin)
			return try (data as NSData).compressed(using: .zlib) as Data
		#else
			// Only the tests run elsewhere, where nothing compresses: blocks as they are make a file as readable.
			var out = Data()
			// An empty file is one empty block.
			for start in stride(from: 0, to: max(data.count, 1), by: mostStored) {
				let block = data.dropFirst(start).prefix(mostStored)
				let size = UInt16(block.count)
				let isLast = start + mostStored >= data.count
				out += [isLast ? 1 : 0, UInt8(size & 0xFF), UInt8(size >> 8), UInt8(~size & 0xFF), UInt8(~size >> 8)]
				out += block
			}
			return out
		#endif
	}

	private static let table: [UInt32] = (0..<256).map { byte in
		(0..<8).reduce(UInt32(byte)) { sum, _ in sum & 1 == 1 ? 0xEDB8_8320 ^ (sum >> 1) : sum >> 1 }
	}

	/// The checksum of gzip.
	static func checksum(_ data: Data) -> UInt32 {
		~data.reduce(~UInt32(0)) { table[Int(UInt8(truncatingIfNeeded: $0) ^ $1)] ^ ($0 >> 8) }
	}
}
