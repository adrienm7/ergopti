// apps/ergoptia/src/ios/src/core/big/Wave.swift

import Foundation

/// A sound made here, as a file of the WAVE format: the players of iOS read nothing barer.
public enum Wave {
	private static let bytesPerSample = MemoryLayout<Int16>.size

	/// How many samples a second takes: enough for a short note, which then weighs a few kilobytes.
	private static let rate = 16_000
	/// How loud it is, and how long it takes to rise and to fall: cut short, it would click.
	private static let volume = Tuning.Wave.volume
	private static let edge = Tuning.Wave.edge

	/// A few notes heard together.
	/// - Parameter notes: Their frequencies.
	public static func sound(_ notes: [Double], milliseconds: Int) -> Data {
		let seconds = Double(milliseconds) / 1000
		let samples = (0..<milliseconds * rate / 1000).map { place -> Int16 in
			let time = Double(place) / Double(rate)
			let sum = notes.map { sin(2 * .pi * $0 * time) }.reduce(0, +) / Double(notes.count)
			let force = min(1, time / edge, (seconds - time) / edge)
			return Int16(sum * force * volume * Double(Int16.max))
		}
		return file(samples, rate: rate)
	}

	/// One channel of samples of 16 bits.
	static func file(_ samples: [Int16], rate: Int) -> Data {
		func bytes(_ number: some FixedWidthInteger) -> Data { withUnsafeBytes(of: number.littleEndian) { Data($0) } }
		/// A part of the file: its name, its size, then what it holds.
		func part(_ name: String, _ content: Data) -> Data { Data(name.utf8) + bytes(UInt32(content.count)) + content }
		var format = Data()
		// Plain samples, on one channel.
		format += bytes(UInt16(1)) + bytes(UInt16(1))
		format += bytes(UInt32(rate)) + bytes(UInt32(rate * bytesPerSample))
		format += bytes(UInt16(bytesPerSample)) + bytes(UInt16(bytesPerSample * UInt8.bitWidth))
		let sound = samples.reduce(into: Data()) { $0 += bytes($1) }
		return part("RIFF", Data("WAVE".utf8) + part("fmt ", format) + part("data", sound))
	}
}
