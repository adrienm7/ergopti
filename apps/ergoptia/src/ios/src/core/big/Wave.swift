// apps/ergoptia/src/ios/src/core/big/Wave.swift

import Foundation

/// A sound made here, as a file of the WAVE format: the players of iOS read nothing barer.
public enum Wave {
	private static let bytesPerSample = 2
	/// The size of what describes the sound, and of what comes before the samples but for the first two fields.
	private static let format: UInt32 = 16
	private static let head: UInt32 = 36

	/// How many samples a second takes: enough for a short note, which then weighs a few kilobytes.
	private static let rate = 16_000
	/// How loud it is, and how long it takes to rise and to fall: cut short, it would click.
	private static let volume = 0.35
	private static let edge = 0.005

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
		return file(samples)
	}

	/// One channel of samples of 16 bits.
	static func file(_ samples: [Int16]) -> Data {
		var file = Data()
		func add(_ text: String) { file.append(contentsOf: text.utf8) }
		func add<Number: FixedWidthInteger>(_ number: Number) { withUnsafeBytes(of: number.littleEndian) { file.append(contentsOf: $0) } }
		let size = UInt32(samples.count * bytesPerSample)
		add("RIFF")
		add(head + size)
		add("WAVEfmt ")
		add(format)
		// Plain samples, on one channel.
		add(UInt16(1))
		add(UInt16(1))
		add(UInt32(rate))
		add(UInt32(rate * bytesPerSample))
		add(UInt16(bytesPerSample))
		add(UInt16(bytesPerSample * UInt8.bitWidth))
		add("data")
		add(size)
		for sample in samples { add(sample) }
		return file
	}
}
