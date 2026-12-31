// apps/ergoptia/src/ios/src/core/Behind.swift

import Foundation

/// How dark and how bright a picture is behind each key, so that a key hides no more of it than its letter needs to read.
/// The same cases judge it on Android (key_opacity_vectors.json).
public final class Behind: Sendable {
	/// A key shows its shape even where the picture is calm: it is never less opaque than this, in percent.
	static let least = Tuning.Scene.leastOpaque
	private static let bytes = 4 // system-api: a point of a CGContext in RGBX
	private static let channels = 3 // system-api: the red, green and blue of that point

	/// The darkest and the brightest value of each channel, square by square.
	private let low, high: [UInt8]
	private let across, down: Int
	private let cell: Double

	/// - Parameters:
	///   - pixels: Four bytes for each point: red, green, blue, and one that is not read.
	///   - row: The bytes of a line of points.
	public init(_ pixels: UnsafeBufferPointer<UInt8>, width: Int, height: Int, row: Int) {
		let across = min(Tuning.Scene.cells, width)
		let cell = Double(width) / Double(across)
		let down = Int((Double(height) / cell).rounded(.up))
		var low = [UInt8](repeating: .max, count: across * down * Behind.channels)
		var high = [UInt8](repeating: 0, count: low.count)
		let columns = (0..<width).map { min(across - 1, Int(Double($0) / cell)) * Behind.channels }
		for y in 0..<height {
			let line = min(down - 1, Int(Double(y) / cell)) * across * Behind.channels
			for x in 0..<width {
				let (from, to) = (y * row + x * Behind.bytes, line + columns[x])
				for channel in 0..<Behind.channels {
					let value = pixels[from + channel]
					if value < low[to + channel] { low[to + channel] = value }
					if value > high[to + channel] { high[to + channel] = value }
				}
			}
		}
		(self.low, self.high) = (low, high)
		(self.across, self.down, self.cell) = (across, down, cell)
	}

	/// How opaque a key must be there for its sign to read, in percent; 100 when nothing less is enough.
	/// - Parameter contrast: What the sign must have with whatever is seen through the key.
	public func opacity(left: Double, top: Double, right: Double, bottom: Double, fill: Tone, sign: Tone, contrast: Double) -> Int {
		func place(_ at: Double, _ count: Int) -> Int { max(0, min(count - 1, Int((at / cell).rounded(.down)))) }
		var (dark, bright) = ([Int](repeating: 255, count: Behind.channels), [Int](repeating: 0, count: Behind.channels))
		for y in place(top, down)...place(bottom, down) {
			for x in place(left, across)...place(right, across) {
				for channel in 0..<Behind.channels {
					let at = (y * across + x) * Behind.channels + channel
					dark[channel] = min(dark[channel], Int(low[at]))
					bright[channel] = max(bright[channel], Int(high[at]))
				}
			}
		}
		let own = [fill.red, fill.green, fill.blue].map { Int(($0 * 255).rounded()) }
		func reads(over under: [Int], _ percent: Int) -> Bool {
			let seen = zip(own, under).map { (Double($0 * percent + $1 * (100 - percent)) / 100).rounded() / 255 }
			return sign.contrast(with: Tone(red: seen[0], green: seen[1], blue: seen[2])) >= contrast
		}
		return (Behind.least..<100).first { reads(over: dark, $0) && reads(over: bright, $0) } ?? 100
	}
}
